import SwiftUI
import SwiftData

struct CaptureView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var app: AppState
    @Query private var entries: [Entry]

    @StateObject private var draft = CaptureDraft()
    @State private var mode: Int = 0 // 0 单条精录, 1 批量粘贴
    @State private var batchText = ""
    @State private var batchDrafts: [CaptureDraft] = []
    @State private var batchDomain = WordDomain.general.rawValue
    @State private var batchSource = ""
    @State private var result: LookupResult?
    @State private var loading = false
    @State private var autoLookup = StoreSettings.autoLookup
    @State private var autoFill = StoreSettings.autoFill
    @State private var queueDone = 0
    @State private var queueTotal = 0
    @State private var queueWord = ""
    @State private var queueRunning = false

    private var existingKeys: Set<String> {
        Set(entries.map { LexiconText.normalizeRu($0.word) })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("录入方式", selection: $mode) {
                        Text("单条精录").tag(0)
                        Text("批量粘贴").tag(1)
                    }
                    .pickerStyle(.segmented)

                    if mode == 0 {
                        singleForm
                    } else {
                        batchForm
                    }
                }
                .padding()
            }
            .navigationTitle("速记入库")
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
        }
    }

    // MARK: 单条精录

    private var singleForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("俄语词 / 短语").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("输入后自动查词", isOn: $autoLookup)
                        .font(.caption2)
                        .toggleStyle(.switch)
                        .onChange(of: autoLookup) { _, v in StoreSettings.autoLookup = v }
                }
                HStack(spacing: 8) {
                    TextField("перевод / бланк …", text: $draft.word)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: draft.word) { _, newVal in
                            scheduleAutoLookup(newVal)
                        }
                    Button {
                        SpeechService.shared.speak(draft.word)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                    }
                    .buttonStyle(.bordered)
                    .disabled(draft.word.isEmpty)
                }
                Toggle("自动填入空字段（不覆盖手工内容）", isOn: $autoFill)
                    .font(.caption2)
                    .onChange(of: autoFill) { _, v in StoreSettings.autoFill = v }

                HStack {
                    Button {
                        Task { await doLookup() }
                    } label: {
                        Label(loading ? "联网查询中…" : "联网查词 · 补全释义与语法", systemImage: "globe")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(loading || draft.word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if let r = result {
                LookupResultCard(
                    result: r,
                    onApplyMeaning: { AutoFill.apply(r, to: draft, options: FillOptions(meaning: true, examples: false, grammar: false)); app.notify("已填入释义") },
                    onApplyGrammar: { AutoFill.apply(r, to: draft, options: FillOptions(meaning: false, examples: false, grammar: true)); app.notify("已填入重音与语法") },
                    onApplyExamples: { AutoFill.apply(r, to: draft, options: FillOptions(meaning: false, examples: true, grammar: false)); app.notify("已填入搭配与例句") },
                    onApplyAll: { AutoFill.apply(r, to: draft); app.notify("已填入全部空字段") }
                )
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("词条字段").font(.headline)
                Field(label: "中文释义") {
                    TextEditor(text: $draft.meaning).frame(minHeight: 62)
                        .border(Color(.separator), width: 0.5)
                }
                HStack(spacing: 10) {
                    Field(label: "词性") {
                        Picker("", selection: $draft.pos) {
                            Text("未选").tag("")
                            ForEach(PartOfSpeech.allCases) { Text($0.rawValue).tag($0.rawValue) }
                        }
                        .pickerStyle(.menu)
                    }
                    Field(label: "行业") {
                        Picker("", selection: $draft.domain) {
                            ForEach(WordDomain.allCases) { Text($0.rawValue).tag($0.rawValue) }
                        }
                        .pickerStyle(.menu)
                    }
                }
                Field(label: "变格 / 变位 / 重音") {
                    TextField("带重音原形及主要格形式…", text: $draft.forms, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                }
                Field(label: "词根") {
                    TextField("перевод", text: $draft.root).textFieldStyle(.roundedBorder)
                }
                Field(label: "标签（逗号分隔）") {
                    TextField("高频, 公文", text: $draft.tags).textFieldStyle(.roundedBorder)
                }
                Field(label: "翻译笔记 / 固定译法") {
                    TextField("搭配、语体差异、易错点…", text: $draft.notes, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                }
                Field(label: "来源") {
                    TextField("文件 / 客户 / 网站", text: $draft.source).textFieldStyle(.roundedBorder)
                }

                if !draft.examples.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("例句（\(draft.examples.count)）").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(Array(draft.examples.enumerated()), id: \.element.id) { idx, ex in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading) {
                                    Text(ex.ru).font(.caption)
                                    Text(ex.zh).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button { draft.examples.remove(at: idx) } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                }
                            }
                            .padding(8)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }

                Button {
                    saveSingle()
                } label: {
                    Label("保存入库", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft.word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    // MARK: 批量粘贴

    private var batchForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("每行一词，支持「俄语 — 中文」「俄语 | 中文」「俄语 Tab 中文」，也可只贴俄语词由联网自动补释义。")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $batchText)
                .frame(minHeight: 150)
                .border(Color(.separator), width: 0.5)
                .autocorrectionDisabled()
            HStack {
                Field(label: "默认行业") {
                    Picker("", selection: $batchDomain) {
                        ForEach(WordDomain.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu)
                }
                Field(label: "来源") {
                    TextField("可选", text: $batchSource).textFieldStyle(.roundedBorder)
                }
            }
            HStack(spacing: 8) {
                Button("解析清单") { parseBatch() }
                    .buttonStyle(.bordered)
                Button("联网补全空释义") { Task { await fillBatchOnline() } }
                    .buttonStyle(.bordered)
                    .disabled(batchDrafts.isEmpty || queueRunning)
                Spacer()
                Button("全部入库（\(batchDrafts.count)）") { saveBatch() }
                    .buttonStyle(.borderedProminent)
                    .disabled(batchDrafts.isEmpty || queueRunning)
            }
            if queueRunning {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: queueTotal == 0 ? 0 : Double(queueDone) / Double(queueTotal))
                    Text("补全中 \(queueDone)/\(queueTotal)：\(queueWord)")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("中止") { Task { await AutoFillQueue.shared.cancel() } }
                        .font(.caption)
                }
            }
            if !batchDrafts.isEmpty {
                Text("预览（自动跳过重复词）").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(Array(batchDrafts.enumerated()), id: \.element.id) { idx, d in
                    HStack(alignment: .top) {
                        Text("\(idx + 1). \(d.word)").font(.caption.weight(.medium))
                        Spacer(minLength: 8)
                        Text(d.meaning.isEmpty ? "待补释义" : d.meaning)
                            .font(.caption).foregroundStyle(d.meaning.isEmpty ? .orange : .secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    // MARK: 逻辑

    private func scheduleAutoLookup(_ value: String) {
        result = nil
        guard autoLookup else { return }
        let word = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard word.count >= 2 else { return }
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard draft.word.trimmingCharacters(in: .whitespacesAndNewlines) == word else { return }
            await doLookup()
        }
    }

    private func doLookup() async {
        let word = draft.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        loading = true
        defer { loading = false }
        let r = await DictionaryEngine.shared.lookup(word)
        await MainActor.run {
            result = r
            if autoFill { AutoFill.apply(r, to: draft) }
        }
    }

    private func saveSingle() {
        let word = draft.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        if existingKeys.contains(LexiconText.normalizeRu(word)) {
            app.notify("词库中已存在「\(word)」"); return
        }
        modelContext.insert(draft.toEntry())
        try? modelContext.save()
        app.notify("已入库：\(word)")
        draft = CaptureDraft()
        result = nil
    }

    private func parseBatch() {
        batchDrafts = AutoFill.parseBatchLines(batchText, defaultDomain: batchDomain, defaultSource: batchSource)
            .filter { !existingKeys.contains(LexiconText.normalizeRu($0.word)) }
        app.notify("解析到 \(batchDrafts.count) 条新词")
    }

    private func fillBatchOnline() async {
        queueRunning = true
        let words = batchDrafts.filter { $0.meaning.isEmpty }.map { $0.word }
        await AutoFillQueue.shared.run(
            words: words,
            onProgress: { done, total, w in
                queueDone = done; queueTotal = total; queueWord = w
            },
            fill: { w, r in
                if let d = batchDrafts.first(where: { $0.word == w }) {
                    AutoFill.apply(r, to: d, options: FillOptions(meaning: true, examples: false, grammar: false))
                }
            }
        )
        queueRunning = false
        let filled = batchDrafts.filter { !$0.meaning.isEmpty }.count
        app.notify("联网补全完成，已有释义 \(filled)/\(batchDrafts.count)")
    }

    private func saveBatch() {
        var added = 0
        for d in batchDrafts {
            let key = LexiconText.normalizeRu(d.word)
            if existingKeys.contains(key) { continue }
            modelContext.insert(d.toEntry())
            added += 1
        }
        try? modelContext.save()
        batchDrafts = []
        batchText = ""
        app.notify("已入库 \(added) 条")
    }
}

struct Field<Content: View>: View {
    let label: String
    let content: Content
    init(label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content
        }
    }
}
