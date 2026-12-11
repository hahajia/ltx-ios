import Foundation
import SwiftUI

// MARK: - 完整离线包：把封面/截图/字幕/头像也下载到手机

struct PackEntry: Codable {
    var path: String
    var size: Int64
    var code: String?
}

struct PackManifest: Codable {
    var generated_at: Int64?
    var counts: [String: Int]?
    var files: [PackEntry]
}

extension LANClient {
    static func manifest(_ base: URL, kinds: [String]) async throws -> PackManifest {
        var comps = URLComponents(url: base.appendingPathComponent("api/manifest"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "kinds", value: kinds.joined(separator: ","))]
        guard let url = comps?.url else { throw LANError.badURL }
        do {
            let (data, resp) = try await session().data(from: url)
            guard let code = (resp as? HTTPURLResponse)?.statusCode else { throw LANError.network("无响应") }
            guard code == 200 else { throw LANError.http(code) }
            return try JSONDecoder().decode(PackManifest.self, from: data)
        } catch let e as LANError {
            throw e
        } catch let e as DecodingError {
            throw LANError.decode(String(describing: e))
        } catch {
            throw LANError.network(error.localizedDescription)
        }
    }
}

@MainActor
final class OfflinePack: ObservableObject {
    @Published var running = false
    @Published var finished = false
    @Published var status = ""
    @Published var doneFiles = 0
    @Published var totalFiles = 0
    @Published var bytesDone: Int64 = 0
    @Published var bytesTotal: Int64 = 0
    @Published var failedFiles = 0
    @Published var skippedFiles = 0
    @Published var errorText: String?

    private var job: Task<Void, Never>?

    var progress: Double {
        guard bytesTotal > 0 else { return 0 }
        return min(1, Double(bytesDone) / Double(bytesTotal))
    }

    func cancel() {
        job?.cancel()
        job = nil
        running = false
        status = "已取消"
    }

    func start(base: URL, kinds: [String], store: Store) {
        guard !running else { return }
        running = true
        finished = false
        errorText = nil
        doneFiles = 0
        totalFiles = 0
        bytesDone = 0
        bytesTotal = 0
        failedFiles = 0
        skippedFiles = 0
        status = "准备中…"

        job = Task { [weak self] in
            guard let self else { return }
            do {
                self.status = "拉取作品目录…"
                let cat = try await LANClient.catalogue(base)
                var m = cat.meta ?? Meta()
                if m.total == nil { m.total = cat.items.count }
                if m.updated_at == nil { m.updated_at = cat.updated_at }
                try store.save(items: cat.items, meta: m)

                self.status = "获取离线包清单…"
                let manifest = try await LANClient.manifest(base, kinds: kinds)
                self.totalFiles = manifest.files.count
                self.bytesTotal = manifest.files.reduce(0) { $0 + $1.size }
                if self.totalFiles == 0 { throw LANError.decode("清单为空") }

                try await self.downloadAll(manifest.files, base: base)

                self.status = "完成：\(self.doneFiles - self.skippedFiles) 个新增，跳过 \(self.skippedFiles) 个，失败 \(self.failedFiles) 个"
                self.finished = true
            } catch is CancellationError {
                self.status = "已取消"
            } catch {
                self.errorText = (error as NSError).localizedDescription
                self.status = "中断"
            }
            self.running = false
        }
    }

    private func downloadAll(_ files: [PackEntry], base: URL) async throws {
        let chunk = 16
        var i = 0
        while i < files.count {
            if Task.isCancelled { throw CancellationError() }
            let slice = Array(files[i..<min(i + chunk, files.count)])
            try await withThrowingTaskGroup(of: (Int, Bool).self) { group in
                for entry in slice {
                    group.addTask { [weak self] () -> (Int, Bool) in
                        let res = await Self.fetchOne(base: base, entry: entry)
                        return (res.bytes, res.skipped)
                    }
                }
                for try await r in group {
                    if Task.isCancelled { throw CancellationError() }
                    self.doneFiles += 1
                    self.bytesDone += Int64(r.0)
                    if r.1 { self.skippedFiles += 1 }
                    self.status = "下载中 \(self.doneFiles)/\(self.totalFiles)"
                }
            }
            i += chunk
        }
        // 单文件失败不中断整体
        if failedFiles > 0 {
            status = "完成（\(failedFiles) 个文件失败，可再点一次补下）"
        }
    }

    struct FetchResult {
        var bytes: Int
        var skipped: Bool
    }

    nonisolated private static func fetchOne(base: URL, entry: PackEntry) async -> FetchResult {
        let dest = MediaURL.mediaRoot.appendingPathComponent(entry.path)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path),
           let size = attrs[.size] as? NSNumber, size.int64Value == entry.size {
            return FetchResult(bytes: Int(entry.size), skipped: true)
        }
        guard let url = remoteURL(base: base, path: entry.path) else {
            return FetchResult(bytes: 0, skipped: false)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 90
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                return FetchResult(bytes: 0, skipped: false)
            }
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: dest, options: .atomic)
            return FetchResult(bytes: data.count, skipped: false)
        } catch {
            return FetchResult(bytes: 0, skipped: false)
        }
    }

    nonisolated private static func remoteURL(base: URL, path: String) -> URL? {
        let encoded = path.split(separator: "/").map { seg -> String in
            String(seg).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(seg)
        }.joined(separator: "/")
        var s = base.absoluteString
        if s.hasSuffix("/") { s.removeLast() }
        return URL(string: s + "/" + encoded)
    }

    /// 已下载占用（字节）
    static func localUsage() -> Int64 {
        let root = MediaURL.mediaRoot
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in en {
            if let v = try? url.resourceValues(forKeys: [.fileSizeKey]), let s = v.fileSize { total += Int64(s) }
        }
        return total
    }

    static func clearLocal() {
        try? FileManager.default.removeItem(at: MediaURL.mediaRoot)
    }
}
