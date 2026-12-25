import SwiftUI
import SwiftData

struct LexiconView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var app: AppState
    @Query(sort: \Entry.updatedAt, order: .reverse) private var entries: [Entry]

    @State private var query = ""
    @State private var domain = ""
    @State private var pos = ""
    @State private var levelFilter = ""
    @State private var onlyStarred = false
    @State private var sortMode = 0 // 0 最近更新, 1 字母, 2 复习到期
    @State private var selected: Entry?
    @State private var fillKind = ""
    @State private var queueRunning = false
    @State private var queueDone = 0
    @State private var queueTotal = 0
    @State private var queueWord = ""

    private var filtered: [Entry] {
        let q = LexiconText.normalizeRu(query)
        var list = entries.filter { e in
            if onlyStarred && !e.starred { return false }
            if !domain.isEmpty && e.domain != domain { return false }
            if !pos.isEmpty && e.pos != pos { return false }
            if !levelFilter.isEmpty && String(e.level) != levelFilter { return false }
            if !q.isEmpty {
                let hay = LexiconText.normalizeRu(e.word + " " + e.meaning + " " + e.forms + " " + e.root + " " + e.notes + " " + e.tags.joined(separator: " "))
                if !hay.contains(q) { return false }
            }
            return true
        }
        switch sortMode {
        case 1: list.sort { LexiconText.normalizeRu($0.word) < LexiconText.normalizeRu($1.word) }
        case 2: list.sort { $0.srsDue < $1.srsDue }
        default: list.sort { $0.updatedAt > $1.updatedAt }
        }
        return list
    }

    private var missingCounts: (meaning: Int, examples: Int, grammar: Int) {
        (entries.filter(\.isMeaningMissing).count,
         entries.filter(\.isExamplesMissing).count,
         entries.filter(\.isGrammarMissing).count)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        FilterChip(title: "全部", active: domain.isEmpty) { domain = "" }
                        ForEach(WordDomain.allCases, id: \.rawValue) { d in
                            let count = entries.filter { $0.domain == d.rawValue }.count
                            if count > 0 {
                                FilterChip(title: "\(d.rawValue) \(count)", active: domain == d.rawValue) {
                                    domain = domain == d.rawValue ? "" : d.rawValue
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                HStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索俄语 / 中文 / 标签", text: $query)
                            .autocorrectionDisabled()
                    }
                    .padding(8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    Menu {
                        Picker("词性", selection: $pos) {
                            Text("全部词性").tag("")
                            ForEach(PartOfSpeech.allCases) { Text($0.rawValue).tag($0.rawValue) }
                        }
                        Picker("掌握度", selection: $levelFilter) {
                            Text("全部等级").tag("")
                            Text("0 新词").tag("0")
                            Text("1 学习中").tag("1")
                            Text("2 巩固中").tag("2")
                            Text("3 已掌握").tag("3")
                        }
                        Picker("排序", selection: $sortMode) {
                            Text("最近更新").tag(0)
                            Text("字母序").tag(1)
                            Text("复习到期").tag(2)
                        }
                        Toggle("仅看重点收藏", isOn: $onlyStarred)
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .imageScale(.large)
                    }
                }
                .padding(.horizontal)

                if queueRunning {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: queueTotal == 0 ? 0 : Double(queueDone) / Double(queueTotal))
                        HStack {
                            Text("自动补齐 \(queueDone)/\(queueTotal)：\(queueWord)")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("中止") { Task { await AutoFillQueue.shared.cancel() } }
                                .font(.caption)
                        }
                    }
                    .padding(.horizontal).padding(.top, 8)
                }

                if !queueRunning {
                    HStack(spacing: 6) {
                        Text("缺失：释义 \(missingCounts.meaning) · 例句 \(missingCounts.examples) · 语法 \(missingCounts.grammar)")
                            .font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Menu("自动补齐缺失") {
                            Button("补全部") { Task { await startFill("all") } }
                            Button("仅补释义") { Task { await startFill("meaning") } }
                            Button("仅补例句") { Task { await startFill("examples") } }
                            Button("仅补语法") { Task { await startFill("grammar") } }
                        }
                        .font(.caption)
                    }
                    .padding(.horizontal).padding(.vertical, 6)
                }

                List {
                    ForEach(filtered) { e in
                        EntryRow(entry: e)
                            .contentShape(Rectangle())
                            .onTapGesture { selected = e }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    modelContext.delete(e)
                                    try? modelContext.save()
                                } label: { Label("删除", systemImage: "trash") }
                                Button {
                                    e.starred.toggle()
                                    try? modelContext.save()
                                } label: { Label(e.starred ? "取消收藏" : "收藏", systemImage: "star") }
                                .tint(.yellow)
                            }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle("词库 \(entries.count)")
            .sheet(item: $selected) { e in
                EntryDetailView(entry: e)
                    .environmentObject(app)
            }
        }
    }

    private func startFill(_ kind: String) async {
        let targets: [Entry]
        switch kind {
        case "meaning": targets = entries.filter(\.isMeaningMissing)
        case "examples": targets = entries.filter(\.isExamplesMissing)
        case "grammar": targets = entries.filter(\.isGrammarMissing)
        default: targets = entries.filter { $0.isMeaningMissing || $0.isExamplesMissing || $0.isGrammarMissing }
        }
        let words = Array(targets.prefix(100).map { $0.word })
        guard !words.isEmpty else { app.notify("没有需要补齐的词条"); return }
        fillKind = kind
        queueRunning = true
        await AutoFillQueue.shared.run(
            words: words,
            onProgress: { done, total, w in queueDone = done; queueTotal = total; queueWord = w },
            fill: { w, r in
                guard let e = targets.first(where: { LexiconText.normalizeRu($0.word) == LexiconText.normalizeRu(w) }) else { return }
                var opts = FillOptions()
                switch kind {
                case "meaning": opts = FillOptions(meaning: true, examples: false, grammar: false)
                case "examples": opts = FillOptions(meaning: false, examples: true, grammar: false)
                case "grammar": opts = FillOptions(meaning: false, examples: false, grammar: true)
                default: opts = FillOptions()
                }
                if AutoFill.apply(r, to: e, options: opts) { try? modelContext.save() }
            }
        )
        queueRunning = false
        app.notify("已自动补齐 \(queueDone) 条")
    }
}

