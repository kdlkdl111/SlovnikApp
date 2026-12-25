import Foundation
import SwiftData

// MARK: - 分类枚举

enum WordDomain: String, CaseIterable, Identifiable {
    case general = "通用"
    case law = "法律"
    case economics = "经贸"
    case engineering = "工程技术"
    case medicine = "医学"
    case it = "信息技术"
    case journalism = "新闻传媒"
    case literature = "文学"
    case diplomacy = "外交"
    case education = "教育"
    case other = "其他"
    var id: String { rawValue }
}

enum PartOfSpeech: String, CaseIterable, Identifiable {
    case noun = "сущ."
    case verb = "глаг."
    case adjective = "прил."
    case adverb = "нар."
    case pronoun = "мест."
    case preposition = "предл."
    case conjunction = "союз"
    case phrase = "phrase"
    case other = "другое"
    var id: String { rawValue }
}

enum WordLevel: String, CaseIterable, Identifiable {
    case highFreq = "高频"
    case professional = "专业"
    case official = "公文"
    case rare = "低频"
    var id: String { rawValue }
}

// MARK: - 值类型

struct BilingualExample: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var ru: String
    var zh: String
    var from: String = "manual"

    init(ru: String, zh: String, from: String = "manual") {
        self.id = UUID()
        self.ru = ru
        self.zh = zh
        self.from = from
    }
}

struct ReviewEvent: Codable, Hashable {
    var t: Date
    var grade: Int
}

// MARK: - 词条模型

@Model
final class Entry {
    var word: String
    var meaning: String
    var pos: String
    var domain: String
    var forms: String
    var root: String
    var tagsRaw: String
    var examplesData: Data
    var notes: String
    var source: String
    var starred: Bool
    var createdAt: Date
    var updatedAt: Date
    var srsBox: Int
    var srsInterval: Int
    var srsDue: Date
    var srsLapses: Int
    var srsReviews: Int
    var historyData: Data

    init(
        word: String,
        meaning: String = "",
        pos: String = "",
        domain: String = "通用",
        forms: String = "",
        root: String = "",
        tags: [String] = [],
        examples: [BilingualExample] = [],
        notes: String = "",
        source: String = "",
        starred: Bool = false
    ) {
        self.word = word
        self.meaning = meaning
        self.pos = pos
        self.domain = domain
        self.forms = forms
        self.root = root
        self.tagsRaw = tags.joined(separator: ",")
        self.examplesData = (try? JSONEncoder().encode(examples)) ?? Data()
        self.notes = notes
        self.source = source
        self.starred = starred
        self.createdAt = Date()
        self.updatedAt = Date()
        self.srsBox = 0
        self.srsInterval = 0
        self.srsDue = Date()
        self.srsLapses = 0
        self.srsReviews = 0
        self.historyData = Data()
    }

