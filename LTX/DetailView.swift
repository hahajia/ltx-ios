import SwiftUI
import UIKit

struct DetailView: View {
    let item: WorkItem
    let meta: Meta?
    @State private var copyToast: String?
    @State private var viewImage: String?

    init(item: WorkItem, meta: Meta?) {
        self.item = item
        self.meta = meta
    }

    private var args: [String] { ProcessInfo.processInfo.arguments }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    viewImage = item.cover
                } label: {
                    RemoteImage(url: item.cover, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 6) {
                    Text(item.code).font(.title3.bold())
                    Text(item.displayTitle).font(.subheadline).foregroundColor(.secondary)
                    HStack(spacing: 10) {
                        Label(String(format: "%.2f", item.scoreValue), systemImage: "star.fill")
                            .foregroundColor(.yellow)
                        Text("\(item.votesValue) 人")
                        if let d = item.date, !d.isEmpty { Text(d) }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    if let m = item.maker, !m.isEmpty {
                        Text("片商：\(m)").font(.caption).foregroundColor(.secondary)
                    }
                    if let d = item.director, !d.isEmpty {
                        Text("导演：\(d)").font(.caption).foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 2)

                if let actors = item.actors, !actors.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(actors, id: \.self) { a in
                                Text(a)
                                    .font(.caption)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(Color(white: 0.16))
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }

                if !item.genreList.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("题材").font(.caption).foregroundColor(.secondary)
                        FlowTags(tags: item.genreList.map { genreTitle($0, meta) })
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("下载链接（\(item.allLinks.count)）").font(.caption).foregroundColor(.secondary)
                        Spacer()
                        if let link = item.primaryLink {
                            Button {
                                UIPasteboard.general.string = link
                                toast("已复制链接")
                            } label: {
                                Label("复制主链接", systemImage: "doc.on.doc")
                                    .font(.caption)
                            }
                        }
                    }
                    ForEach(item.allLinks) { r in
                        LinkRow(resource: r) {
                            UIPasteboard.general.string = r.link
                            toast("已复制")
                        }
                    }
                }
                .padding(12)
                .background(Color(white: 0.10))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                if let shot = item.shot, !shot.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("截图").font(.caption).foregroundColor(.secondary)
                        Button {
                            viewImage = shot
                        } label: {
                            RemoteImage(url: shot, contentMode: .fit, fillWidth: true)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .id("shots")
                }

                HStack(spacing: 12) {
                    if let sub = item.subtitle, let u = URL(string: sub) {
                        Link(destination: u) {
                            Label("字幕", systemImage: "captions.bubble").font(.footnote)
                        }
                    }
                    if let page = item.url, let u = URL(string: page) {
                        Link(destination: u) {
                            Label("JavDB", systemImage: "safari").font(.footnote)
                        }
                    }
                    if let m = item.maker, !m.isEmpty {
                        Text(m).font(.footnote).foregroundColor(Color.secondary.opacity(0.6))
                    }
                    Spacer()
                }
                .padding(.top, 4)
            }
                .padding(14)
            }
            .onAppear {
                if args.contains("--zoom") { viewImage = item.cover }
                if args.contains("--zoomshot") { viewImage = item.shot }
                if args.contains("--scrollshots") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        withAnimation { reader.scrollTo("shots", anchor: .top) }
                    }
                }
            }
        }
        .background(Color(white: 0.05))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: Binding(
            get: { viewImage.map { ViewerTarget(url: $0) } },
            set: { if $0 == nil { viewImage = nil } }
        )) { t in
            ImageViewerSheet(url: t.url)
        }
        .overlay(alignment: .bottom) {
            if let copyToast {
                Text(copyToast)
                    .font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
    }

    private func toast(_ s: String) {
        withAnimation { copyToast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            withAnimation { copyToast = nil }
        }
    }
}

struct LinkRow: View {
    let resource: ResourceItem
    let onCopy: () -> Void

    private var typeLabel: String {
        let t = resource.type ?? (resource.link.hasPrefix("magnet:") ? "magnet" : "ed2k")
        return t.lowercased()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(typeLabel)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(typeLabel == "ed2k" ? Color.green.opacity(0.16) : Color.blue.opacity(0.16))
                .foregroundColor(typeLabel == "ed2k" ? Color.green : Color.blue)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            Text(resource.link)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundColor(.secondary)
            Spacer(minLength: 4)
            if let s = resource.size, s > 0 {
                Text(Fmt.bytes(s)).font(.system(size: 10)).foregroundColor(Color.secondary.opacity(0.6))
            }
            if resource.pending == true {
                Text("待确认").font(.system(size: 9)).foregroundColor(.orange)
            }
            Button(action: onCopy) {
                Image(systemName: "doc.on.doc").font(.system(size: 12))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }
}

struct FlowTags: View {
    let tags: [String]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(tags, id: \.self) { t in
                Text(t)
                    .font(.system(size: 11))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color(white: 0.16))
                    .clipShape(Capsule())
                    .lineLimit(1)
            }
        }
    }
}

/// fullScreenCover(item:) 需要一个 Identifiable
struct ViewerTarget: Identifiable {
    let url: String
    var id: String { url }
}