struct EntryRow: View {
    let entry: Entry
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.word).font(.headline)
                if entry.starred { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow) }
                Spacer()
                Text(entry.domain).font(.caption2).foregroundStyle(.secondary)
                Text(levelName(entry.level)).font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
            }
            Text(entry.meaning.isEmpty ? "⚠ 待补中文释义" : entry.meaning)
                .font(.subheadline).foregroundStyle(entry.meaning.isEmpty ? .orange : .primary)
                .lineLimit(2)
            HStack(spacing: 10) {
                if !entry.pos.isEmpty { Text(entry.pos).font(.caption2).foregroundStyle(.secondary) }
                if !entry.examples.isEmpty { Text("例句 \(entry.examples.count)").font(.caption2).foregroundStyle(.secondary) }
                if !entry.forms.isEmpty { Text("有变格/变位").font(.caption2).foregroundStyle(.secondary) }
                if entry.srsDue <= Date() && entry.srsReviews > 0 {
                    Text("待复习").font(.caption2).foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func levelName(_ l: Int) -> String {
        ["新词", "学习中", "巩固中", "已掌握"][min(max(l, 0), 3)]
    }
}

struct FilterChip: View {
    let title: String
    let active: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.caption.weight(.medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(active ? Color.accentColor : Color(.secondarySystemBackground),
                            in: Capsule())
                .foregroundStyle(active ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 词条详情

struct EntryDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppState
    @Bindable var entry: Entry

    @State private var editing = false
    @State private var result: LookupResult?
    @State private var loading = false
    @State private var editWord = ""
    @State private var editMeaning = ""
    @State private var editPos = ""
    @State private var editDomain = ""
    @State private var editForms = ""
    @State private var editRoot = ""
    @State private var editNotes = ""
    @State private var editTags = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if editing {
                        editForm
                    } else {
                        detailView
                    }
                    if let r = result {
                        LookupResultCard(
                            result: r,
                            onApplyMeaning: { AutoFill.apply(r, to: entry, options: FillOptions(meaning: true, examples: false, grammar: false)); app.notify("已补释义") },
                            onApplyGrammar: { AutoFill.apply(r, to: entry, options: FillOptions(meaning: false, examples: false, grammar: true)); app.notify("已补语法") },
                            onApplyExamples: { AutoFill.apply(r, to: entry, options: FillOptions(meaning: false, examples: true, grammar: false)); app.notify("已补例句") },
                            onApplyAll: { AutoFill.apply(r, to: entry); app.notify("已补全空字段") }
                        )
                    }
                }
                .padding()
            }
            .navigationTitle(entry.word)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editing ? "取消" : "关闭") {
                        if editing { editing = false } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button { SpeechService.shared.speak(entry.word) } label: {
                            Image(systemName: "speaker.wave.2")
                        }
                        Button { entry.starred.toggle(); try? modelContext.save() } label: {
                            Image(systemName: entry.starred ? "star.fill" : "star")
                                .foregroundStyle(entry.starred ? .yellow : .primary)
                        }
                        Button(editing ? "保存" : "编辑") {
                            if editing { saveEdit() } else { startEdit() }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private var detailView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.word).font(.largeTitle.bold())
                Text(entry.meaning.isEmpty ? "待补中文释义" : entry.meaning)
                    .font(.title3).foregroundStyle(entry.meaning.isEmpty ? .orange : .primary)
            }
            HStack(spacing: 8) {
                TagView(text: entry.domain)
                if !entry.pos.isEmpty { TagView(text: entry.pos) }
                ForEach(entry.tags, id: \.self) { TagView(text: $0) }
            }
            Button {
                Task { await lookup() }
            } label: {
                Label(loading ? "联网补全中…" : "联网补全（只填空，不覆盖手工内容）", systemImage: "globe")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(loading)

            if !entry.forms.isEmpty { DetailBlock(title: "变格 / 变位 / 重音", content: entry.forms, mono: true) }
            if !entry.root.isEmpty { DetailBlock(title: "词根", content: entry.root) }
            if !entry.notes.isEmpty { DetailBlock(title: "笔记", content: entry.notes) }
            if !entry.examples.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("例句（\(entry.examples.count)）").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(entry.examples) { ex in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ex.ru).font(.subheadline)
                            Text(ex.zh).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            HStack {
                Text("复习：\(entry.srsReviews) 次 · 间隔 \(entry.srsInterval) 天 · 遗忘 \(entry.srsLapses) 次")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button(role: .destructive) {
                    modelContext.delete(entry)
                    try? modelContext.save()
                    dismiss()
                } label: { Label("删除", systemImage: "trash").font(.caption) }
            }
        }
    }

    private var editForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Field(label: "俄语词") { TextField("", text: $editWord).textFieldStyle(.roundedBorder) }
            Field(label: "中文释义") { TextEditor(text: $editMeaning).frame(minHeight: 70).border(Color(.separator), width: 0.5) }
            HStack {
                Field(label: "词性") {
                    Picker("", selection: $editPos) {
                        Text("未选").tag("")
                        ForEach(PartOfSpeech.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }.pickerStyle(.menu)
                }
                Field(label: "行业") {
                    Picker("", selection: $editDomain) {
                        ForEach(WordDomain.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }.pickerStyle(.menu)
                }
            }
            Field(label: "变格 / 变位") { TextField("", text: $editForms, axis: .vertical).textFieldStyle(.roundedBorder) }
            Field(label: "词根") { TextField("", text: $editRoot).textFieldStyle(.roundedBorder) }
            Field(label: "标签") { TextField("逗号分隔", text: $editTags).textFieldStyle(.roundedBorder) }
            Field(label: "笔记") { TextField("", text: $editNotes, axis: .vertical).textFieldStyle(.roundedBorder) }
        }
    }

    private func startEdit() {
        editWord = entry.word; editMeaning = entry.meaning; editPos = entry.pos
        editDomain = entry.domain; editForms = entry.forms; editRoot = entry.root
        editNotes = entry.notes; editTags = entry.tags.joined(separator: ",")
        editing = true
    }

    private func saveEdit() {
        entry.word = editWord.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.meaning = editMeaning
        entry.pos = editPos
        entry.domain = editDomain
        entry.forms = editForms
        entry.root = editRoot
        entry.notes = editNotes
        entry.tags = editTags.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        entry.updatedAt = Date()
        try? modelContext.save()
        editing = false
        app.notify("已保存修改")
    }

    private func lookup() async {
        loading = true
        defer { loading = false }
        let r = await DictionaryEngine.shared.lookup(entry.word)
        result = r
    }
}

struct TagView: View {
    let text: String
    var body: some View {
        Text(text).font(.caption2).padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.accentColor.opacity(0.12), in: Capsule())
    }
}

struct DetailBlock: View {
    let title: String
    let content: String
    var mono: Bool = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(content).font(mono ? .caption.monospaced() : .subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }
}
