import SwiftUI

struct Filters {
    var query: String = ""
    var status: String = "all"          // all / ok / pending
    var subtitleOnly: Bool = false
    var actor: String?
    var genres: [String] = []
    var maker: String?
    var sort: SortKey = .score

    enum SortKey: String, CaseIterable, Identifiable {
        case score = "评分"
        case added = "入库时间"
        case date = "发行日期"
        case code = "番号"
        var id: String { rawValue }
    }
}

struct LibraryView: View {
    @EnvironmentObject var store: Store
    @State private var f = Filters()
    @State private var showSync = false
    @State private var showLAN = false
    @State private var showSettings = false
    @State private var showActorSheet = false
    @State private var showGenreSheet = false
    @State private var showMakerSheet = false

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    /// 预览用：--detail 直接打开第一部作品详情；--zoom 再自动打开大图
    private var previewArgs: [String] { ProcessInfo.processInfo.arguments }

    var body: some View {
        Group {
            if previewArgs.contains("--detail"), let first = filtered.first {
                NavigationView {
                    DetailView(item: first, meta: store.meta)
                        .navigationTitle("LTX 资源库")
                        .navigationBarTitleDisplayMode(.inline)
                }
                .navigationViewStyle(StackNavigationViewStyle())
            } else {
                mainList
            }
        }
    }

    private var mainList: some View {
        NavigationView {
            ScrollView {
                headerBar
                if store.items.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(filtered) { item in
                            NavigationLink(destination: DetailView(item: item, meta: store.meta)) {
                                WorkCard(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(Color(white: 0.05))
            .navigationTitle("LTX 资源库")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $f.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "番号 / 标题 / 女优 / 片商")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSettings = true
                    } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showLAN = true
                        } label: { Label("局域网同步（电脑端离线库）", systemImage: "wifi") }
                        Button {
                            showSync = true
                        } label: { Label("在线同步（直接连源站）", systemImage: "network") }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            // 调试/截图用：带 --lan 启动直接打开局域网同步页
            if ProcessInfo.processInfo.arguments.contains("--lan") { showLAN = true }
        }
        .sheet(isPresented: $showSync) {
            SyncView().environmentObject(store)
        }
        .sheet(isPresented: $showLAN) {
            LANView().environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
        .sheet(isPresented: $showActorSheet) {
            PickerSheet(title: "女优",
                        items: store.actorsTop.map { ($0.name, "\($0.count)") },
                        selected: f.actor) { f.actor = $0 }
        }
        .sheet(isPresented: $showGenreSheet) {
            MultiPickerSheet(title: "题材（多选＝同时满足）",
                             items: store.genreList.map { g in
                                 (id: g,
                                  name: genreTitle(g, store.meta),
                                  count: store.meta?.genreCounts?[g].map { "\($0)" } ?? "")
                             },
                             selected: $f.genres)
        }
        .sheet(isPresented: $showMakerSheet) {
            PickerSheet(title: "片商",
                        items: store.makers.map { ($0, "") },
                        selected: f.maker) { f.maker = $0 }
        }
    }

    private var headerBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                chip("全部", f.status == "all") { f.status = "all" }
                chip("已确认", f.status == "ok") { f.status = "ok" }
                chip("待确认", f.status == "pending") { f.status = "pending" }
                chip("有字幕", f.subtitleOnly) { f.subtitleOnly.toggle() }
                Spacer()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    menuChip(f.actor ?? "女优") { showActorSheet = true }
                    menuChip(f.genres.isEmpty ? "题材" : "题材 \(f.genres.count)") { showGenreSheet = true }
                    menuChip(f.maker ?? "片商") { showMakerSheet = true }
                    Menu {
                        ForEach(Filters.SortKey.allCases) { k in
                            Button {
                                f.sort = k
                            } label: {
                                if f.sort == k {
                                    Label(k.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(k.rawValue)
                                }
                            }
                        }
                    } label: {
                        chipLabel("排序：\(f.sort.rawValue)", active: true)
                    }
                    Text("匹配 \(filtered.count) 部")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.leading, 4)
                }
                .padding(.horizontal, 10)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 44))
                .foregroundColor(Color.secondary.opacity(0.6))
            Text("还没有本地数据").font(.headline)
            Text("在电脑上双击『启动局域网服务.bat』，再点下面的按钮把 PC 上的离线库拉到手机。\n也可以直接连源站，或导入电脑端的 catalogue.json。")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button("从电脑局域网同步") { showLAN = true }
                .buttonStyle(.borderedProminent)
            Button("直接连源站同步") { showSync = true }
                .buttonStyle(.bordered)
        }
        .padding(40)
        .frame(maxWidth: .infinity)
    }

    private func chip(_ title: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(title, active: on) }
            .buttonStyle(.plain)
    }

    private func menuChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(title, active: false) }
            .buttonStyle(.plain)
    }

    private func chipLabel(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? Color.accentColor.opacity(0.20) : Color(white: 0.14))
            .foregroundColor(active ? Color.accentColor : Color.primary)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(active ? Color.accentColor.opacity(0.5) : Color(white: 0.24), lineWidth: 1))
    }

    private var filtered: [WorkItem] {
        let q = f.query.trimmingCharacters(in: .whitespaces)
        var out = store.items.filter { it in
            if f.status == "ok" && it.isPending { return false }
            if f.status == "pending" && !it.isPending { return false }
            if f.subtitleOnly && (it.subtitle ?? "").isEmpty { return false }
            if let a = f.actor, !it.actorList.contains(a) { return false }
            if !f.genres.isEmpty && !f.genres.allSatisfy({ it.genreList.contains($0) }) { return false }
            if let m = f.maker, it.maker != m { return false }
            if !q.isEmpty && !it.matches(q) { return false }
            return true
        }
        switch f.sort {
        case .score: out.sort { $0.scoreValue > $1.scoreValue || ($0.scoreValue == $1.scoreValue && $0.votesValue > $1.votesValue) }
        case .added: out.sort { ($0.added_at ?? 0) > ($1.added_at ?? 0) }
        case .date: out.sort { ($0.date ?? "") > ($1.date ?? "") }
        case .code: out.sort { $0.code < $1.code }
        }
        return out
    }
}

