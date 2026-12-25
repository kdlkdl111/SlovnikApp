import Foundation

/// 轻量 HTML 解析工具：无需第三方依赖，支持常见选择器与表格抽取。
enum HTMLKit {

    static func stripTags(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "<(script|style)[\\s\\S]*?</\\1>", with: " ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</(p|div|tr|li|h[1-6])>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = LexiconText.decodeEntities(s)
        s = s.replacingOccurrences(of: "[ \\t\\r\\f\\v]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n\\s*\\n+", with: "\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalizeSpace(_ s: String) -> String {
        stripTags(s).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    static func metaDescription(_ html: String) -> String? {
        let re = try? NSRegularExpression(pattern: "<meta\\s+name=[\"']description[\"']\\s+content=[\"']([^\"']*)[\"']", options: [.caseInsensitive])
        guard let m = re?.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)), m.numberOfRanges > 1 else { return nil }
        return LexiconText.decodeEntities((html as NSString).substring(with: m.range(at: 1)))
    }

    /// 查找开标签的结束 `>` 位置（跳过引号内的 `>`）
    private static func tagEnd(_ html: String, from start: Int) -> Int? {
        let chars = Array(html)
        var i = start
        var quote: Character? = nil
        while i < chars.count {
            let c = chars[i]
            if let q = quote {
                if c == q { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == ">" {
                return i
            }
            i += 1
        }
        return nil
    }

    /// 从开标签位置找到对应闭合标签之后的位置（处理同名嵌套）
    private static func elementEnd(_ html: String, openStart: Int, tag: String) -> Int? {
        guard let openEnd = tagEnd(html, from: openStart) else { return nil }
        let ns = html as NSString
        let openTag = ns.substring(with: NSRange(location: openStart, length: openEnd - openStart + 1))
        if openTag.hasSuffix("/>") { return openEnd + 1 }
        let lower = tag.lowercased()
        let tagRe = try? NSRegularExpression(pattern: "<\\s*/?\\s*" + NSRegularExpression.escapedPattern(for: lower) + "\\b[^>]*>", options: [.caseInsensitive])
        guard let re = tagRe else { return openEnd + 1 }
        var depth = 1
        let matches = re.matches(in: html, range: NSRange(location: openEnd + 1, length: ns.length - openEnd - 1))
        for m in matches {
            let t = ns.substring(with: m.range)
            if t.hasPrefix("</") {
                depth -= 1
                if depth == 0 { return m.range.location }
            } else if !t.hasSuffix("/>") {
                depth += 1
            }
        }
        return min(ns.length, openEnd + 1 + 40000)
    }

    private struct SelectorPart {
        var tag: String?
        var id: String?
        var cls: String?
    }

    private static func parseSelector(_ raw: String) -> [SelectorPart] {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return [] }
        if s.contains(",") {
            return s.split(separator: ",").flatMap { parseSelector(String($0)) }
        }
        // 支持 "#id" / ".cls" / "tag" / "tag.cls" / "tag#id"
        let re = try? NSRegularExpression(pattern: "^([a-zA-Z0-9_-]+)?(?:#([a-zA-Z0-9_-]+))?(?:\\.([a-zA-Z0-9_-]+))?$")
        guard let m = re?.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) else { return [] }
        let ns = s as NSString
        let tag = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : nil
        let id = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : nil
        let cls = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : nil
        if tag == nil && id == nil && cls == nil { return [] }
        return [SelectorPart(tag: tag, id: id, cls: cls)]
    }

    /// 按选择器返回元素内部 HTML 片段（支持 #id、.class、tag、tag.class 及逗号分隔）
    static func select(_ html: String, selector: String) -> [String] {
        let parts = parseSelector(selector)
        if parts.isEmpty { return [] }
        let ns = html as NSString
        let openRe = try? NSRegularExpression(pattern: "<([a-zA-Z][a-zA-Z0-9_-]*)\\b([^>]*)>", options: .caseInsensitive)
        guard let re = openRe else { return [] }
        var result: [String] = []
        let matches = re.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let tag = ns.substring(with: m.range(at: 1))
            let attrs = ns.substring(with: m.range(at: 2))
            for p in parts {
                if let t = p.tag, t.lowercased() != tag.lowercased() { continue }
                if let id = p.id {
                    guard let idRe = try? NSRegularExpression(pattern: "\\bid\\s*=\\s*[\"']?" + NSRegularExpression.escapedPattern(for: id) + "[\"']?", options: [.caseInsensitive]),
                          idRe.firstMatch(in: attrs, range: NSRange(location: 0, length: (attrs as NSString).length)) != nil else { continue }
                }
                if let cls = p.cls {
                    guard let clsRe = try? NSRegularExpression(pattern: "\\bclass\\s*=\\s*[\"'][^\"']*\\b" + NSRegularExpression.escapedPattern(for: cls) + "\\b[^\"']*[\"']", options: [.caseInsensitive]),
                          clsRe.firstMatch(in: attrs, range: NSRange(location: 0, length: (attrs as NSString).length)) != nil else { continue }
                }
                if let end = elementEnd(html, openStart: m.range.location, tag: tag) {
                    let innerStart = m.range.location + m.range.length
                    if end >= innerStart {
                        result.append(ns.substring(with: NSRange(location: innerStart, length: end - innerStart)))
                    }
                }
                break
            }
        }
        return result
    }

    static func selectText(_ html: String, selector: String) -> [String] {
        select(html, selector: selector).map { normalizeSpace($0) }.filter { !$0.isEmpty }
    }

    static func firstText(_ html: String, selector: String) -> String {
        selectText(html, selector: selector).first ?? ""
    }

    /// 抽取表格为行数组
    static func tables(_ html: String) -> [[[String]]] {
        let tableHTML = select(html, selector: "table")
        var out: [[[String]]] = []
        for tb in tableHTML {
            let rows = select(tb, selector: "tr").map { row -> [String] in
                select(row, selector: "th,td").map { normalizeSpace($0) }
            }.filter { !$0.isEmpty }
            if !rows.isEmpty { out.append(rows) }
        }
        return out
    }

    /// 从文本中找带组合重音符号 U+0301 的俄语词
    static func accentedWords(_ text: String) -> [String] {
        let accent = "\u{0301}"
        let re = try? NSRegularExpression(pattern: "[А-Яа-яЁё][А-Яа-яЁё" + accent + "-]*" + accent + "[А-Яа-яЁё" + accent + "-]*")
        guard let r = re else { return [] }
        let ns = text as NSString
        return r.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]«»"))
        }
    }
}

extension String {
    func find(_ needle: String, from offset: Int = 0) -> Int {
        guard offset <= count else { return -1 }
        let start = index(startIndex, offsetBy: offset)
        guard let range = range(of: needle, range: start..<endIndex) else { return -1 }
        return distance(from: startIndex, to: range.lowerBound)
    }

    func match(_ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: self, range: NSRange(location: 0, length: (self as NSString).length)),
              m.numberOfRanges > 1 else { return nil }
        return (self as NSString).substring(with: m.range(at: 1))
    }

    var containsChinese: Bool {
        unicodeScalars.contains { $0.value >= 0x3400 && $0.value <= 0x9FFF }
    }

    var containsCyrillic: Bool {
        unicodeScalars.contains { ($0.value >= 0x0400 && $0.value <= 0x052F) }
    }
}
