import Foundation
import SwiftUI

// MARK: - 局域网客户端（壳子只做一件事：从电脑端离线库拉数据）

struct LANStatus: Codable {
    var ok: Bool?
    var items: Int?
    var total: Int?
    var images: Int?
    var shots: Int?
    var updated_at: Int64?
    var host: String?
}

enum LANError: LocalizedError {
    case badURL
    case http(Int)
    case decode(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "地址格式不对，示例：http://192.168.1.5:8790"
        case .http(let c): return "服务器返回 HTTP \(c)"
        case .decode(let m): return "数据解析失败：\(m)"
        case .network(let m): return "网络错误：\(m)"
        }
    }
}

enum LANClient {
    static func normalize(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        return URL(string: s)
    }

    static func session() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 120
        cfg.timeoutIntervalForResource = 600
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }

    static func status(_ base: URL) async throws -> LANStatus {
        let url = base.appendingPathComponent("api/status")
        do {
            let (data, resp) = try await session().data(from: url)
            guard let code = (resp as? HTTPURLResponse)?.statusCode else { throw LANError.network("无响应") }
            guard code == 200 else { throw LANError.http(code) }
            return try JSONDecoder().decode(LANStatus.self, from: data)
        } catch let e as LANError {
            throw e
        } catch let e as DecodingError {
            throw LANError.decode(String(describing: e))
        } catch {
            throw LANError.network(error.localizedDescription)
        }
    }

    static func catalogue(_ base: URL) async throws -> CatalogueFile {
        let url = base.appendingPathComponent("api/catalogue")
        var expect: Int = 0
        if let st = try? await status(base) { expect = st.items ?? 0 }

        var lastError: LANError = .network("未知错误")
        for attempt in 1...3 {
            do {
                let (data, resp) = try await session().data(from: url)
                guard let http = resp as? HTTPURLResponse else { throw LANError.network("无响应") }
                guard http.statusCode == 200 else { throw LANError.http(http.statusCode) }
                do {
                    let file = try JSONDecoder().decode(CatalogueFile.self, from: data)
                    // 完整性核对：条目数要和 /api/status 一致，否则视为传输被截断
                    if expect > 0 && file.items.count != expect {
                        throw LANError.decode("第 \(attempt) 次收到 \(data.count) 字节 / \(file.items.count) 条，应为 \(expect) 条")
                    }
                    return file
                } catch let e as DecodingError {
                    throw LANError.decode("第 \(attempt) 次收到 \(data.count) 字节：" + String(describing: e))
                }
            } catch let e as LANError {
                lastError = e
                if case .http(_) = e { break }
            } catch {
                lastError = .network(error.localizedDescription)
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
        }
        throw lastError
    }
}

// MARK: - 图片地址改写：电脑 IP 变了也能自动用当前填的地址

enum MediaURL {
    static var base: String {
        get { UserDefaults.standard.string(forKey: "lanBase") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "lanBase") }
    }

    /// 本地媒体根目录：<App>/Library/Application Support/LTX/media/…
    static var mediaRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LTX", isDirectory: true)
            .appendingPathComponent("media", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.none])
        }
        return base
    }

    /// 把 http://电脑/images/x.jpg 映射成本机的 media/images/x.jpg
    static func localFile(for remote: String) -> URL? {
        guard let u = URL(string: remote), !u.isFileURL else { return nil }
        var p = u.path
        while p.hasPrefix("/") { p.removeFirst() }
        guard !p.isEmpty, !p.contains("..") else { return nil }
        return mediaRoot.appendingPathComponent(p)
    }

    /// 显示用：本地有就直接用本地文件，没有则回落到电脑上的地址
    static func resolve(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        if let u = URL(string: raw), u.isFileURL { return raw }
        if let f = localFile(for: raw), FileManager.default.fileExists(atPath: f.path) {
            return f.absoluteString
        }
        return rewrite(raw)
    }

    static func rewrite(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        guard !base.isEmpty,
              let b = URL(string: base),
              let u = URL(string: raw),
              let host = u.host,
              isPrivate(host) || host == "localhost"
        else { return raw }
        var c = URLComponents(url: u, resolvingAgainstBaseURL: false)
        c?.scheme = b.scheme
        c?.host = b.host
        c?.port = b.port
        return c?.string ?? raw
    }

    private static func isPrivate(_ host: String) -> Bool {
        if host.hasPrefix("192.168.") || host.hasPrefix("10.") || host.hasPrefix("127.") { return true }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count > 1, let n = Int(parts[1]), n >= 16, n <= 31 { return true }
        }
        return host.hasSuffix(".local")
    }
}

