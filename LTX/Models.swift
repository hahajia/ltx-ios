import Foundation

// MARK: - 站点数据模型（字段名与站点接口保持一致）

struct ResourceItem: Codable, Hashable, Identifiable {
    var link: String
    var type: String?
    var size: Int64?
    var pending: Bool?
    var id: String { link }
}

struct WorkItem: Codable, Hashable, Identifiable {
    var code: String
    var title: String?
    var title_zh: String?
    var actors: [String]?
    var date: String?
    var maker: String?
    var director: String?
    var score: Double?
    var votes: Int?
    var pending: Bool?
    var missing: Bool?
    var cover: String?
    var shot: String?
    var subtitle: String?
    var link: String?
    var linkType: String?
    var resources: [ResourceItem]?
    var size: Int64?
    var url: String?
    var added_at: Int64?
    var genres: [String]?

    var id: String { code }

    var displayTitle: String {
        if let t = title_zh, !t.isEmpty { return t }
        return title ?? code
    }

    var scoreValue: Double { score ?? 0 }
    var votesValue: Int { votes ?? 0 }
    var isPending: Bool { pending ?? false }
    var actorList: [String] { actors ?? [] }
    var genreList: [String] { genres ?? [] }

    var allLinks: [ResourceItem] {
        if let r = resources, !r.isEmpty { return r }
        guard let l = link, !l.isEmpty else { return [] }
        return [ResourceItem(link: l,
                             type: linkType ?? (l.hasPrefix("magnet:") ? "magnet" : "ed2k"),
                             size: size, pending: nil)]
    }

    var primaryLink: String? { allLinks.first?.link }

    func matches(_ q: String) -> Bool {
        if q.isEmpty { return true }
        let k = q.lowercased()
        if code.lowercased().contains(k) { return true }
        if (title ?? "").lowercased().contains(k) { return true }
        if (title_zh ?? "").lowercased().contains(k) { return true }
        if (maker ?? "").lowercased().contains(k) { return true }
        if (director ?? "").lowercased().contains(k) { return true }
        for a in actorList where a.lowercased().contains(k) { return true }
        for g in genreList where g.lowercased().contains(k) { return true }
        return false
    }
}

// MARK: - 元数据

/// 站点的 actors / genreTotals 是 [["名字", 数量], ...] 这种混合数组
struct NameCount: Codable, Hashable, Identifiable {
    var name: String
    var count: Int
    var id: String { name }

    init(name: String, count: Int) { self.name = name; self.count = count }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        name = try c.decode(String.self)
        count = (try? c.decode(Int.self)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(name)
        try c.encode(count)
    }
}

struct Meta: Codable {
    var total: Int?
    var updated_at: Int64?
    var statusCounts: [String: Int]?
    var actors: [NameCount]?
    var genreTotals: [NameCount]?
    var genres: [String: [String]]?
    var makerCounts: [String: Int]?
    var genreCounts: [String: Int]?
    var avatars: [String: String]?

    enum CodingKeys: String, CodingKey {
        case total, updated_at, statusCounts, actors, genreTotals, genres, makerCounts, genreCounts, avatars
    }

    init() {}

    /// 电脑端 meta.json 里 *Counts 可能是 {"名字":数量} 也可能是 [["名字",数量],…]，
    /// 两种都接受，避免数据一换格式就整包解析失败。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = try c.decodeIfPresent(Int.self, forKey: .total)
        updated_at = try c.decodeIfPresent(Int64.self, forKey: .updated_at)
        statusCounts = Self.counts(c, .statusCounts)
        makerCounts = Self.counts(c, .makerCounts)
        genreCounts = Self.counts(c, .genreCounts)
        actors = try? c.decodeIfPresent([NameCount].self, forKey: .actors)
        genreTotals = try? c.decodeIfPresent([NameCount].self, forKey: .genreTotals)
        genres = try? c.decodeIfPresent([String: [String]].self, forKey: .genres)
        avatars = try? c.decodeIfPresent([String: String].self, forKey: .avatars)
    }

    private static func counts(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [String: Int]? {
        if let dict = try? c.decodeIfPresent([String: Int].self, forKey: key) {
            return dict
        }
        if let arr = try? c.decodeIfPresent([NameCount].self, forKey: key) {
            var out: [String: Int] = [:]
            for n in arr { out[n.name] = n.count }
            return out
        }
        return nil
    }
}

func genreTitle(_ id: String, _ meta: Meta?) -> String {
    if let names = meta?.genres?[id], let first = names.first, !first.isEmpty { return first }
    return id
}

// MARK: - 本地库文件格式

struct CatalogueFile: Codable {
    var updated_at: Int64?
    var total: Int?
    var meta: Meta?
    var items: [WorkItem]
}

// MARK: - 小工具

enum Fmt {
    static let sizeF: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useMB, .useGB, .useKB]
        return f
    }()

    static func bytes(_ n: Int64?) -> String {
        guard let n, n > 0 else { return "" }
        return sizeF.string(fromByteCount: n)
    }

    static func shortTime(_ n: Int64?) -> String {
        guard let n, n > 0 else { return "" }
        let d = Date(timeIntervalSince1970: TimeInterval(n) / 1000)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}