    var tags: [String] {
        get { tagsRaw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
        set { tagsRaw = newValue.joined(separator: ",") }
    }

    var examples: [BilingualExample] {
        get { (try? JSONDecoder().decode([BilingualExample].self, from: examplesData)) ?? [] }
        set {
            examplesData = (try? JSONEncoder().encode(newValue)) ?? Data()
            updatedAt = Date()
        }
    }

    var history: [ReviewEvent] {
        get { (try? JSONDecoder().decode([ReviewEvent].self, from: historyData)) ?? [] }
        set { historyData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    /// 0 = 新词, 1 = 学习中, 2 = 巩固中, 3 = 已掌握
    var level: Int {
        if srsReviews == 0 { return 0 }
        if srsBox >= 4 { return 3 }
        if srsBox >= 2 { return 2 }
        return 1
    }

    var isMeaningMissing: Bool { meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var isExamplesMissing: Bool { examples.isEmpty }
    var isGrammarMissing: Bool {
        forms.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pos.isEmpty
    }

    @discardableResult
    func applyGrade(_ grade: Int) -> Date {
        var hist = history
        hist.append(ReviewEvent(t: Date(), grade: grade))
        if hist.count > 80 { hist = Array(hist.suffix(80)) }
        history = hist
        srsReviews += 1
        let now = Date()
        switch grade {
        case 1: // 重新来
            srsBox = 0
            srsInterval = 0
            srsLapses += 1
            srsDue = now.addingTimeInterval(600)
        case 2: // 困难
            srsBox = max(0, srsBox - 1)
            srsInterval = max(1, srsInterval / 2)
            srsDue = now.addingTimeInterval(TimeInterval(srsInterval * 86400))
        case 3: // 良好
            srsBox = min(7, srsBox + 1)
            let steps = [0, 1, 3, 7, 14, 30, 60, 120]
            srsInterval = steps[min(srsBox, steps.count - 1)]
            srsDue = now.addingTimeInterval(TimeInterval(srsInterval * 86400))
        default: // 4 简单
            srsBox = min(7, srsBox + 2)
            let steps = [0, 1, 3, 7, 14, 30, 60, 120]
            srsInterval = steps[min(srsBox, steps.count - 1)] + 7
            srsDue = now.addingTimeInterval(TimeInterval(srsInterval * 86400))
        }
        updatedAt = now
        return srsDue
    }
}

// MARK: - 导入导出快照

struct EntrySnapshot: Codable, Identifiable {
    var id: UUID = UUID()
    var word: String
    var meaning: String
    var pos: String
    var domain: String
    var forms: String
    var root: String
    var tags: [String]
    var examples: [BilingualExample]
    var notes: String
    var source: String
    var starred: Bool
    var createdAt: Date
    var updatedAt: Date
    var srsBox: Int
    var srsInterval: Int
    var srsDue: Date
    var srsLapses: Int
    var srsReviews: Int
    var history: [ReviewEvent]

    init(from e: Entry) {
        self.word = e.word
        self.meaning = e.meaning
        self.pos = e.pos
        self.domain = e.domain
        self.forms = e.forms
        self.root = e.root
        self.tags = e.tags
        self.examples = e.examples
        self.notes = e.notes
        self.source = e.source
        self.starred = e.starred
        self.createdAt = e.createdAt
        self.updatedAt = e.updatedAt
        self.srsBox = e.srsBox
        self.srsInterval = e.srsInterval
        self.srsDue = e.srsDue
        self.srsLapses = e.srsLapses
        self.srsReviews = e.srsReviews
        self.history = e.history
    }

    func apply(to e: Entry) {
        e.word = word
        e.meaning = meaning
        e.pos = pos
        e.domain = domain
        e.forms = forms
        e.root = root
        e.tags = tags
        e.examples = examples
        e.notes = notes
        e.source = source
        e.starred = starred
        e.createdAt = createdAt
        e.updatedAt = updatedAt
        e.srsBox = srsBox
        e.srsInterval = srsInterval
        e.srsDue = srsDue
        e.srsLapses = srsLapses
        e.srsReviews = srsReviews
        e.history = history
    }
}

// MARK: - 字符串工具

enum LexiconText {
    static let combiningAcute: UInt32 = 0x0301

    static func normalizeRu(_ s: String) -> String {
        let folded = s.lowercased()
            .replacingOccurrences(of: "\u{0301}", with: "")
            .replacingOccurrences(of: "ё", with: "е")
        return folded.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func hasAccent(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0.value == combiningAcute || $0 == "ё" || $0 == "Ё" }
    }

    static func stripAccentForSearch(_ s: String) -> String {
        normalizeRu(s)
    }

    /// 清理词典编号义项：剥离俄语括号说明、语体标注与拉丁转写，仅留中文
    static func cleanSense(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: "\\([^)]*[\\u0400-\\u052F][^)]*\\)", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "[\\u0400-\\u052F]+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "[A-Za-z\\u00C0-\\u024F\\u02B0-\\u036F\\u0370-\\u03FFˈˌ·]+", with: " ", options: .regularExpression)
        return cleanZh(t)
    }

    static func cleanZh(_ s: String) -> String {
        var out = s
        // 去除拉丁转写、国际音标、拼音残留
        let pattern = "[A-Za-zÀ-ɏʰ-˿ˈˌ·]+"
        out = out.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "[\\s,，;；.。:：]+", with: "，", options: .regularExpression)
        out = out.replacingOccurrences(of: "，+", with: "，", options: .regularExpression)
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "， "))
    }

    static func dayKey(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone.current
        return f.string(from: d)
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
        // 数字实体
        let numRe = try? NSRegularExpression(pattern: "&#(\\d+);|&#x([0-9a-fA-F]+);")
        if let re = numRe {
            let ns = out as NSString
            let matches = re.matches(in: out, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let dec = m.range(at: 1).location != NSNotFound ? Int(ns.substring(with: m.range(at: 1))) : nil
                let hex = m.range(at: 2).location != NSNotFound ? Int(ns.substring(with: m.range(at: 2)), radix: 16) : nil
                let code = dec ?? hex
                if let c = code, let scalar = UnicodeScalar(c) {
                    out = (out as NSString).replacingCharacters(in: m.range, with: String(scalar))
                }
            }
        }
        return out
    }

    static func splitBilingual(_ text: String) -> (ru: String, zh: String)? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let sep = try? NSRegularExpression(pattern: "\\s*(?:\\s*[—–]\\s*|\\s+-\\s+|\\t|\\||：|:)\\s*")
        if let re = sep, let m = re.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)), m.numberOfRanges >= 1 {
            let ru = (t as NSString).substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            let zh = (t as NSString).substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespacesAndNewlines)
            if !ru.isEmpty && !zh.isEmpty && normalizeRu(ru) != normalizeRu(zh) {
                return (ru, zh)
            }
        }
        if let idx = t.firstIndex(where: { ("\u{4E00}"..."\u{9FFF}").contains($0) }), idx != t.startIndex {
            let ru = String(t[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let zh = String(t[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !ru.isEmpty && !zh.isEmpty { return (ru, zh) }
        }
        return nil
    }
}
