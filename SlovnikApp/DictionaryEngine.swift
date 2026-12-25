import Foundation

// MARK: - 可配置数据源规则

struct FieldRule: Codable, Hashable {
    var selector: String = ""
    var regex: String = ""
}

struct SourceRule: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var role: String          // "zh" | "grammar"
    var adapter: String       // "dabkrs" | "bkrs" | "wiktionary" | "generic"
    var url: String
    var priority: Int = 10
    var enabled: Bool = true
    var builtin: Bool = false
    var scope: String = ""
    var fields: [String: FieldRule] = [:]
}

struct SourceConfigFile: Codable {
    var version: Int = 1
    var sources: [SourceRule]
}

// MARK: - 统一抓取结果

struct SourceOutput {
    var id: String
    var ok: Bool = false
    var error: String = ""
    var meaning: String = ""
    var senses: [String] = []
    var collocations: [BilingualExample] = []
    var examples: [BilingualExample] = []
    var ruDefinition: String = ""
    var stressedWord: String = ""
    var pos: String = ""
    var aspect: String = ""
    var root: String = ""
    var grammar: String = ""
    var forms: String = ""
    var tables: [[[String]]] = []
    var morphology: [String] = []
    var url: String = ""
}

struct SourceReport: Identifiable {
    var id: String { sourceId }
    var sourceId: String
    var name: String
    var ok: Bool
    var error: String
}

struct SourceLink: Identifiable, Hashable {
    var title: String
    var url: String
    var id: String { url }
}

struct LookupResult {
    var query: String = ""
    var meaning: String = ""
    var senses: [String] = []
    var collocations: [BilingualExample] = []
    var examples: [BilingualExample] = []
    var ruDefinition: String = ""
    var stressedWord: String = ""
    var pos: String = ""
    var aspect: String = ""
    var root: String = ""
    var grammar: String = ""
    var forms: String = ""
    var tables: [[[String]]] = []
    var reports: [SourceReport] = []
    var gramotaURL: String = ""
    var links: [SourceLink] = []
    var cached: Bool = false
    var at: Date = Date()

    var hasMeaning: Bool { !meaning.isEmpty }
    var hasGrammar: Bool { !stressedWord.isEmpty || !forms.isEmpty || !pos.isEmpty }
    var hasExamples: Bool { !collocations.isEmpty || !examples.isEmpty }
}

// MARK: - 默认数据源

enum DefaultSources {
    static let config = SourceConfigFile(sources: [
        SourceRule(id: "dabkrs", name: "大БКРС (dabkrs.com)", role: "zh", adapter: "dabkrs",
                   url: "https://dabkrs.com/slovo.php?ch={word}", priority: 10, enabled: true, builtin: true),
        SourceRule(id: "bkrs", name: "大БКРС (bkrs.info 回退)", role: "zh", adapter: "bkrs",
                   url: "https://bkrs.info/slovo.php?ch={word}", priority: 5, enabled: true, builtin: true),
        SourceRule(id: "wiktionary", name: "Викисловарь", role: "grammar", adapter: "wiktionary",
                   url: "https://ru.wiktionary.org/w/api.php?action=parse&format=json&page={word}&prop=sections",
                   priority: 10, enabled: true, builtin: true)
    ])

    static let configURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Slovnik", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sources.json")
    }()

    static func load() -> SourceConfigFile {
        guard let data = try? Data(contentsOf: configURL),
              let cfg = try? JSONDecoder().decode(SourceConfigFile.self, from: data),
              !cfg.sources.isEmpty else { return config }
        return cfg
    }

    static func save(_ cfg: SourceConfigFile) {
        guard let data = try? JSONEncoder().encode(cfg) else { return }
        try? data.write(to: configURL, options: .atomic)
    }

    static func reset() -> SourceConfigFile {
        save(config)
        return config
    }
}

// MARK: - 大БКРС 解析（dabkrs / bkrs 共用）

