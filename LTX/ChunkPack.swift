import Foundation
import UIKit
import Combine

// MARK: - 分包数据结构

struct PackChunk: Codable, Hashable {
    var group: String
    var index: Int
    var count: Int
    var bytes: Int64
    var id: String { group + "-" + String(index) }
}

struct PackChunkList: Codable {
    var total: Int
    var chunks: [PackChunk]
}

extension LANClient {
    /// 每包文件数（和电脑端 /packchunk/<group>/<per>/<index>.tar 保持一致）
    static let chunkSize = 100

    static func chunks(_ base: URL, kinds: [String]) async throws -> PackChunkList {
        var comps = URLComponents(url: base.appendingPathComponent("api/packs"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [
            URLQueryItem(name: "kinds", value: kinds.joined(separator: ",")),
            URLQueryItem(name: "per", value: String(chunkSize)),
        ]
        guard let url = comps?.url else { throw LANError.badURL }
        let (data, resp) = try await session().data(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw LANError.http((resp as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return try JSONDecoder().decode(PackChunkList.self, from: data)
    }
}

// MARK: - 分包下载（普通会话 + 内存解包 + 静音保活）

/// 不再使用后台会话：后台会话把文件放在系统临时区，App 挂起时读不到，
/// 只能"回前台重下"，等于白跑。现在改为：
///   1) 静音音频保活，切到别的 App 后本进程继续跑
///   2) 用普通会话把 tar 读进内存，直接从内存解包写盘（没有任何临时文件）
final class ChunkPack: NSObject, ObservableObject {
    static let shared = ChunkPack()

    @Published var running = false
    @Published var status = "空闲"
    @Published var totalChunks = 0
    @Published var doneChunks = 0
    @Published var failedChunks = 0
    @Published var totalBytes: Int64 = 0
    @Published var doneBytes: Int64 = 0
    @Published var unpackedFiles = 0
    @Published var alive = false
    @Published var lastError: String?
    @Published var missingFiles = 0
    @Published var missingBytes: Int64 = 0
    @Published var toppingUp = false
    @Published var topUpDone = 0
    @Published var topUpTotal = 0

    private let lock = NSLock()
    private var baseString = ""
    private var queue: [PackChunk] = []
    private var retried: Set<String> = []
    private var activeCount = 0
    private var startedAt = Date()
    private let workers = 2   // 单包最大 ~142MB，2 路并行控制内存峰值

    private var stateFile: URL {
        MediaURL.mediaRoot.deletingLastPathComponent().appendingPathComponent("resume.json")
    }

    private override init() { super.init() }

    var progress: Double { totalBytes > 0 ? min(1, Double(doneBytes) / Double(totalBytes)) : 0 }

    var speedText: String {
        let dt = Date().timeIntervalSince(startedAt)
        guard dt > 5, doneBytes > 0 else { return "" }
        return String(format: " · %.1f MB/s", (Double(doneBytes) / dt) / 1_048_576)
    }

    // MARK: 启动 / 停止

    func start(base: URL, chunks: [PackChunk]) {
        guard !running else { return }
        var s = base.absoluteString
        if s.hasSuffix("/") { s.removeLast() }
        baseString = s
        totalChunks = chunks.count
        doneChunks = 0
        failedChunks = 0
        unpackedFiles = 0
        totalBytes = chunks.reduce(Int64(0)) { $0 + $1.bytes }
        doneBytes = 0
        lastError = nil
        startedAt = Date()
        retried.removeAll()
        lock.lock(); queue = chunks; activeCount = 0; lock.unlock()

        KeepAlive.shared.start()
        alive = KeepAlive.shared.active
        running = true
        status = "开始下载 \(chunks.count) 个包（\(LANClient.chunkSize) 个文件/包）"

        for _ in 0..<workers { pump() }
    }

    func cancelAll() {
        lock.lock(); queue.removeAll(); lock.unlock()
        running = false
        KeepAlive.shared.stop()
        alive = false
        saveState([])
        status = "已停止"
    }

    // MARK: 工人

    private func nextChunk() -> PackChunk? {
        lock.lock(); defer { lock.unlock() }
        guard !queue.isEmpty else { return nil }
        return queue.removeFirst()
    }

    private func pump() {
        guard running else { return }
        guard let c = nextChunk() else {
            checkFinish()
            return
        }
        lock.lock(); activeCount += 1; lock.unlock()
        Task { [weak self] in
            await self?.fetch(c)
            guard let self else { return }
            self.lock.lock(); self.activeCount = max(0, self.activeCount - 1); self.lock.unlock()
            self.pump()
        }
    }

    private func checkFinish() {
        lock.lock()
        let active = activeCount
        let left = queue.count
        lock.unlock()
        guard active == 0, left == 0, running else { return }
        running = false
        KeepAlive.shared.stop()
        alive = false
        saveState([])
        DispatchQueue.main.async {
            self.status = self.failedChunks > 0
                ? "结束：完成 \(self.doneChunks)，失败 \(self.failedChunks)"
                : "全部完成：\(self.unpackedFiles) 个文件"
        }
    }

    private func fetch(_ c: PackChunk) async {
        let urlStr = baseString + "/packchunk/" + c.group + "/" + String(LANClient.chunkSize) + "/" + String(c.index) + ".tar"
        guard let url = URL(string: urlStr) else { return }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 120
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let code = (resp as? HTTPURLResponse)?.statusCode, code == 200 else {
                throw LANError.http((resp as? HTTPURLResponse)?.statusCode ?? -1)
            }
            let n = try TarUnpacker.unpack(data: data, into: MediaURL.mediaRoot)
            self.lock.lock(); let remain = self.queue; self.lock.unlock()
            self.saveState(remain)
            await MainActor.run {
                self.doneChunks += 1
                self.unpackedFiles += n
                self.doneBytes = min(self.totalBytes, self.doneBytes + c.bytes)
                self.status = "已完成 \(self.doneChunks)/\(self.totalChunks) 个包 · 解开 \(self.unpackedFiles) 个文件"
            }
        } catch {
            var again = false
            lock.lock()
            if !retried.contains(c.id) { retried.insert(c.id); queue.append(c); again = true }
            lock.unlock()
            await MainActor.run {
                if again {
                    self.status = "重试包 \(c.group)-\(c.index)"
                } else {
                    self.failedChunks += 1
                    self.lastError = "包 \(c.group)-\(c.index) 失败：\(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: 断点（App 被杀后可续）

    private func saveState(_ remain: [PackChunk]) {
        if remain.isEmpty {
            try? FileManager.default.removeItem(at: stateFile)
            return
        }
        let payload: [String: Any] = [
            "base": baseString,
            "entries": remain.map { ["group": $0.group, "index": $0.index, "count": $0.count, "bytes": $0.bytes] },
        ]
        if let d = try? JSONSerialization.data(withJSONObject: payload) {
            try? d.write(to: stateFile, options: .atomic)
        }
    }

    /// 上次没下完的，回 App 自动接着下
    func resumeIfNeeded() {
        guard !running else { return }
        guard let d = try? Data(contentsOf: stateFile),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let base = obj["base"] as? String,
              let arr = obj["entries"] as? [[String: Any]], !arr.isEmpty else { return }
        var list: [PackChunk] = []
        for e in arr {
            guard let g = e["group"] as? String, let i = e["index"] as? Int else { continue }
            list.append(PackChunk(group: g, index: i,
                                  count: (e["count"] as? Int) ?? 0,
                                  bytes: Int64((e["bytes"] as? NSNumber)?.int64Value ?? 0)))
        }
        guard let url = URL(string: base) else { return }
        start(base: url, chunks: list)
    }

    // MARK: - 增量更新：只补本地缺失/大小不符的文件

    private var topUpList: [PackEntry] = []

    /// 对比清单与本机文件，算出缺哪些
    func checkUpdates(base: URL, kinds: [String]) async throws -> (missing: Int, bytes: Int64, total: Int) {
        let manifest = try await Task.detached(priority: .userInitiated) {
            try await LANClient.manifest(base, kinds: kinds)
        }.value

        let missing = await Task.detached(priority: .userInitiated) { () -> [PackEntry] in
            var out: [PackEntry] = []
            let fm = FileManager.default
            for f in manifest.files {
                let dest = MediaURL.mediaRoot.appendingPathComponent(f.path)
                if let attrs = try? fm.attributesOfItem(atPath: dest.path),
                   let sz = attrs[.size] as? NSNumber, sz.int64Value == f.size { continue }
                out.append(f)
            }
            return out
        }.value

        topUpList = missing
        await MainActor.run {
            self.missingFiles = missing.count
            self.missingBytes = missing.reduce(Int64(0)) { $0 + $1.size }
        }
        return (missing.count, missing.reduce(Int64(0)) { $0 + $1.size }, manifest.files.count)
    }

    /// 只下载缺失的文件（逐条，几个到几百个，很快）
    func topUp(base: URL) {
        guard !toppingUp, !topUpList.isEmpty else { return }
        let list = topUpList
        toppingUp = true
        topUpDone = 0
        topUpTotal = list.count
        status = "补齐缺失文件 0/\(list.count)"
        KeepAlive.shared.start()
        alive = KeepAlive.shared.active

        let lock = NSLock()
        var cursor = 0
        let workers = 4
        var baseStr = base.absoluteString
        if baseStr.hasSuffix("/") { baseStr.removeLast() }

        let group = DispatchGroup()
        for _ in 0..<workers {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                while true {
                    lock.lock()
                    if cursor >= list.count { lock.unlock(); break }
                    let entry = list[cursor]; cursor += 1
                    lock.unlock()

                    let encoded = entry.path.split(separator: "/")
                        .map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }
                        .joined(separator: "/")
                    if let url = URL(string: baseStr + "/" + encoded),
                       let data = try? Data(contentsOf: url) {
                        let dest = MediaURL.mediaRoot.appendingPathComponent(entry.path)
                        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                                 withIntermediateDirectories: true,
                                                                 attributes: [.protectionKey: FileProtectionType.none])
                        try? data.write(to: dest)
                    }
                    DispatchQueue.main.async {
                        self.topUpDone += 1
                        self.status = "补齐缺失文件 \(self.topUpDone)/\(self.topUpTotal)"
                    }
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            self.toppingUp = false
            self.missingFiles = 0
            self.missingBytes = 0
            self.status = "已补齐 \(self.topUpTotal) 个文件"
            KeepAlive.shared.stop()
            self.alive = false
        }
    }

    /// 取一个本地封面做自检（文件名 + 大小）
    static func sampleImage() -> (name: String, size: Int64)? {
        let dir = MediaURL.mediaRoot.appendingPathComponent("images")
        guard let list = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]),
              let f = list.first(where: { $0.pathExtension.lowercased() == "jpg" }) else { return nil }
        let size = Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return (f.lastPathComponent, size)
    }

    /// 媒体目录统计
    static func mediaStats() -> (files: Int, bytes: Int64) {
        let root = MediaURL.mediaRoot
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return (0, 0) }
        var n = 0
        var bytes: Int64 = 0
        for case let url as URL in en {
            if let v = try? url.resourceValues(forKeys: [.fileSizeKey]), let s = v.fileSize {
                n += 1
                bytes += Int64(s)
            }
        }
        return (n, bytes)
    }

    static func normalizeProtection() {
        let fm = FileManager.default
        let root = MediaURL.mediaRoot
        for dir in [root, root.appendingPathComponent("images"), root.appendingPathComponent("shots"),
                    root.appendingPathComponent("subs"), root.appendingPathComponent("avatars")] {
            if fm.fileExists(atPath: dir.path) {
                try? fm.setAttributes([.protectionKey: FileProtectionType.none], ofItemAtPath: dir.path)
            }
        }
    }

    func repairPending(completion: (() -> Void)? = nil) {
        ChunkPack.normalizeProtection()
        completion?()
    }
}

// MARK: - tar 解包（内存版，边读边写）

enum TarUnpacker {
    private static func field(_ data: Data, _ start: Int, _ len: Int) -> String {
        var bytes: [UInt8] = []
        for i in start..<(start + len) {
            let b = data[i]
            if b == 0 { break }
            if b == 0x20 && bytes.isEmpty { continue }
            bytes.append(b)
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func unpack(data: Data, into root: URL) throws -> Int {
        var offset = 0
        var count = 0
        let fm = FileManager.default
        let total = data.count

        while offset + 512 <= total {
            let header = data.subdata(in: offset..<(offset + 512))
            if header.allSatisfy({ $0 == 0 }) { break }
            let name = field(header, 0, 100)
            let size = Int(field(header, 124, 12).trimmingCharacters(in: .whitespaces), radix: 8) ?? 0
            let type = header[156]
            let pad = (512 - size % 512) % 512
            offset += 512

            if type == 0x35 || type == 0x78 || type == 0x67 || name.isEmpty {
                offset += size + pad
                continue
            }
            guard !name.contains(".."), offset + size <= total else { break }

            let dest = root.appendingPathComponent(name)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.protectionKey: FileProtectionType.none])
            let payload = data.subdata(in: offset..<(offset + size))
            if !fm.fileExists(atPath: dest.path) {
                fm.createFile(atPath: dest.path, contents: nil,
                              attributes: [.protectionKey: FileProtectionType.none])
            }
            try payload.write(to: dest)
            offset += size + pad
            count += 1
        }
        return count
    }
}

final class LTXAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