// MARK: - 局域网导入界面

struct LANView: View {
    @EnvironmentObject var store: Store
    @Environment(\.presentationMode) private var presentation
    @AppStorage("lanBase") private var savedBase: String = ""

    @State private var address: String = "http://192.168.0.112:8790"
    @State private var testing = false
    @State private var importing = false
    @State private var done = false
    @State private var info: LANStatus?
    @State private var errorText: String?
    @StateObject private var pack = OfflinePack()
    @ObservedObject private var bgPack = ChunkPack.shared
    @State private var packPreparing = false
    @State private var mediaFiles = 0
    @State private var mediaBytes: Int64 = 0
    @State private var sampleText = "—"
    @State private var updateInfo = ""
    @State private var checking = false
    @State private var localSize: Int64 = 0

    private func close() { presentation.wrappedValue.dismiss() }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    TextField("http://192.168.1.5:8790", text: $address)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .font(.system(.body, design: .monospaced))
                    Button {
                        Task { await test() }
                    } label: {
                        Label(testing ? "连接中…" : "测试连接", systemImage: "wifi")
                    }
                    .disabled(address.isEmpty || testing || importing)
                } header: {
                    Text("电脑地址")
                } footer: {
                    Text("电脑上双击 LTX-iOS 里的『启动局域网服务.bat』，窗口会显示要填的地址。手机需与电脑同一个 Wi-Fi。")
                }

                if let info {
                    Section {
                        KVRow(k: "作品", v: "\(info.items ?? 0) 部")
                        KVRow(k: "封面", v: "\(info.images ?? 0) 张")
                        KVRow(k: "截图", v: "\(info.shots ?? 0) 张")
                        if let t = info.updated_at {
                            KVRow(k: "更新时间", v: Fmt.shortTime(t))
                        }
                    } header: {
                        Text("电脑端离线库")
                    }
                }

                Section {
                    Button {
                        Task { await pull() }
                    } label: {
                        HStack {
                            Label(importing ? "正在拉取…" : "拉取全部作品到本机", systemImage: "arrow.down.circle")
                            Spacer()
                            if importing { ProgressView() }
                        }
                    }
                    .disabled(importing || info == nil)
                } footer: {
                    Text("拉取后作品列表、搜索、筛选、链接都在本地可用；封面/截图在电脑开着服务时加载，看过的会缓存到手机。")
                }

                Section {
                    Button {
                        checkUpdates()
                    } label: {
                        Label("检查更新（拉目录 + 比对缺失文件）", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(checking || info == nil)

                    if checking {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在比对…").font(.caption).foregroundColor(.secondary)
                        }
                    }
                    if !updateInfo.isEmpty {
                        Text(updateInfo).font(.caption).foregroundColor(.secondary)
                    }
                    if bgPack.missingFiles > 0 {
                        Button {
                            if let base = LANClient.normalize(address) {
                                savedBase = base.absoluteString
                                MediaURL.base = base.absoluteString
                                bgPack.topUp(base: base)
                            }
                        } label: {
                            Label("补齐缺失文件（\(bgPack.missingFiles) 个 · \(Fmt.bytes(bgPack.missingBytes))）",
                                  systemImage: "square.and.arrow.down.on.square")
                        }
                        .disabled(bgPack.toppingUp)
                    }
                    if bgPack.toppingUp {
                        ProgressView(value: bgPack.topUpTotal > 0
                                     ? Double(bgPack.topUpDone) / Double(bgPack.topUpTotal) : 0)
                    }
                } header: {
                    Text("更新")
                } footer: {
                    Text("电脑上跑过『同步源站』后点这里：目录会刷新，只下载新增/缺失的封面字幕，已存在的跳过。")
                }
                Section {
                    Button {
                        localSize = OfflinePack.localUsage()
            refreshStats()
            ChunkPack.shared.repairPending { refreshStats() }
                    } label: {
                        HStack {
                            Text("已下载到本机")
                            Spacer()
                            Text(Fmt.bytes(localSize)).foregroundColor(.secondary)
                        }
                    }

                    Button {
                        startPack(kinds: ["images", "subs", "avatars"])
                    } label: {
                        Label("下载封面包（封面+字幕+头像，约 1.5 GB）", systemImage: "photo.on.rectangle")
                    }
                    .disabled(pack.running || info == nil)

                    Button {
                        startPack(kinds: ["images", "shots", "subs", "avatars"])
                    } label: {
                        Label("下载完整包（再加截图，约 9 GB）", systemImage: "square.stack.3d.up")
                    }
                    .disabled(pack.running || info == nil)

                    if pack.running || pack.finished {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: pack.progress)
                            Text(pack.status).font(.caption).foregroundColor(.secondary)
                            Text("\(pack.doneFiles)/\(pack.totalFiles) 个文件 · \(Fmt.bytes(pack.bytesDone)) / \(Fmt.bytes(pack.bytesTotal))")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    if pack.running {
                        Button("停止下载") { pack.cancel() }
                            .foregroundColor(.red)
                    }
                    if let err = pack.errorText {
                        Text(err).font(.caption2).foregroundColor(.red)
                    }
                    Divider()

                    Button {
                        startChunkPack(kinds: ["images", "subs", "avatars"])
                    } label: {
                        Label("后台分包下载：封面（锁屏也继续）", systemImage: "arrow.down.to.line")
                    }
                    .disabled(bgPack.running || info == nil)

                    Button {
                        startChunkPack(kinds: ["images", "shots", "subs", "avatars"])
                    } label: {
                        Label("后台分包下载：完整包（锁屏也继续）", systemImage: "arrow.down.to.line.circle")
                    }
                    .disabled(bgPack.running || info == nil)

                    if bgPack.running || bgPack.doneChunks > 0 {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: bgPack.progress)
                            Text(bgPack.status).font(.caption).foregroundColor(.secondary)
                            Text("\(bgPack.doneChunks)/\(bgPack.totalChunks) 个包 · \(Fmt.bytes(bgPack.doneBytes)) / \(Fmt.bytes(bgPack.totalBytes))\(bgPack.speedText)")
                            Text(bgPack.alive ? "后台保活中：切到别的 App 也会继续下载并落盘" : "正在下载")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    if bgPack.running {
                        Button("停止后台下载") { bgPack.cancelAll() }
                            .foregroundColor(.red)
                    }
                    if let e = bgPack.lastError {
                        Text(e).font(.caption2).foregroundColor(.red)
                    }

                    Button {
                        OfflinePack.clearLocal()
                        localSize = 0
                        pack.status = "已清空本机媒体"
                    } label: {
                        Label("清空已下载的图片/字幕", systemImage: "trash")
                    }
                    .foregroundColor(.red)

                    Divider()

                    Button {
                        ChunkPack.shared.repairPending { refreshStats() }
                    } label: {
                        Label("检查并修复解包（下载完没数据就点这个）", systemImage: "wrench.and.screwdriver")
                    }
                    KVRow(k: "本地媒体文件", v: "\(mediaFiles) 个")
                    KVRow(k: "样例封面", v: sampleText)
                    KVRow(k: "占用空间", v: Fmt.bytes(mediaBytes))

                } header: {
                    Text("完整离线包（把文件传到手机）")
                } footer: {
                    Text("走同一个 Wi-Fi 把封面/截图/字幕直接下到手机，下完断网也能看。已下载的会跳过，可随时续传。")
                }

                if let errorText {
                    Section {
                        Text(errorText).font(.footnote).foregroundColor(.red)
                        if let base = LANClient.normalize(address) {
                            Button {
                                openInSafari(base)
                            } label: {
                                Label("用 Safari 打开这个地址（自测连通）", systemImage: "safari")
                            }
                        }
                    } header: {
                        Text("连接失败")
                    } footer: {
                        Text("如果是 iOS 14 及以上：设置 → 隐私与安全性 → 本地网络 → 打开 LTX 的开关，然后回 App 重试。手机和电脑要在同一个 Wi-Fi。")
                    }
                }

                if done {
                    Section {
                        Label("已完成，共 \(store.items.count) 部", systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    }
                }
            }
            .navigationTitle("局域网同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { close() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("用这个地址") {
                        if let u = LANClient.normalize(address) { savedBase = u.absoluteString }
                    }
                    .disabled(LANClient.normalize(address) == nil)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !savedBase.isEmpty { address = savedBase }
            localSize = OfflinePack.localUsage()
            refreshStats()
            ChunkPack.shared.repairPending { refreshStats() }
            if !address.isEmpty { Task { await test() } }
        }
    }

    private func test() async {
        guard let base = LANClient.normalize(address) else { errorText = "地址格式不对"; return }
        testing = true
        errorText = nil
        info = nil
        do {
            let s = try await LANClient.status(base)
            info = s
            savedBase = base.absoluteString
            MediaURL.base = base.absoluteString
        } catch {
            errorText = error.localizedDescription
        }
        testing = false
    }


    private func refreshStats() {
        let st = ChunkPack.mediaStats()
        mediaFiles = st.files
        mediaBytes = st.bytes
        if let s = ChunkPack.sampleImage() {
            sampleText = "\(s.name) · \(Fmt.bytes(s.size))"
        } else {
            sampleText = "还没有本地封面"
        }
    }

    private func startChunkPack(kinds: [String]) {
        guard let base = LANClient.normalize(address) else { errorText = "地址格式不对"; return }
        savedBase = base.absoluteString
        MediaURL.base = base.absoluteString
        errorText = nil
        packPreparing = true
        Task {
            do {
                let list = try await Task.detached(priority: .userInitiated) {
                    try await LANClient.chunks(base, kinds: kinds)
                }.value
                packPreparing = false
                ChunkPack.shared.start(base: base, chunks: list.chunks)
            } catch {
                packPreparing = false
                errorText = error.localizedDescription
            }
        }
    }

    private func openInSafari(_ base: URL) {
        var c = URLComponents(url: base.appendingPathComponent("api/status"), resolvingAgainstBaseURL: false)
        c?.scheme = "http"
        if let u = c?.url { UIApplication.shared.open(u) }
    }

    private func startPack(kinds: [String]) {
        guard let base = LANClient.normalize(address) else { errorText = "地址格式不对"; return }
        savedBase = base.absoluteString
        MediaURL.base = base.absoluteString
        pack.start(base: base, kinds: kinds, store: store)
    }

    private func checkUpdates() {
        guard let base = LANClient.normalize(address) else { errorText = "地址格式不对"; return }
        checking = true
        errorText = nil
        updateInfo = ""
        let localCount = store.items.count
        Task {
            do {
                let file = try await LANClient.catalogue(base)
                var m = file.meta ?? Meta()
                if m.total == nil { m.total = file.items.count }
                if m.updated_at == nil { m.updated_at = file.updated_at }
                try store.save(items: file.items, meta: m)
                savedBase = base.absoluteString
                MediaURL.base = base.absoluteString

                let r = try await bgPack.checkUpdates(base: base,
                                                      kinds: ["images", "shots", "subs", "avatars"])
                await MainActor.run {
                    checking = false
                    updateInfo = "作品 \(localCount) → \(file.items.count) 部 · 媒体共 \(r.total) 个，缺 \(r.missing) 个 / \(Fmt.bytes(r.bytes))"
                    refreshStats()
                }
            } catch {
                checking = false
                errorText = error.localizedDescription
            }
        }
    }

    private func pull() async {
        guard let base = LANClient.normalize(address) else { return }
        importing = true
        errorText = nil
        do {
            let file = try await LANClient.catalogue(base)
            var m = file.meta ?? Meta()
            if m.total == nil { m.total = file.items.count }
            if m.updated_at == nil { m.updated_at = file.updated_at }
            try store.save(items: file.items, meta: m)
            savedBase = base.absoluteString
            MediaURL.base = base.absoluteString
            done = true
        } catch {
            errorText = error.localizedDescription
        }
        importing = false
    }
}
