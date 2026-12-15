import Foundation
import Observation

/// Stash 任务页状态：扫描 / 生成 / 清理 / 自动打标签 + 任务队列轮询。
///
/// 与 Flutter 的 `stash_tasks_page.dart` 对齐：
/// - 进入页面探一次 Mutation 与 `ScanMetadataInput` 的字段，按版本决定显示哪些开关；
/// - 每 5 秒刷新一次任务队列（`.task` 取消时停止）；
/// - 提交后立刻刷新一次队列，让新任务马上出现在列表里。
@MainActor
@Observable
final class TasksModel {
    private(set) var capabilities = TaskCapabilities.unknown

    // 扫描
    var scan = ScanOptions()
    /// 勾选的扫描范围；空集合 = 扫描全部文件夹。
    private(set) var scanPaths: Set<String> = []
    private(set) var libraryPaths: [String] = []

    // 生成
    var generate = GenerateOptions()

    // 清理
    var cleanDryRun = true

    // 自动打标签
    var autoTag = AutoTagOptions()

    // 任务队列
    private(set) var jobs: [Job] = []
    private(set) var isLoadingJobs = false
    private(set) var jobsError = ""
    private(set) var isSubmitting = false
    private(set) var isLoaded = false

    var toastMessage: String?
    var toastIsError = false

    private let api: StashAPI

    init(api: StashAPI) {
        self.api = api
    }

    // MARK: - 能力

    var supportsJobs: Bool { capabilities.supportsJobs }
    var canGenerate: Bool { capabilities.canUse(["metadataGenerate", "generate"]) }
    var canClean: Bool { capabilities.canUse(["metadataClean", "metadataCleanGenerated", "clean"]) }
    var canAutoTag: Bool { capabilities.canUse(["metadataAutoTag", "autoTag"]) }

    var generateMutation: String {
        capabilities.pick(["metadataGenerate", "generate"])
    }

    var cleanMutation: String {
        capabilities.pick(["metadataClean", "metadataCleanGenerated", "clean"])
    }

    var autoTagMutation: String {
        capabilities.pick(["metadataAutoTag", "autoTag"])
    }

    /// 旧版 `ScanMetadataInput` 没有这些字段时不显示对应开关（探测失败按支持处理）。
    var showsRescan: Bool {
        capabilities.scanInputFields.isEmpty || capabilities.scanInputFields.contains("rescan")
    }

    var showsUseFileMetadata: Bool {
        capabilities.scanInputFields.isEmpty
            || capabilities.scanInputFields.contains("useFileMetadata")
    }

    // MARK: - 扫描范围

    /// 提交扫描范围（选择面板里改完再回写，空集合 = 全部文件夹）。
    func applyScanPaths(_ paths: Set<String>) {
        scanPaths = paths
    }

    /// 路径短名：取最后两段（`/data/PT/SET/CSPL` → `…/SET/CSPL`）。
    nonisolated static func shortPath(_ path: String) -> String {
        let parts = path
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .map(String.init)
        guard parts.count > 2 else { return path }
        return "…/" + parts.suffix(2).joined(separator: "/")
    }

    // MARK: - 加载与轮询

    func load() async {
        async let capabilities = api.taskCapabilities()
        async let paths = api.libraryPaths()
        let (fetched, loadedPaths) = await (capabilities, paths)
        self.capabilities = fetched
        libraryPaths = loadedPaths
        scanPaths = scanPaths.intersection(Set(loadedPaths))
        isLoaded = true
        await refreshJobs()
    }

    /// 进入页面后一直轮询，`.task` 取消即停（对齐 Flutter 的 5 秒 Timer）。
    func start() async {
        await load()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            if Task.isCancelled { return }
            if supportsJobs { await refreshJobs() }
        }
    }

    func refreshJobs() async {
        guard supportsJobs, !isLoadingJobs else { return }
        isLoadingJobs = true
        defer { isLoadingJobs = false }
        do {
            jobs = try await api.jobQueue()
            jobsError = ""
        } catch {
            jobsError = Self.message(for: error)
        }
    }

    // MARK: - 提交

    func submitScan() async {
        var options = scan
        options.paths = scanPaths.sorted()
        let label = options.paths.isEmpty
            ? L10n.t("扫描已提交，可在下方任务列表查看进度")
            : L10n.t("扫描已提交（{count} 个文件夹），可在下方查看进度", ["count": options.paths.count])
        await submit({ try await self.api.metadataScan(options) }, success: label)
    }

    func submitGenerate() async {
        let mutation = generateMutation
        let options = generate
        await submit(
            { try await self.api.generate(options, mutation: mutation) },
            success: "生成任务已提交"
        )
    }

    func submitClean() async {
        let mutation = cleanMutation
        let dryRun = cleanDryRun
        await submit(
            { try await self.api.clean(mutation: mutation, dryRun: dryRun) },
            success: dryRun ? "清理预览已提交，查看任务详情" : "清理已提交"
        )
    }

    func submitAutoTag() async {
        let mutation = autoTagMutation
        let options = autoTag
        await submit(
            { try await self.api.autoTag(mutation: mutation, options: options) },
            success: "自动打标签已提交"
        )
    }

    private func submit(
        _ action: @escaping () async throws -> Void,
        success: String
    ) async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await action()
            showToast(success)
            await refreshJobs()
        } catch {
            showToast(L10n.t("提交失败：{error}", ["error": Self.message(for: error)]), isError: true)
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
}
