import Foundation
import Observation

/// 包列表排序：更新时间（包索引里的 date）或名称。
enum ScraperPackageSort: String, CaseIterable, Identifiable {
    case updated
    case name

    var id: String { rawValue }

    var label: String {
        switch self {
        case .updated: return "按更新时间排序"
        case .name: return "按名称排序"
        }
    }
}

/// 削刮器包页状态：已安装列表、索引源搜索、勾选安装与进度轮询。
///
/// 与 Flutter 的 `scraper_packages_page.dart` 对齐：
/// - 安装是后台任务：提交后拿到 job id，轮询直到该 id 消失或 FINISHED；
/// - 装完自动 `reloadScrapers`，新刮削器不用重启容器；
/// - 依赖自动补齐：社区包里多个刮削器 `requires py_common`，服务端不会自动装。
@MainActor
@Observable
final class ScraperPackagesModel {
    static let communityIndex =
        "https://stashapp.github.io/CommunityScrapers/stable/index.yml"

    // 输入
    var sourceURL = ""
    var searchText = ""
    var sort: ScraperPackageSort = .updated

    // 数据
    private(set) var installed: [ScraperPackage] = []
    private(set) var sources: [PackageSource] = []
    private(set) var available: [ScraperPackage] = []
    private(set) var picked: Set<String> = []
    private(set) var isLoading = true
    private(set) var isLoadingAvailable = false
    private(set) var isInstalling = false
    private(set) var installMessage = ""
    private(set) var errorMessage = ""
    private(set) var availableError = ""
    private(set) var isLoaded = false

    var toastMessage: String?
    var toastIsError = false

    private let api: StashAPI

    init(api: StashAPI) {
        self.api = api
    }

    // MARK: - 派生

    var installedIDs: Set<String> {
        Set(installed.map(\.matchKey))
    }

    /// 已加载包按搜索词过滤 + 排序。
    var filteredAvailable: [ScraperPackage] {
        let term = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched = available.filter { package in
            guard !term.isEmpty else { return true }
            return package.display.lowercased().contains(term)
                || package.packageID.lowercased().contains(term)
                || package.synopsis.lowercased().contains(term)
        }
        return Self.sorted(matched, by: sort)
    }

    var sortedInstalled: [ScraperPackage] {
        Self.sorted(installed, by: sort)
    }

    /// 勾选的包 + 自动补齐的依赖（安装确认面板用这一份）。
    var installPlan: [ScraperPackage] {
        let chosen = available.filter { picked.contains($0.matchKey) }
        return Self.withRequirements(picked: chosen, available: available, installed: installed)
    }

    var installDependencies: [ScraperPackage] {
        installPlan.filter { !picked.contains($0.matchKey) }
    }

    // MARK: - 加载

    func load() async {
        isLoading = true
        errorMessage = ""
        defer {
            isLoading = false
            isLoaded = true
        }
        do {
            let loadedInstalled = try await api.installedPackages()
            let loadedSources = await api.scraperPackageSources()
            installed = loadedInstalled
            sources = loadedSources
            if sourceURL.isEmpty {
                let configured = loadedSources.first { !$0.url.isEmpty }?.url
                sourceURL = configured ?? Self.communityIndex
            }
            await loadAvailable()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func loadAvailable() async {
        let url = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            available = []
            availableError = "先填写包索引地址（index.yml 的完整 URL）"
            return
        }
        isLoadingAvailable = true
        availableError = ""
        defer { isLoadingAvailable = false }
        do {
            available = try await api.availablePackages(source: url)
        } catch {
            available = []
            availableError = Self.message(for: error)
        }
    }

    // MARK: - 勾选

    func togglePick(_ package: ScraperPackage) {
        let key = package.matchKey
        if picked.contains(key) {
            picked.remove(key)
        } else {
            picked.insert(key)
        }
    }

    func clearPicks() {
        picked.removeAll()
    }

    func isPicked(_ package: ScraperPackage) -> Bool {
        picked.contains(package.matchKey)
    }

    func isInstalled(_ package: ScraperPackage) -> Bool {
        installedIDs.contains(package.matchKey)
    }

    // MARK: - 重载与安装

    func reloadScrapers() async {
        do {
            try await api.reloadScrapers()
            showToast("已重新加载削刮器")
        } catch {
            showToast(L10n.t("重新加载失败：{error}", ["error": Self.message(for: error)]), isError: true)
        }
    }

    func install() async {
        let plan = installPlan
        guard !plan.isEmpty, !isInstalling else { return }
        isInstalling = true
        installMessage = "正在提交安装任务…"
        defer {
            isInstalling = false
            installMessage = ""
        }

        let indexURL = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let specs = plan.map { package in
                PackageInstallSpec(
                    id: package.packageID,
                    source: package.sourceURL.isEmpty ? indexURL : package.sourceURL
                )
            }
            let jobID = try await api.installPackages(specs)
            try await watchJob(jobID)
            // 老版本没有该 mutation：装完重启容器即可，不视为安装失败。
            try? await api.reloadScrapers()
            let refreshed = try? await api.installedPackages()
            if let refreshed {
                installed = refreshed
            }
            picked.removeAll()
            showToast(L10n.t("已安装 {count} 个包并重新加载削刮器", ["count": plan.count]))
        } catch {
            showToast(L10n.t("安装失败：{failure}", ["failure": Self.message(for: error)]), isError: true)
        }
    }