enum DabkrsParser {
    static func parse(html: String, word: String, url: String) -> SourceOutput {
        var out = SourceOutput(id: "", url: url)
        guard !html.isEmpty else { out.error = "空响应"; return out }

        // 访问校验页
        if html.contains("document.cookie") || html.contains("value='👇入'") {
            out.error = "站点要求 Cookie 校验"; return out
        }

        let meta = HTMLKit.metaDescription(html) ?? ""
        if !meta.isEmpty {
            let ci = meta.firstIndex(of: ":")
            if let ci = ci {
                var seg = String(meta[meta.index(after: ci)...])
                let cutRe = try? NSRegularExpression(pattern: "\\s+[А-Яа-яЁё][А-Яа-яЁё\\s-]*[-–]\\s*")
                if let m = cutRe?.firstMatch(in: seg, range: NSRange(location: 0, length: (seg as NSString).length)), m.range.location > 0 {
                    seg = (seg as NSString).substring(to: m.range.location)
                }
                out.meaning = LexiconText.cleanZh(seg)
            }
        }

        let ns = html as NSString
        let chStart = html.find("class='ch_ru'")
        var chSenses: [String] = []
        var chBlock = ""
        if chStart >= 0 {
            let toc = html.find("<div id='table_of_contents'", from: chStart)
            chBlock = ns.substring(with: NSRange(location: chStart, length: (toc > chStart ? toc : min(ns.length, chStart + 14000)) - chStart))
            let divs = HTMLKit.select(chBlock, selector: "div").map { HTMLKit.normalizeSpace($0) }
            for d in divs {
                if d.count > 180 { continue }
                if let pair = LexiconText.splitBilingual(d), pair.zh.containsChinese {
                    if !out.collocations.contains(where: { LexiconText.normalizeRu($0.ru) == LexiconText.normalizeRu(pair.ru) }) {
                        out.collocations.append(BilingualExample(ru: pair.ru, zh: pair.zh, from: "colloc"))
                    }
                }
            }
            // 编号义项：逐 div 判断 1) ... / 1. ...，跳过无中文的参见项
            let numRe = try? NSRegularExpression(pattern: "^\\s*[0-9]+[.)]\\s*")
            for d in divs where d.count <= 220 {
                guard let m = numRe?.firstMatch(in: d, range: NSRange(location: 0, length: (d as NSString).length)) else { continue }
                let body = (d as NSString).substring(from: m.range.location + m.range.length)
                if !body.containsChinese { continue }
                let s = LexiconText.cleanSense(body)
                if !s.isEmpty && !chSenses.contains(s) { chSenses.append(s) }
            }
        }

        // 多词典义项汇总
        var satsSenses: [String] = []
        let satsStart = html.find("id='sats'")
        if satsStart >= 0 {
            let lexStart = html.find("id='lexicon'", from: satsStart)
            let block = ns.substring(with: NSRange(location: satsStart, length: (lexStart > satsStart ? lexStart : min(ns.length, satsStart + 10000)) - satsStart))
            for d in HTMLKit.select(block, selector: "div").map({ HTMLKit.normalizeSpace($0) }) {
                if d.count < 180 && d.match("^[0-9]+\\.\\s*[\\u4E00-\\u9FFF]") != nil {
                    let s = LexiconText.cleanZh(d)
                    if !s.isEmpty && !satsSenses.contains(s) { satsSenses.append(s) }
                }
            }
        }

        if !chSenses.isEmpty {
            out.meaning = chSenses.prefix(5).joined(separator: "；")
            out.senses = chSenses + satsSenses
        } else if !satsSenses.isEmpty {
            out.meaning = satsSenses.prefix(5).joined(separator: "；")
            out.senses = satsSenses
        } else if out.meaning.isEmpty && !chBlock.isEmpty,
                  let first = HTMLKit.selectText(chBlock, selector: "div").first(where: { $0.containsChinese }) {
            out.meaning = LexiconText.cleanSense(first)
        }
        if out.senses.count > 8 { out.senses = Array(out.senses.prefix(8)) }

        // 双语平行例句：<div exact="..."><div>中文</div><div>俄语</div></div>
        let exStart = html.find("id='examples'")
        if exStart >= 0 {
            let exBlock = ns.substring(with: NSRange(location: exStart, length: min(ns.length - exStart, 40000)))
            let exRe = try? NSRegularExpression(pattern: "<div\\s+exact=[\"'][^\"']*[\"'][^>]*>\\s*<div>([\\s\\S]*?)</div>\\s*<div>([\\s\\S]*?)</div>\\s*</div>")
            if let re = exRe {
                for m in re.matches(in: exBlock, range: NSRange(location: 0, length: (exBlock as NSString).length)) {
                    let zh = HTMLKit.normalizeSpace((exBlock as NSString).substring(with: m.range(at: 1)))
                        .replacingOccurrences(of: "[i]", with: "").replacingOccurrences(of: "[/i]", with: "")
                    let ru = HTMLKit.normalizeSpace((exBlock as NSString).substring(with: m.range(at: 2)))
                        .replacingOccurrences(of: "[i]", with: "").replacingOccurrences(of: "[/i]", with: "")
                    guard !zh.isEmpty, !ru.isEmpty, zh.containsChinese, ru.containsCyrillic else { continue }
                    if out.examples.contains(where: { LexiconText.normalizeRu($0.ru) == LexiconText.normalizeRu(ru) }) { continue }
                    out.examples.append(BilingualExample(ru: ru, zh: zh, from: "corpus"))
                }
            }
            // 正则未命中时的兜底：逐条 exact 块拆中俄
            if out.examples.isEmpty {
                for block in HTMLKit.select(exBlock, selector: "div[exact]") {
                    let texts = HTMLKit.selectText(block, selector: "div").filter { !$0.isEmpty }
                    if texts.count >= 2 {
                        let zh = texts[0].replacingOccurrences(of: "[i]", with: "")
                        let ru = texts[1].replacingOccurrences(of: "[i]", with: "")
                        if zh.containsChinese && ru.containsCyrillic {
                            out.examples.append(BilingualExample(ru: ru, zh: zh, from: "corpus"))
                        }
                    }
                }
            }
            out.examples.sort { score($0) > score($1) }
            if out.examples.count > 16 { out.examples = Array(out.examples.prefix(16)) }
        }

        // 俄语释义
        let lexStart = html.find("id='lexicon'")
        if lexStart >= 0 {
            let next = html.find("id='morphology_db'", from: lexStart)
            let block = ns.substring(with: NSRange(location: lexStart, length: (next > lexStart ? next : min(ns.length, lexStart + 3000)) - lexStart))
            let txt = HTMLKit.normalizeSpace(block)
                .replacingOccurrences(of: "^толкование:\\s*", with: "", options: .regularExpression)
            if !txt.isEmpty { out.ruDefinition = String(txt.prefix(900)) }
        }

        // 带重音形态表
        let morphStart = html.find("id='morphology_db_words'")
        if morphStart >= 0 {
            let block = ns.substring(with: NSRange(location: morphStart, length: min(ns.length - morphStart, 6000)))
            for m in HTMLKit.selectText(block, selector: ".morph") {
                if m.containsCyrillic && !out.morphology.contains(m) { out.morphology.append(m) }
            }
        }

        out.ok = !out.meaning.isEmpty || !out.examples.isEmpty || !out.collocations.isEmpty
        if !out.ok { out.error = "未解析到释义或例句" }
        return out
    }