// MARK: - 卡片

struct WorkCard: View {
    let item: WorkItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            cover
            Text(item.code)
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(item.displayTitle)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .lineLimit(2)
                .frame(height: 32, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Image(systemName: "star.fill").font(.system(size: 9)).foregroundColor(.yellow)
                Text(String(format: "%.2f", item.scoreValue)).font(.system(size: 10, weight: .medium))
                Spacer(minLength: 2)
                if !(item.subtitle ?? "").isEmpty {
                    Text("字幕").font(.system(size: 9)).foregroundColor(.cyan)
                }
            }
        }
        .padding(6)
        .background(Color(white: 0.10))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(white: 0.18), lineWidth: 0.5))
    }

    /// 封面：用 Color 铺底 + aspectRatio 锁死尺寸，再 overlay 图片，保证不溢出格子
    private var cover: some View {
        RemoteImage(url: item.cover, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topLeading) {
                if item.isPending {
                    Text("待确认")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Color.black.opacity(0.65))
                        .foregroundColor(.orange)
                        .clipShape(Capsule())
                        .padding(6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
// MARK: - 通用选择面板

struct PickerSheet: View {
    let title: String
    let items: [(String, String)]
    let selected: String?
    let onPick: (String?) -> Void
    @Environment(\.presentationMode) private var presentation
    @State private var q = ""

    init(title: String, items: [(String, String)], selected: String?, onPick: @escaping (String?) -> Void) {
        self.title = title
        self.items = items
        self.selected = selected
        self.onPick = onPick
    }

    private func close() { presentation.wrappedValue.dismiss() }

    var body: some View {
        NavigationView {
            List {
                Button("不限") { onPick(nil); close() }
                    .foregroundColor(.secondary)
                ForEach(items.filter { q.isEmpty ? true : $0.0.localizedStandardContains(q) }, id: \.0) { it in
                    Button {
                        onPick(it.0); close()
                    } label: {
                        HStack {
                            Text(it.0).foregroundColor(Color.primary)
                            Spacer()
                            if !it.1.isEmpty { Text(it.1).foregroundColor(.secondary) }
                            if selected == it.0 { Image(systemName: "checkmark").foregroundColor(Color.accentColor) }
                        }
                    }
                }
            }
            .searchable(text: $q, prompt: "搜索")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { close() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - 多选面板（题材）

struct MultiPickerSheet: View {
    let title: String
    let items: [(id: String, name: String, count: String)]
    @Binding var selected: [String]
    @Environment(\.presentationMode) private var presentation
    @State private var q = ""

    private func close() { presentation.wrappedValue.dismiss() }
    private func toggle(_ id: String) {
        if let i = selected.firstIndex(of: id) { selected.remove(at: i) } else { selected.append(id) }
    }

    var body: some View {
        NavigationView {
            List {
                ForEach(items.filter { q.isEmpty ? true : $0.name.localizedStandardContains(q) }, id: \.id) { it in
                    Button {
                        toggle(it.id)
                    } label: {
                        HStack {
                            Text(it.name).foregroundColor(Color.primary)
                            Spacer()
                            if !it.count.isEmpty {
                                Text(it.count).font(.caption).foregroundColor(.secondary)
                            }
                            Image(systemName: selected.contains(it.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(selected.contains(it.id) ? Color.accentColor : Color.secondary.opacity(0.4))
                        }
                    }
                }
            }
            .searchable(text: $q, prompt: "搜索题材")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("清除") { selected.removeAll() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { close() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
