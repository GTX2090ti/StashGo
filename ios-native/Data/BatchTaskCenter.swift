import Foundation
import Observation

/// 批量写任务中心：任务串行执行，页面退出后仍继续；顶栏按钮读这里的进度。
///
/// 并发口径（与 Flutter 实现一致，ARCHITECTURE 已同步更正）：
/// - 整批写入每 100 个 id 一块，逐块串行；
/// - 逐条接口（如批量标记已看）每 4 条一组并发；
/// - 连续 3 块失败中止任务，保留已选集合，不静默丢用户操作。
@MainActor
@Observable
final class BatchTaskCenter {
    enum Status: String, Sendable {
        case queued, running, done, aborted
    }

    struct Entry: Identifiable, Sendable {
        let id: UUID
        var title: String
        var total: Int
        var done: Int = 0
        var failed: Int = 0
        var status: Status = .queued

        var finished: Int { done + failed }
        var isActive: Bool { status == .queued || status == .running }
        var progress: Double {
            total <= 0 ? 1 : min(1, Double(finished) / Double(total))
        }
        var summary: String {
            switch status {
            case .queued: return L10n.t("排队中")
            case .running: return "\(finished) / \(total)"
            case .done:
                return failed > 0
                    ? L10n.t("完成（{failed} 个失败）", ["failed": failed])
                    : L10n.t("完成")
            case .aborted:
                return L10n.t("已中止（{finished} / {total}）", ["finished": finished, "total": total])
            }
        }
    }

    private struct Job {
        let id: UUID
        let work: @Sendable (BatchContext) async -> Void
    }

    private(set) var entries: [Entry] = []
    /// 每完成一个任务自增；列表页据此做一次静默刷新。
    private(set) var completedCount = 0

    private var queue: [Job] = []
    private var pumping = false
    private var cancelled: Set<UUID> = []

    private static let keepFinished = 20

    var activeCount: Int { entries.filter(\.isActive).count }

    @discardableResult
    func enqueue(
        title: String,
        total: Int,
        work: @escaping @Sendable (BatchContext) async -> Void
    ) -> UUID {
        let id = UUID()
        entries.insert(Entry(id: id, title: title, total: total), at: 0)
        trimFinished()
        queue.append(Job(id: id, work: work))
        pump()
        return id
    }

    func cancel(_ id: UUID) {
        cancelled.insert(id)
        if let index = entries.firstIndex(where: { $0.id == id }), entries[index].status == .queued {
            // 队列里的任务排到时直接跳过；完成计数也由那里统一加。
            entries[index].status = .aborted
        }
    }

    func clearFinished() {
        entries.removeAll { !$0.isActive }
    }

    func bump(_ id: UUID, done: Int = 0, failed: Int = 0) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].done += done
        entries[index].failed += failed
    }

    func isCancelled(_ id: UUID) -> Bool {
        cancelled.contains(id)
    }

    // MARK: - 队列

    private func pump() {
        guard !pumping, !queue.isEmpty else { return }
        pumping = true
        let job = queue.removeFirst()
        let context = BatchContext(id: job.id, center: self)

        Task { [weak self] in
            guard let self else { return }
            if self.isCancelled(job.id) {
                self.setStatus(job.id, .aborted)
            } else {
                self.setStatus(job.id, .running)
                await job.work(context)
                if self.isCancelled(job.id) {
                    self.setStatus(job.id, .aborted)
                } else if self.entryStatus(job.id) == .running {
                    self.setStatus(job.id, .done)
                }
            }
            self.finishCurrent()
        }
    }

    private func finishCurrent() {
        completedCount += 1
        pumping = false
        pump()
    }

    private func setStatus(_ id: UUID, _ status: Status) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].status = status
    }

    private func entryStatus(_ id: UUID) -> Status? {
        entries.first { $0.id == id }?.status
    }

    /// 只保留最近 20 条已完成，避免长会话里列表无限增长。
    private func trimFinished() {
        while entries.count > Self.keepFinished {
            guard let index = entries.lastIndex(where: { !$0.isActive }) else { break }
            entries.remove(at: index)
        }
    }
}

/// 任务句柄：让任务体上报进度、检查取消，而不直接碰任务中心的存储。
struct BatchContext: Sendable {
    let id: UUID
    private let center: BatchTaskCenter

    init(id: UUID, center: BatchTaskCenter) {
        self.id = id
        self.center = center
    }

    func bump(done: Int = 0, failed: Int = 0) async {
        await center.bump(id, done: done, failed: failed)
    }

    func isCancelled() async -> Bool {
        await center.isCancelled(id)
    }

    /// 连续失败达到阈值时中止当前任务（其余任务继续排队）。
    func abort() async {
        await center.cancel(id)
    }
}