    /// 轮询任务队列：job id 消失或 FINISHED 即结束，FAILED / CANCELLED 当失败。
    private func watchJob(_ jobID: String) async throws {
        guard !jobID.isEmpty else {
            try? await Task.sleep(for: .seconds(3))
            return
        }
        for _ in 0..<90 {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            guard let job = try? await api.findJob(jobID) else { return }
            let percent = job.progress.map { " \(Int($0.rounded()))%" } ?? ""
            installMessage = L10n.t("安装中（{status}{pct}）", ["status": job.statusText, "pct": percent])
            if job.statusKind == .finished { return }
            if job.isFailed {
                if let detail = job.error, !detail.isEmpty {
                    throw StashError.server(detail)
                }
                throw StashError.server(L10n.t("安装任务{status}", ["status": job.statusText]))
            }
        }
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }

    static func message(for error: Error) -> String {
        if let stash = error as? StashError {
            return stash.errorDescription ?? "操作失败"
        }
        return error.localizedDescription
    }

    // MARK: - 纯函数（便于测试）

    /// 补齐依赖：按包 id / 名称双向索引，已安装的跳过，最多展开 200 次。
    nonisolated static func withRequirements(
        picked: [ScraperPackage],
        available: [ScraperPackage],
        installed: [ScraperPackage]
    ) -> [ScraperPackage] {
        var byName: [String: ScraperPackage] = [:]
        for package in available {
            if !package.packageID.isEmpty {
                byName[package.packageID.lowercased()] = package
            }
            if !package.name.isEmpty, byName[package.name.lowercased()] == nil {
                byName[package.name.lowercased()] = package
            }
        }
        var skip = Set<String>()
        for package in installed {
            if !package.packageID.isEmpty { skip.insert(package.packageID.lowercased()) }
            if !package.name.isEmpty { skip.insert(package.name.lowercased()) }
        }
        var result: [String: ScraperPackage] = [:]
        for package in picked {
            result[package.packageID.lowercased()] = package
        }
        var queue = Array(result.values)
        var guardCount = 0
        while !queue.isEmpty, guardCount < 200 {
            guardCount += 1
            let current = queue.removeFirst()
            for requirement in current.requires {
                let key = requirement.lowercased()
                if result[key] != nil || skip.contains(key) { continue }
                guard let dependency = byName[key] else { continue }
                result[dependency.packageID.lowercased()] = dependency
                queue.append(dependency)
            }
        }
        return Array(result.values)
    }

    /// 排序：更新时间取包索引里的 date 倒序，空日期排最后；其次按名称升序。
    nonisolated static func sorted(
        _ packages: [ScraperPackage],
        by sort: ScraperPackageSort
    ) -> [ScraperPackage] {
        packages.sorted { lhs, rhs in
            if sort == .updated {
                let left = parseDate(lhs.date)
                let right = parseDate(rhs.date)
                if let left, let right {
                    if left != right { return left > right }
                } else if left != nil || right != nil {
                    return left != nil
                } else if lhs.date != rhs.date {
                    return lhs.date > rhs.date
                }
            }
            return lhs.display.lowercased() < rhs.display.lowercased()
        }
    }

    /// 包索引里的 date 是 `yyyy-MM-dd`（个别社区索引带时间）。
    nonisolated private static func parseDate(_ value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let date = ISO8601DateFormatter().date(from: trimmed) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: trimmed)
    }
}