    private static func score(_ e: BilingualExample) -> Int {
        var s = 0
        if e.from == "corpus" { s += 1 }
        if e.ru.contains(where: { "。！？.!?".contains($0) }) { s += 2 }
        if e.ru.count >= 25 && e.ru.count <= 180 { s += 2 }
        return s
    }
}

// MARK: - Викисловарь 解析

enum WiktionaryParser {
    static func parse(sectionsJSON: Data, morphHTML: String, query: String, url: String) -> SourceOutput {
        var out = SourceOutput(id: "", url: url)
        let target = LexiconText.normalizeRu(query)
        let prose = HTMLKit.normalizeSpace(morphHTML)

        // 词性、体貌、词根
        let posRe = try? NSRegularExpression(pattern: "(существительное|глагол|прилагательное|наречие|местоимение|предлог|союз|фразеологизм)", options: [.caseInsensitive])
        if let m = posRe?.firstMatch(in: prose, range: NSRange(location: 0, length: (prose as NSString).length)) {
            let raw = ((prose as NSString).substring(with: m.range) as NSString).lowercased
            if raw.contains("существительное") { out.pos = "сущ." }
            else if raw.contains("глагол") { out.pos = "глаг." }
            else if raw.contains("прилагательное") { out.pos = "прил." }
            else if raw.contains("наречие") { out.pos = "нар." }
            else if raw.contains("местоимение") { out.pos = "мест." }
            else if raw.contains("предлог") { out.pos = "предл." }
            else if raw.contains("союз") { out.pos = "союз" }
        }
        if prose.contains("совершенный вид") { out.aspect = "совершенный вид" }
        else if prose.contains("несовершенный вид") { out.aspect = "несовершенный вид" }

        if let rootRe = try? NSRegularExpression(pattern: "корень:\\s*([А-Яа-яЁё\\-]+)"),
           let m = rootRe.firstMatch(in: prose, range: NSRange(location: 0, length: (prose as NSString).length)), m.numberOfRanges > 1 {
            out.root = (prose as NSString).substring(with: m.range(at: 1))
        }

        if let gram = prose.match(#"Морфологические и синтаксические свойства\s*(.{0,220})"#) {
            out.grammar = gram
        }

        // 表格（变格 / 变位）
        out.tables = HTMLKit.tables(morphHTML)
        for tb in out.tables {
            if tb.count >= 3 {
                if out.forms.isEmpty {
                    out.forms = tb.prefix(14).map { $0.joined(separator: " / ") }.joined(separator: "; ")
                }
                // 重音优先取与查询词同形的主格 / 不定式
                if out.stressedWord.isEmpty {
                    for row in tb {
                        if row.count >= 2 && (row[0].hasPrefix("Им.") || row[0].hasPrefix("инф.") || row[0].hasPrefix("1 л.")) {
                            let form = row[1].trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]"))
                            if form.contains("\u{0301}") && LexiconText.normalizeRu(form) == target {
                                out.stressedWord = form; break
                            }
                        }
                    }
                }
            }
        }

