import ImageIO
import SwiftUI
import UIKit

/// 已解码图片：`UIImage` 跨并发域传递时用盒子包一层，避免 Sendable 噪音。
struct LoadedImage: @unchecked Sendable {
    let image: UIImage
}

/// 图片管线：带鉴权头请求 + ImageIO 降采样 + 内存 LRU（上限 200 MB）+ URLCache。
///
/// Stash 的图片端点强制鉴权，`AsyncImage` 不能带请求头，所以自建这一层。
@MainActor
final class RemoteImageLoader {
    static let shared = RemoteImageLoader()

    private var cache: [String: LoadedImage] = [:]
    private var order: [String] = []
    private var inflight: [String: Task<LoadedImage?, Never>] = [:]
    private var costBytes = 0

    /// 与 Flutter 版一致的 200 MB 上限。
    private let costLimit = 200 * 1024 * 1024

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.waitsForConnectivity = false
        configuration.urlCache = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024
        )
        return URLSession(configuration: configuration)
    }()

    /// 取图；同一 URL 的并发请求共享一次下载。
    func image(url: URL, apiKey: String, maxPixel: CGFloat) async -> UIImage? {
        let key = "\(url.absoluteString)|\(Int(maxPixel.rounded()))"
        if let cached = cache[key] {
            touch(key)
            return cached.image
        }
        if let pending = inflight[key] {
            return await pending.value?.image
        }

        let session = self.session
        let task = Task.detached(priority: .utility) { () -> LoadedImage? in
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            if !apiKey.isEmpty {
                request.setValue(apiKey, forHTTPHeaderField: "ApiKey")
            }
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty
            else { return nil }
            return Self.decode(data, maxPixel: maxPixel)
        }
        inflight[key] = task
        let loaded = await task.value
        inflight[key] = nil
        if let loaded {
            store(loaded, for: key)
        }
        return loaded?.image
    }

    func clear() {
        cache.removeAll()
        order.removeAll()
        costBytes = 0
    }

    // MARK: - 解码

    /// 按目标像素降采样：截图原图 1920×1080 解码后 RGBA 约 8 MB，
    /// 不降采样时网格滚动会反复淘汰重解码。
    nonisolated static func decode(_ data: Data, maxPixel: CGFloat) -> LoadedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixel))
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return LoadedImage(image: UIImage(cgImage: cgImage))
    }

    // MARK: - 缓存

    private func store(_ image: LoadedImage, for key: String) {
        cache[key] = image
        order.append(key)
        costBytes += Self.cost(of: image.image)
        while costBytes > costLimit, let oldest = order.first {
            order.removeFirst()
            if let removed = cache.removeValue(forKey: oldest) {
                costBytes -= Self.cost(of: removed.image)
            }
        }
    }

    private func touch(_ key: String) {
        guard let index = order.firstIndex(of: key) else { return }
        order.remove(at: index)
        order.append(key)
    }

    private static func cost(of image: UIImage) -> Int {
        let pixels = image.size.width * image.size.height * image.scale * image.scale
        return Int(pixels) * 4
    }
}

/// 带鉴权头的网络图。安全模式打码在 M6 接入（单层模糊，不在清晰原图上叠加）。
struct RemoteImage: View {
    var rawPath: String
    var contentMode: ContentMode = .fill

    @Environment(AppSession.self) private var session
    @Environment(\.displayScale) private var displayScale

    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                } else {
                    placeholder
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .task(id: taskKey(for: proxy.size)) {
                await load(size: proxy.size)
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(Color(.secondarySystemBackground))
            Image(systemName: "film")
                .font(.title3)
                .foregroundStyle(.tertiary)
        }
    }

    /// 尺寸按 50pt 取整，避免布局抖动时反复重发请求。
    private func taskKey(for size: CGSize) -> String {
        "\(rawPath)|\(Int(max(size.width, size.height) / 50))"
    }

    private func load(size: CGSize) async {
        guard !rawPath.isEmpty else { return }
        guard let url = ImageURL.url(rawPath, base: session.baseURL) else { return }
        let pixel = max(size.width, size.height) * displayScale
        image = await RemoteImageLoader.shared.image(
            url: url,
            apiKey: session.apiKey,
            maxPixel: max(160, pixel)
        )
    }
}
