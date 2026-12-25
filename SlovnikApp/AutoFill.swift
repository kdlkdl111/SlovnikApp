import Foundation
import SwiftData

struct FillOptions {
    var meaning = true
    var examples = true
    var grammar = true
    var maxExamples: Int = 4
}

/// 自动补全：严格「只填空、不覆盖手工内容」
enum AutoFill {

    @discardableResult
    static func apply(_ r: LookupResult, to entry: Entry, options: FillOptions = FillOptions(), overwrite: Bool = StoreSettings.allowOverwrite) -> Bool {
        var changed = false
        if options.meaning {
            if (entry.meaning.isEmpty || overwrite) && !r.meaning.isEmpty { entry.meaning = r.meaning; changed = true }
            if entry.notes.isEmpty && !r.grammar.isEmpty && !r.aspect.isEmpty {
                entry.notes = "\(r.pos) · \(r.aspect)"; changed = true
            }
        }
        if options.grammar {
            if !r.stressedWord.isEmpty && (overwrite || !LexiconText.hasAccent(entry.word)) && entry.word != r.stressedWord {
                entry.word = r.stressedWord; changed = true
            }
            if (entry.pos.isEmpty || overwrite) && !r.pos.isEmpty { entry.pos = r.pos; changed = true }
            if (entry.forms.isEmpty || overwrite) && !r.forms.isEmpty { entry.forms = r.forms; changed = true }
            if (entry.root.isEmpty || overwrite) && !r.root.isEmpty { entry.root = r.root; changed = true }
        }
        if options.examples {
            var list = entry.examples
            let existing = Set(list.map { LexiconText.normalizeRu($0.ru) })
            for c in r.collocations.prefix(2) where !existing.contains(LexiconText.normalizeRu(c.ru)) {
                if list.count >= options.maxExamples { break }
                list.append(c); changed = true
            }
            let existing2 = Set(list.map { LexiconText.normalizeRu($0.ru) })
            for e in r.examples.prefix(3) where !existing2.contains(LexiconText.normalizeRu(e.ru)) {
                if list.count >= options.maxExamples { break }
                list.append(e); changed = true
            }
            if changed { entry.examples = list }
        }
        if changed { entry.updatedAt = Date() }
        return changed
    }

    @discardableResult
    static func apply(_ r: LookupResult, to draft: CaptureDraft, options: FillOptions = FillOptions(), overwrite: Bool = StoreSettings.allowOverwrite) -> Bool {
        var changed = false
        if options.meaning {
            if (draft.meaning.isEmpty || overwrite) && !r.meaning.isEmpty { draft.meaning = r.meaning; changed = true }
            if draft.notes.isEmpty && !r.aspect.isEmpty { draft.notes = "\(r.pos) · \(r.aspect)".trimmingCharacters(in: .whitespaces); changed = true }
        }
        if options.grammar {
            if !r.stressedWord.isEmpty && (overwrite || !LexiconText.hasAccent(draft.word)) { draft.word = r.stressedWord; changed = true }
            if (draft.pos.isEmpty || overwrite) && !r.pos.isEmpty { draft.pos = r.pos; changed = true }
            if (draft.forms.isEmpty || overwrite) && !r.forms.isEmpty { draft.forms = r.forms; changed = true }
            if (draft.root.isEmpty || overwrite) && !r.root.isEmpty { draft.root = r.root; changed = true }
        }
        if options.examples {
            let existing = Set(draft.examples.map { LexiconText.normalizeRu($0.ru) })
            var added = false
            for c in r.collocations.prefix(2) where !existing.contains(LexiconText.normalizeRu(c.ru)) {
                if draft.examples.count >= options.maxExamples { break }
                draft.examples.append(c); added = true
            }
            let existing2 = Set(draft.examples.map { LexiconText.normalizeRu($0.ru) })
            for e in r.examples.prefix(3) where !existing2.contains(LexiconText.normalizeRu(e.ru)) {
                if draft.examples.count >= options.maxExamples { break }
                draft.examples.append(e); added = true
            }
            if added { changed = true }
        }
        return changed
    }

    static func parseBatchLines(_ text: String, defaultDomain: String, defaultSource: String) -> [CaptureDraft] {
        let sep = try? NSRegularExpression(pattern: "\\s*(?:\\s*[—–]\\s*|\\s+-\\s+|\\t|\\||：|:)\\s*")
        var out: [CaptureDraft] = []
        var seenWords: Set<String> = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            var word = ""
            var meaning = ""
            if let re = sep, let m = re.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)), m.numberOfRanges >= 2 {
                word = (line as NSString).substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
                meaning = (line as NSString).substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                word = line
            }
            guard !word.isEmpty else { continue }
            let key = LexiconText.normalizeRu(word)
            if seenWords.contains(key) { continue }
            seenWords.insert(key)
            var d = CaptureDraft()
            d.word = word
            d.meaning = meaning
            d.domain = defaultDomain
            d.source = defaultSource
            out.append(d)
        }
        return out
    }
}

final class CaptureDraft: ObservableObject, Identifiable {
    let id = UUID()
    @Published var word: String = ""
    @Published var meaning: String = ""
    @Published var pos: String = ""
    @Published var domain: String = WordDomain.general.rawValue
    @Published var forms: String = ""
    @Published var root: String = ""
    @Published var examples: [BilingualExample] = []
    @Published var notes: String = ""
    @Published var tags: String = ""
    @Published var source: String = ""

    /// @StateObject 的 wrappedValue 不可重新赋值，入库后以重置字段的方式清空表单。
    func reset() {
        word = ""; meaning = ""; pos = ""
        domain = WordDomain.general.rawValue
        forms = ""; root = ""; examples = []
        notes = ""; tags = ""; source = ""
    }

    func toEntry() -> Entry {
        let e = Entry(
            word: word.trimmingCharacters(in: .whitespacesAndNewlines),
            meaning: meaning.trimmingCharacters(in: .whitespacesAndNewlines),
            pos: pos,
            domain: domain,
            forms: forms,
            root: root,
            tags: tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
            examples: examples,
            notes: notes,
            source: source
        )
        return e
    }
}

/// 批量补齐队列：串行限速、可中止、实时进度
actor AutoFillQueue {
    static let shared = AutoFillQueue()
    private var cancelled = false

    func cancel() { cancelled = true }
    func reset() { cancelled = false }

    func run(
        words: [String],
        onProgress: @Sendable @escaping (Int, Int, String) -> Void,
        fill: @Sendable @escaping (String, LookupResult) -> Void
    ) async {
        cancelled = false
        let total = words.count
        for (i, w) in words.enumerated() {
            if cancelled { break }
            await MainActor.run { onProgress(i + 1, total, w) }
            let res = await DictionaryEngine.shared.lookup(w)
            if cancelled { break }
            await MainActor.run { fill(w, res) }
            if i + 1 < total {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
        }
    }
}