        // 全文与加粗词中找同形带重音词
        if out.stressedWord.isEmpty {
            let bold = HTMLKit.select(morphHTML, selector: "b").map { HTMLKit.normalizeSpace($0) }
            let all = bold + HTMLKit.accentedWords(prose)
            for w in all {
                let clean = w.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]«»"))
                if clean.contains("\u{0301}") && LexiconText.normalizeRu(clean) == target {
                    out.stressedWord = clean; break
                }
            }
        }
        if out.stressedWord.isEmpty, let first = HTMLKit.accentedWords(prose).first,
           LexiconText.normalizeRu(first) == target {
            out.stressedWord = first
        }

        out.ok = !out.stressedWord.isEmpty || !out.forms.isEmpty || !out.pos.isEmpty
        if !out.ok { out.error = "未解析到语法数据" }
        return out
    }
}

// MARK: - 通用网页适配器

enum GenericParser {
    static func parse(html: String, rule: SourceRule, word: String, url: String) -> SourceOutput {
        var out = SourceOutput(id: "", url: url)
        let scopeHTML = rule.scope.isEmpty ? html : (HTMLKit.select(html, selector: rule.scope).first ?? html)
        let f = rule.fields

        func texts(_ key: String) -> [String] {
            guard let fr = f[key], !fr.selector.isEmpty else { return [] }
            var items = HTMLKit.selectText(scopeHTML, selector: fr.selector)
            let rx = fr.regex
            if !rx.isEmpty,
               let re = try? NSRegularExpression(pattern: rx) {
                items = items.compactMap { s in
                    let m = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
                    guard let m = m, m.numberOfRanges > 1 else { return nil }
                    return (s as NSString).substring(with: m.range(at: 1))
                }
            }
            return items.filter { !$0.isEmpty }
        }
        func first(_ key: String) -> String { texts(key).first ?? "" }

        out.meaning = LexiconText.cleanZh(first("meaning"))
        out.senses = texts("senses").map { LexiconText.cleanZh($0) }.filter { !$0.isEmpty }
        if out.meaning.isEmpty && !out.senses.isEmpty { out.meaning = out.senses.prefix(5).joined(separator: "；") }
        out.ruDefinition = first("ruDefinition")
        out.stressedWord = first("stressedWord")
        out.pos = first("pos")
        out.aspect = first("aspect")
        out.root = first("root")
        out.grammar = first("grammar")
        out.forms = first("forms")

        let bilingual = texts("bilingual") + texts("examples")
        for item in bilingual {
            if let pair = LexiconText.splitBilingual(item) {
                let ex = BilingualExample(ru: pair.ru, zh: pair.zh, from: rule.id)
                if !out.examples.contains(where: { LexiconText.normalizeRu($0.ru) == LexiconText.normalizeRu(ex.ru) }) {
                    out.examples.append(ex)
                }
            } else if item.containsChinese {
                out.collocations.append(BilingualExample(ru: word, zh: item, from: rule.id))
            } else if item.containsCyrillic {
                out.collocations.append(BilingualExample(ru: item, zh: "", from: rule.id))
            }
        }
        out.ok = !out.meaning.isEmpty || !out.examples.isEmpty || !out.collocations.isEmpty || !out.stressedWord.isEmpty || !out.forms.isEmpty
        if !out.ok { out.error = "选择器未命中内容" }
        return out
    }
}

