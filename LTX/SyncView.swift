import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 同步页（WKWebView 过验证 + 页面内采集）

struct SyncView: View {
    @EnvironmentObject var store: Store
    @Environment(\.presentationMode) private var presentation
    @StateObject private var engine = SyncEngine()

    private func close() {
        engine.stopAll()
        store.reload()
        presentation.wrappedValue.dismiss()
    }

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                WebViewBox(webView: engine.webView)
                    .ignoresSafeArea(edges: .bottom)

                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(engine.finished ? Color.green : (engine.running ? Color.orange : Color.gray))
                            .frame(width: 8, height: 8)
                        Text(engine.status)
                            .font(.footnote)
                            .lineLimit(2)
                        Spacer()
                    }
                    if engine.running || engine.progress > 0 {
                        ProgressView(value: engine.progress)
                    }
                    if let err = engine.errorText {
                        Text(err)
                            .font(.caption2)
                            .foregroundColor(.red)
                            .lineLimit(3)
                    }
                    HStack(spacing: 10) {
                        Button {
                            engine.reload()
                        } label: {
                            Label("重新加载", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(BorderlessButtonStyle())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color(white: 0.20))
                        .clipShape(Capsule())

                        Button {
                            engine.startSync()
                        } label: {
                            Label(engine.running ? "同步中…" : "开始同步", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(BorderlessButtonStyle())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(engine.verified && !engine.running ? Color.accentColor : Color(white: 0.25))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .disabled(!engine.verified || engine.running)

                        Spacer()

                        Button(engine.finished ? "完成" : "关闭") { close() }
                            .buttonStyle(BorderlessButtonStyle())
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(white: 0.20))
                            .clipShape(Capsule())
                    }
                }
                .padding(12)
                .background(Color(white: 0.10).opacity(0.96))
            }
            .navigationTitle("同步源站")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear { engine.load() }
    }
}

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.presentationMode) private var presentation
    @State private var showImporter = false
    @State private var shareURL: URL?
    @State private var alert: String?

    private func close() { presentation.wrappedValue.dismiss() }

    var body: some View {
        NavigationView {
            List {
                Section {
                    KVRow(k: "作品数", v: "\(store.items.count)")
                    KVRow(k: "源站总数", v: "\(store.meta?.total ?? store.items.count)")
                    if let u = store.updatedAt {
                        KVRow(k: "数据时间", v: Fmt.shortTime(u))
                    }
                    KVRow(k: "有封面", v: "\(store.items.filter { !($0.cover ?? "").isEmpty }.count)")
                } header: {
                    Text("本地数据")
                }

                Section {
                    Button {
                        showImporter = true
                    } label: { Label("导入 catalogue.json（电脑端同步出来的）", systemImage: "tray.and.arrow.down") }

                    Button {
                        if let u = try? store.exportURL() { shareURL = u }
                    } label: { Label("导出本地数据", systemImage: "square.and.arrow.up") }

                    Button {
                        ImageStore.shared.clearDisk()
                        alert = "图片缓存已清理"
                    } label: { Label("清除图片缓存", systemImage: "photo.on.rectangle.angled") }

                    Button {
                        store.clear()
                        alert = "本地数据已清空"
                    } label: { Label("清空本地数据", systemImage: "trash") }
                        .foregroundColor(.red)
                } header: {
                    Text("操作")
                }

                Section {
                    Text("采集方式与电脑端一致：电脑端跑『同步源站.bat』把作品库更新好，手机在局域网里用『局域网同步』一键拉取（作品、封面、截图、字幕都在电脑上）。")
                        .font(.footnote)
                    Text("作品信息与链接整理自公开网络，仅作索引；版权归原作者与版权方所有。")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } header: {
                    Text("说明")
                }
            }
            .listStyle(GroupedListStyle())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { close() }
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    do { try store.importCatalogue(from: url) }
                    catch { alert = "导入失败：\(error.localizedDescription)" }
                case .failure(let e):
                    alert = "导入失败：\(e.localizedDescription)"
                }
            }
            .sheet(item: Binding(get: { shareURL.map(ShareBox.init) },
                                 set: { shareURL = $0?.url })) { box in
                ShareSheet(items: [box.url])
            }
            .alert(isPresented: Binding(get: { alert != nil },
                                        set: { if !$0 { alert = nil } })) {
                Alert(title: Text("提示"), message: Text(alert ?? ""), dismissButton: .default(Text("好")) { alert = nil })
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

struct KVRow: View {
    let k: String
    let v: String
    var body: some View {
        HStack {
            Text(k)
            Spacer()
            Text(v).foregroundColor(.secondary)
        }
    }
}

struct ShareBox: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
