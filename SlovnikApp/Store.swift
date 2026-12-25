import Foundation
import SwiftData

enum StoreSettings {
    static let autoLookupKey = "autoLookup"
    static let autoFillKey = "autoFill"
    static let seededKey = "seeded"
    static let overwriteKey = "allowOverwrite"

    static var allowOverwrite: Bool {
        get { UserDefaults.standard.bool(forKey: overwriteKey) }
        set { UserDefaults.standard.set(newValue, forKey: overwriteKey) }
    }
    static var autoLookup: Bool {
        get { UserDefaults.standard.bool(forKey: autoLookupKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoLookupKey) }
    }
    static var autoFill: Bool {
        get { UserDefaults.standard.bool(forKey: autoFillKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoFillKey) }
    }
    static var seeded: Bool {
        get { UserDefaults.standard.bool(forKey: seededKey) }
        set { UserDefaults.standard.set(newValue, forKey: seededKey) }
    }
}

enum CSV {
    static func escape(_ s: String) -> String {
        if s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var cell = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        cell.append("\""); i += 1
                    } else { inQuotes = false }
                } else { cell.append(c) }
            } else {
                if c == "\"" { inQuotes = true }
                else if c == "," { row.append(cell); cell = "" }
                else if c == "\n" {
                    row.append(cell); cell = ""
                    if !row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { rows.append(row) }
                    row = []
                } else if c != "\r" { cell.append(c) }
            }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty {
            row.append(cell)
            if !row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { rows.append(row) }
        }
        return rows
    }
}

enum ExportImport {
    static func exportJSON(_ entries: [Entry]) -> String {
        let snaps = entries.map { EntrySnapshot(from: $0) }
        guard let data = try? JSONEncoder.pretty.encode(snaps),
              let s = String(data: data, encoding: .utf8) else { return "[]" }
        return s
    }

    static func importJSON(_ text: String, into context: ModelContext) -> Int {
        guard let data = text.data(using: .utf8),
              let snaps = try? JSONDecoder.iso.decode([EntrySnapshot].self, from: data) else { return 0 }
        let existing = Set((try? context.fetch(FetchDescriptor<Entry>()))?.map { LexiconText.normalizeRu($0.word) } ?? [])
        var added = 0
        for s in snaps {
            let key = LexiconText.normalizeRu(s.word)
            if key.isEmpty || existing.contains(key) { continue }
            let e = Entry(word: s.word)
            s.apply(to: e)
            context.insert(e)
            added += 1
        }
        try? context.save()
        return added
    }