// MARK: - 多源融合（只填空，不覆盖手工内容）

enum LookupMerger {
    static func merge(query: String, outputs: [SourceOutput], rules: [SourceRule], reports: [SourceReport]) -> LookupResult {
        var res = LookupResult(query: query, reports: reports)
        let ruleMap = Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0) })
        let sorted = outputs.sorted { a, b in
            let pa = ruleMap[a.id]?.priority ?? 0
            let pb = ruleMap[b.id]?.priority ?? 0
            if pa != pb { return pa > pb }
            return (ruleMap[a.id]?.role == "grammar") ? false : true
        }

        for o in sorted {
            let role = ruleMap[o.id]?.role ?? "zh"
            if role == "grammar" {
                if res.stressedWord.isEmpty { res.stressedWord = o.stressedWord }
                if res.pos.isEmpty { res.pos = o.pos }
                if res.aspect.isEmpty { res.aspect = o.aspect }
                if res.root.isEmpty { res.root = o.root }
                if res.grammar.isEmpty { res.grammar = o.grammar }
                if res.forms.isEmpty { res.forms = o.forms }
                if res.tables.isEmpty { res.tables = o.tables }
            } else {
                if res.meaning.isEmpty { res.meaning = o.meaning }
                if res.ruDefinition.isEmpty { res.ruDefinition = o.ruDefinition }
                for s in o.senses where !res.senses.contains(s) { res.senses.append(s) }
            }
            for c in o.collocations where !containsExample(res.collocations, c) { res.collocations.append(c) }
            for e in o.examples where !containsExample(res.examples, e) { res.examples.append(e) }
            if !o.url.isEmpty && !res.links.contains(where: { $0.url == o.url }) {
                res.links.append(SourceLink(title: ruleMap[o.id]?.name ?? o.id, url: o.url))
            }
        }

        // dabkrs 形态表可作重音回退
        if res.stressedWord.isEmpty {
            let key = LexiconText.normalizeRu(query)
            for o in sorted where (ruleMap[o.id]?.role ?? "zh") != "grammar" {
                if let hit = o.morphology.first(where: { LexiconText.normalizeRu($0) == key && $0.containsCyrillic }) {
                    res.stressedWord = hit
                    break
                }
            }
        }
        res.gramotaURL = "https://gramota.ru/slovari/dic/?word=" + (query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "") + "&all=x"
        res.links.append(SourceLink(title: "Грамота.ру ↗", url: res.gramotaURL))
        return res
    }

    private static func containsExample(_ list: [BilingualExample], _ e: BilingualExample) -> Bool {
        list.contains { LexiconText.normalizeRu($0.ru) == LexiconText.normalizeRu(e.ru) }
    }
}

