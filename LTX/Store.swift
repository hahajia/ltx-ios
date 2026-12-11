import Foundation
import SwiftUI
import CryptoKit
import UIKit

// MARK: - 本地库

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var items: [WorkItem] = []
    @Published private(set) var meta: Meta?
    @Published private(set) var updatedAt: Int64?
    @Published var message: String?

    private let fm = FileManager.default

    var folder: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LTX", isDirectory: true)
        if !fm.fileExists(atPath: base.path) {
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base
    }

    var catalogueURL: URL { folder.appendingPathComponent("catalogue.json") }

    init() { reload() }

    func reload() {
        guard let data = try? Data(contentsOf: catalogueURL) else { return }
        do {
            let file = try JSONDecoder().decode(CatalogueFile.self, from: data)
            items = file.items
            meta = file.meta
            updatedAt = file.updated_at
        } catch {
            message = "本地数据解析失败：\(error.localizedDescription)"
        }
    }

    func save(items newItems: [WorkItem], meta newMeta: Meta) throws {
        let file = CatalogueFile(updated_at: newMeta.updated_at ?? Int64(Date().timeIntervalSince1970 * 1000),
                                total: newMeta.total ?? newItems.count,
                                meta: newMeta,
                                items: newItems)
        let enc = JSONEncoder()
        let data = try enc.encode(file)
        try data.write(to: catalogueURL, options: .atomic)
        items = newItems
        meta = newMeta
        updatedAt = file.updated_at
    }

    func importCatalogue(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let file = try JSONDecoder().decode(CatalogueFile.self, from: data)
        var m = file.meta ?? Meta()
        if m.total == nil { m.total = file.items.count }
        try save(items: file.items, meta: m)
        message = "已导入 \(file.items.count) 部"
    }

    func exportURL() throws -> URL {
        let file = CatalogueFile(updated_at: updatedAt, total: items.count, meta: meta, items: items)
        let data = try JSONEncoder().encode(file)
        let out = fm.temporaryDirectory.appendingPathComponent("LTX-catalogue.json")
        try data.write(to: out, options: .atomic)
        return out
    }

    func clear() {
        try? fm.removeItem(at: catalogueURL)
        items = []
        meta = nil
        updatedAt = nil
    }

    // 便捷查询
    var actorsTop: [NameCount] {
        if let a = meta?.actors, !a.isEmpty { return a }
        var counts: [String: Int] = [:]
        for it in items { for a in it.actorList { counts[a, default: 0] += 1 } }
        return counts.map { NameCount(name: $0.key, count: $0.value) }.sorted { $0.count > $1.count }
    }

    var genreList: [String] {
        if let g = meta?.genreTotals, !g.isEmpty { return g.map(\.name) }
        var s = Set<String>()
        for it in items { for g in it.genreList { s.insert(g) } }
        return Array(s).sorted()
    }

    var makers: [String] {
        if let m = meta?.makerCounts, !m.isEmpty { return m.keys.sorted() }
        var s = Set<String>()
        for it in items { if let mk = it.maker, !mk.isEmpty { s.insert(mk) } }
        return Array(s).sorted()
    }
}

// MARK: - 图片缓存（内存 + 磁盘）

actor ImageStore {
    static let shared = ImageStore()

    private var mem = NSCache<NSString, UIImage>()
    private var inflight: [String: Task<UIImage?, Never>] = [:]
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 32 << 20, diskCapacity: 512 << 20)
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.timeoutIntervalForRequest = 25
        session = URLSession(configuration: cfg)
    }

    private var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LTXImages", isDirectory: true)
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    func image(for urlString: String?) async -> UIImage? {
        guard let urlString, !urlString.isEmpty, let url = URL(string: urlString) else { return nil }
        let key = Self.key(urlString)
        if let hit = mem.object(forKey: key as NSString) { return hit }
        if let running = inflight[key] { return await running.value }

        // file:// 直接用本地读取（支持把封面存在手机里）
        if let u = URL(string: urlString), u.isFileURL {
            if let d = try? Data(contentsOf: u), let img = UIImage(data: d) {
                mem.setObject(img, forKey: key as NSString)
                return img
            }
            return nil
        }

        let task = Task<UIImage?, Never> { [session, dir] in
            let file = dir.appendingPathComponent(key)
            if let data = try? Data(contentsOf: file), let img = UIImage(data: data) { return img }
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
            req.setValue("https://ltxlib.dpdns.org/", forHTTPHeaderField: "Referer")
            guard let (data, resp) = try? await session.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let img = UIImage(data: data) else { return nil }
            try? data.write(to: file, options: .atomic)
            return img
        }
        inflight[key] = task
        let img = await task.value
        inflight[key] = nil
        if let img { mem.setObject(img, forKey: key as NSString) }
        return img
    }

    func clearDisk() {
        mem.removeAllObjects()
        try? FileManager.default.removeItem(at: dir)
    }

    private static func key(_ s: String) -> String {
        let digest = SHA256.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - 远程图片视图

struct RemoteImage: View {
    let url: String?
    var contentMode: ContentMode
    /// true：宽度撑满、高度按图片比例（长截图用）；false：整块按比例（列表封面用）
    var fillWidth: Bool = false
    @State private var image: UIImage?
    @State private var failed = false
    /// 图片真实宽高比（宽/高）；加载前用 3:2 占位
    @State private var aspect: CGFloat = 1.45

    init(url: String?, contentMode: ContentMode = .fill, fillWidth: Bool = false) {
        self.url = url
        self.contentMode = contentMode
        self.fillWidth = fillWidth
    }

    var body: some View {
        ZStack {
            Color(white: 0.11)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if failed {
                Image(systemName: "photo")
                    .font(.system(size: 20))
                    .foregroundColor(Color.secondary.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // 列表封面：整块按图片比例（不留黑边、不裁切）
        // 截图模式（fillWidth）：宽度撑满，高度随比例自然延伸
        .modifier(AspectBox(aspect: aspect, fillWidth: fillWidth))
        .clipped()
        .task(id: url) {
            failed = false
            image = nil
            let img = await ImageStore.shared.image(for: MediaURL.resolve(url))
            if let img, img.size.height > 0 {
                let a = img.size.width / img.size.height
                if a > 0.2 && a < 5 { aspect = a }
            }
            image = img
            failed = img == nil
        }
    }
}

/// 尺寸策略：fillWidth 时只锁宽，否则按比例锁整块
struct AspectBox: ViewModifier {
    let aspect: CGFloat
    let fillWidth: Bool

    func body(content: Content) -> some View {
        if fillWidth {
            content.frame(maxWidth: .infinity)
        } else {
            content.aspectRatio(aspect, contentMode: .fit)
        }
    }
}