    static func exportCSV(_ entries: [Entry]) -> String {
        var lines = ["word,meaning,pos,domain,forms,root,tags,examples,notes,source"]
        for e in entries {
            let ex = e.examples.map { "\($0.ru) — \($0.zh)" }.joined(separator: " | ")
            let cols = [e.word, e.meaning, e.pos, e.domain, e.forms, e.root, e.tags.joined(separator: ","), ex, e.notes, e.source]
            lines.append(cols.map { CSV.escape($0) }.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    static func importCSV(_ text: String, into context: ModelContext) -> Int {
        let rows = CSV.parse(text)
        guard rows.count > 1 else { return 0 }
        let header = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func col(_ row: [String], _ name: String) -> String {
            guard let i = header.firstIndex(of: name), i < row.count else { return "" }
            return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let existing = Set((try? context.fetch(FetchDescriptor<Entry>()))?.map { LexiconText.normalizeRu($0.word) } ?? [])
        var added = 0
        for row in rows.dropFirst() {
            let word = col(row, "word")
            let key = LexiconText.normalizeRu(word)
            if key.isEmpty || existing.contains(key) { continue }
            let e = Entry(word: word)
            e.meaning = col(row, "meaning")
            e.pos = col(row, "pos")
            let dom = col(row, "domain")
            if !dom.isEmpty { e.domain = dom }
            e.forms = col(row, "forms")
            e.root = col(row, "root")
            e.tags = col(row, "tags").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            e.notes = col(row, "notes")
            e.source = col(row, "source")
            let exText = col(row, "examples")
            if !exText.isEmpty {
                e.examples = exText.split(separator: "|").compactMap { part in
                    if let pair = LexiconText.splitBilingual(String(part)) {
                        return BilingualExample(ru: pair.ru, zh: pair.zh, from: "import")
                    }
                    return nil
                }
            }
            context.insert(e)
            added += 1
        }
        try? context.save()
        return added
    }
}

extension JSONEncoder {
    static let pretty: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}

extension JSONDecoder {
    static let iso: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

enum SeedCorpus {
    static func entries() -> [Entry] {
        let rows: [(String, String, String, String, String, String, String)] = [
            ("перево́д", "翻译，译文；汇款；换算", "сущ.", "通用", "перевода, переводу, перевод", "перевод", "«Перевод текста требует точности.»|文本翻译要求准确。"),
            ("перево́дчик", "翻译员，口译员；译码器", "сущ.", "通用", "переводчика, переводчику", "перевод", "«Работать переводчиком на переговорах.»|在谈判中担任口译。"),
            ("перевести́", "翻译；转达；汇（款）；使转向", "глаг.", "通用", "переведу, переведёшь, перевёл", "вести", "«Как это перевести на китайский?»|这个怎么翻译成中文？"),
            ("догово́р", "合同，契约；条约，协定", "сущ.", "法律", "договора, договору, договор", "оговор", "«Заключить договор на поставку.»|签订供货合同。"),
            ("счёт", "账单，发票；账户；计算；比分", "сущ.", "经贸", "счёта, счёту, счёт", "считать", "«Выставить счёт заказчику.»|给客户开具账单。"),
            ("поста́вка", "供货，交付，供应", "сущ.", "经贸", "поставки, поставке, поставку", "постав", "«Поставка производится по графику.»|按进度表供货。"),
            ("бла́нк", "格式纸，表格，单", "сущ.", "通用", "бланка, бланку, бланк", "бланк", "«Заполнить бланк заказа.»|填写订单表格。"),
            ("аккредита́ция", "认证，认可；鉴定", "сущ.", "教育", "аккредитации, аккредитацию", "аккредит", "«Пройти аккредитацию программы.»|课程通过认证。"),
            ("заявле́ние", "申请，申请书；声明，报表", "сущ.", "公文", "заявления, заявлению, заявление", "заявить", "«Подать заявление на визу.»|递交签证申请。"),
            ("эксплуата́ция", "使用，运行；维护；剥削", "сущ.", "工程技术", "эксплуатации, эксплуатацию", "эксплуат", "«Ввод в эксплуатацию.»|投入运行／竣工验收启用。"),
            ("оборудова́ние", "设备，装备，器材", "сущ.", "工程技术", "оборудования, оборудованию", "оборуд", "«Техническое оборудование цеха.»|车间技术设备。"),
            ("прое́кт", "设计，方案；工程，规划；草案", "сущ.", "工程技术", "проекта, проекту, проект", "проект", "«Согласовать проект документа.»|会签文件草案。"),
            ("сертифика́т", "证书，证明书", "сущ.", "经贸", "сертификата, сертификату", "сертифик", "«Получить сертификат соответствия.»|取得合格证书。"),
            ("налог", "税，税金", "сущ.", "经贸", "налога, налогу, налог", "налог", "«Уплатить налог на прибыль.»|缴纳所得税。"),
            ("отчёт", "报告，汇报；决算", "сущ.", "公文", "отчёта, отчёту, отчёт", "отчитаться", "«Представить годовой отчёт.»|提交年度报告。"),
            ("реше́ние", "决定，决议；解答；解决方案", "сущ.", "公文", "решения, решению, решение", "решить", "«Принять решение по вопросу.»|就问题作出决定。"),
            ("согласо́вание", "协调，商定；会签", "сущ.", "公文", "согласования, согласованию", "соглас", "«Согласование с юристами.»|与法务部门会签。"),
            ("приложе́ние", "附件，附录；应用；申请书", "сущ.", "公文", "приложения, приложению", "прилож", "«Смотреть приложение № 1.»|见附件一。"),
            ("сообще́ние", "消息，报道；通知；报告", "сущ.", "新闻传媒", "сообщения, сообщению", "сообщ", "«Официальное сообщение агентства.»|通讯社正式消息。"),
            ("интервью́", "采访，访谈", "сущ.", "新闻传媒", "интервью (нескл.)", "интервью", "«Дать интервью корреспонденту.»|接受记者采访。"),
            ("диа́гноз", "诊断，诊断书", "сущ.", "医学", "диагноза, диагнозу", "диагноз", "«Поставить точный диагноз.»|作出准确诊断。"),
            ("лече́ние", "治疗，医疗", "сущ.", "医学", "лечения, лечению", "лечить", "«Назначить курс лечения.»|指定疗程。"),
            ("программи́рование", "程序设计，编程", "сущ.", "信息技术", "программирования, программированию", "программ", "«Язык программирования.»|编程语言。"),
            ("ба́за да́нных", "数据库", "сущ.", "信息技术", "базы данных, базе данных", "данн", "«Обновить базу данных.»|更新数据库。"),
            ("перегово́ры", "谈判，会谈", "сущ.", "外交", "переговоров, переговорам", "говор", "«Вести переговоры на высоком уровне.»|进行高层会谈。"),
            ("посо́льство", "大使馆", "сущ.", "外交", "посольства, посольству", "посол", "«Обратиться в посольство.»|向大使馆咨询。"),
            ("преподава́ние", "教学，授课", "сущ.", "教育", "преподавания, преподаванию", "преподать", "«Методика преподавания РКИ.»|对外俄语教学法。"),
            ("значе́ние", "意义，含义；价值；重要性", "сущ.", "通用", "значения, значению, значение", "значить", "«У этого слова несколько значений.»|这个词有几个义项。")
        ]
        return rows.map { r in
            let ex = r.6.split(separator: "|").compactMap { LexiconText.splitBilingual(String($0)) }
                .map { BilingualExample(ru: $0.ru, zh: $0.zh, from: "seed") }
            return Entry(word: r.0, meaning: r.1, pos: r.2, domain: r.3, forms: r.4, root: r.5,
                         tags: ["高频"], examples: ex, notes: "", source: "示例词库")
        }
    }
}

enum FamilyInference {
    /// 按词根聚类（≥2 词）
    static func groups(_ entries: [Entry]) -> [(root: String, items: [Entry])] {
        var map: [String: [Entry]] = [:]
        for e in entries {
            let r = e.root.trimmingCharacters(in: .whitespacesAndNewlines)
            guard r.count >= 3 else { continue }
            map[r, default: []].append(e)
        }
        return map.filter { $0.value.count >= 2 }.map { ($0.key, $0.value) }.sorted { $0.items.count > $1.items.count }
    }
}