// MARK: - 网络抓取引擎

actor DictionaryEngine {
    static let shared = DictionaryEngine()

    private var cache: [String: (Date, LookupResult)] = [:]
    private let cacheTTL: TimeInterval = 3600
    private var dabkrsToken: String = ""
    private var lastWikiRequest: Date = Date.distantPast
    private let wikiGap: TimeInterval = 1.8
    private let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    func clearCache() { cache.removeAll() }

    func lookup(_ rawWord: String) async -> LookupResult {
        let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        if word.isEmpty { return LookupResult() }
        let key = LexiconText.normalizeRu(word)
        if let hit = cache[key], Date().timeIntervalSince(hit.0) < cacheTTL {
            var cached = hit.1
            cached.cached = true
            return cached
        }
        let cfg = DefaultSources.load()
        let enabled = cfg.sources.filter { $0.enabled }
        var outputs: [SourceOutput] = []
        var reports: [SourceReport] = []

        for rule in enabled {
            do {
                var out = try await fetch(rule: rule, word: word)
                out.id = rule.id
                outputs.append(out)
                reports.append(SourceReport(sourceId: rule.id, name: rule.name, ok: out.ok, error: out.error))
                if rule.adapter == "dabkrs" && out.ok,
                   !enabled.contains(where: { $0.adapter == "bkrs" }) {
                    // 无回退源，正常继续
                }
            } catch {
                reports.append(SourceReport(sourceId: rule.id, name: rule.name, ok: false, error: String(describing: error)))
            }
        }
        var res = LookupMerger.merge(query: word, outputs: outputs, rules: enabled, reports: reports)
        res.cached = false
        cache[key] = (Date(), res)
        return res
    }

    private func fetch(rule: SourceRule, word: String) async throws -> SourceOutput {
        switch rule.adapter {
        case "dabkrs": return try await fetchDabkrs(rule: rule, word: word)
        case "bkrs": return try await fetchBkrs(rule: rule, word: word)
        case "wiktionary": return try await fetchWiktionary(rule: rule, word: word)
        default: return try await fetchGeneric(rule: rule, word: word)
        }
    }

    private func request(_ urlString: String, headers: [String: String] = [:], method: String = "GET", body: Data? = nil, timeout: TimeInterval = 20) async throws -> (String, HTTPURLResponse) {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("ru-RU,ru;q=0.9,zh-CN;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        req.setValue("gzip, deflate, br", forHTTPHeaderField: "Accept-Encoding")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body = body { req.httpBody = body }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1251) ?? ""
        return (text, http)
    }

    private func ensureDabkrsSession(host: String) async -> String {
        if !dabkrsToken.isEmpty { return dabkrsToken }
        do {
            let (home, _) = try await request("https://" + host + "/")
            let re = try NSRegularExpression(pattern: "ca=([a-f0-9]{6,16})")
            if let m = re.firstMatch(in: home, range: NSRange(location: 0, length: (home as NSString).length)), m.numberOfRanges > 1 {
                let token = (home as NSString).substring(with: m.range(at: 1))
                _ = try? await request("https://" + host + "/", headers: ["Content-Type": "application/x-www-form-urlencoded"],
                                       method: "POST", body: ("ca=" + token).data(using: .utf8))
                dabkrsToken = token
            }
        } catch {}
        return dabkrsToken
    }

    private func fetchDabkrs(rule: SourceRule, word: String) async throws -> SourceOutput {
        let host = rule.url.contains("bkrs.info") ? "bkrs.info" : "dabkrs.com"
        let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let url = "https://" + host + "/slovo.php?ch=" + encoded
        var token = await ensureDabkrsSession(host: host)
        var (html, _) = try await request(url, headers: ["Cookie": "ca=" + token], timeout: 25)
        if html.contains("document.cookie") || html.contains("value='👇入'") {
            dabkrsToken = ""
            token = await ensureDabkrsSession(host: host)
            (html, _) = try await request(url, headers: ["Cookie": "ca=" + token], timeout: 25)
        }
        return DabkrsParser.parse(html: html, word: word, url: url)
    }

    private func fetchBkrs(rule: SourceRule, word: String) async throws -> SourceOutput {
        let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let url = "https://bkrs.info/slovo.php?ch=" + encoded
        var token = await ensureDabkrsSession(host: "bkrs.info")
        var (html, _) = try await request(url, headers: ["Cookie": "ca=" + token], timeout: 25)
        if html.contains("document.cookie") || html.contains("value='👇入'") {
            dabkrsToken = ""
            token = await ensureDabkrsSession(host: "bkrs.info")
            (html, _) = try await request(url, headers: ["Cookie": "ca=" + token], timeout: 25)
        }
        return DabkrsParser.parse(html: html, word: word, url: url)
    }

    private func fetchWiktionary(rule: SourceRule, word: String) async throws -> SourceOutput {
        let page = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let api = "https://ru.wiktionary.org/w/api.php"
        let url = "https://ru.wiktionary.org/wiki/" + page
        let wait = wikiGap - Date().timeIntervalSince(lastWikiRequest)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        lastWikiRequest = Date()
        let (secText, secResp) = try await request(api + "?action=parse&format=json&page=" + page + "&prop=sections", timeout: 20)
        lastWikiRequest = Date()
        if secResp.statusCode == 429 {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            lastWikiRequest = Date()
            let retry = try await request(api + "?action=parse&format=json&page=" + page + "&prop=sections", timeout: 20)
            return try await parseWiki(sectionsData: Data(retry.0.utf8), api: api, page: page, word: word, url: url)
        }
        return try await parseWiki(sectionsData: Data(secText.utf8), api: api, page: page, word: word, url: url)
    }

    private func parseWiki(sectionsData: Data, api: String, page: String, word: String, url: String) async throws -> SourceOutput {
        guard let json = try? JSONSerialization.jsonObject(with: sectionsData) as? [String: Any],
              let parse = json["parse"] as? [String: Any],
              let sections = parse["sections"] as? [[String: Any]] else {
            return SourceOutput(id: "wiktionary", ok: false, error: "维基词典 API 无响应", url: url)
        }
        let morph = sections.first { s in
            let line = s["line"] as? String ?? ""
            return line.localizedCaseInsensitiveContains("Морфологические")
        }
        guard let idx = morph?["index"] as? Int else {
            return SourceOutput(id: "wiktionary", ok: false, error: "词条无语法章节", url: url)
        }
        let wait = wikiGap - Date().timeIntervalSince(lastWikiRequest)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        lastWikiRequest = Date()
        let (txt, _) = try await request(api + "?action=parse&format=json&page=" + page + "&prop=text&section=" + String(idx), timeout: 20)
        lastWikiRequest = Date()
        let html = (try? JSONSerialization.jsonObject(with: Data(txt.utf8)) as? [String: Any])?["parse"] as? [String: Any]
        let body = ((html?["text"] as? [String: Any])?["*"] as? String) ?? ""
        return WiktionaryParser.parse(sectionsJSON: sectionsData, morphHTML: body, query: word, url: url)
    }

    private func fetchGeneric(rule: SourceRule, word: String) async throws -> SourceOutput {
        let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let url = rule.url.replacingOccurrences(of: "{word}", with: encoded)
        let (html, resp) = try await request(url, timeout: 20)
        guard resp.statusCode == 200 else {
            return SourceOutput(id: rule.id, ok: false, error: "HTTP \(resp.statusCode)", url: url)
        }
        return GenericParser.parse(html: html, rule: rule, word: word, url: url)
    }
}
