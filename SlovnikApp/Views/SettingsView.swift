import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var app: AppState
    @Query private var entries: [Entry]

    @State private var cfg = DefaultSources.load()
    @State private var editingRule: SourceRule?
    @State private var showNewRule = false
    @State private var importingFile = false
    @State private var importPayload = ""
    @State private var importIsJSON = true
    @State private var autoLookup = StoreSettings.autoLookup
    @State private var autoFill = StoreSettings.autoFill
    @State private var allowOverwrite = StoreSettings.allowOverwrite

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionCard(title: "自动补全") {
                        Toggle("录入输入后自动联网查词", isOn: $autoLookup)
                            .onChange(of: autoLookup) { _, v in StoreSettings.autoLookup = v }
                        Toggle("自动填入空字段（不覆盖手工内容）", isOn: $autoFill)
                            .onChange(of: autoFill) { _, v in StoreSettings.autoFill = v }
                        Toggle("联网补全时允许覆盖已有释义与语法", isOn: $allowOverwrite)
                            .onChange(of: allowOverwrite) { _, v in StoreSettings.allowOverwrite = v }
                        Text("所有联网查词均由 App 内置引擎直接访问数据源，无需额外启动服务。翻译笔记始终不会被覆盖。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }

                    SectionCard(title: "数据源管理（可配置网页抓取）") {
                        HStack {
                            Text("已启用 \(cfg.sources.filter(\.enabled).count) / \(cfg.sources.count) 个源")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("新增") { showNewRule = true }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                        ForEach(Array(cfg.sources.enumerated()), id: \.element.id) { idx, s in
                            HStack(alignment: .top, spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { cfg.sources[idx].enabled },
                                    set: { cfg.sources[idx].enabled = $0; persist() }
                                ))
                                .labelsHidden()
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(s.name).font(.subheadline.weight(.medium))
                                        Text(s.builtin ? "内建" : "自定义").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Text("\(s.role == "zh" ? "中文释义/例句" : "语法/重音") · \(s.adapter) · 优先级 \(s.priority)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                    Text(s.url).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                                }
                                Spacer()
                                Button("编辑") { editingRule = s }.font(.caption)
                            }
                            .padding(.vertical, 6)
                            if idx < cfg.sources.count - 1 { Divider() }
                        }
                        HStack(spacing: 8) {
                            Button("恢复默认") {
                                cfg = DefaultSources.reset()
                                Task { await DictionaryEngine.shared.clearCache() }
                                app.notify("已恢复默认数据源")
                            }
                            .buttonStyle(.bordered).controlSize(.small)
                            Button("导出规则 JSON") { exportRules() }
                                .buttonStyle(.bordered).controlSize(.small)
                            Button("导入规则 JSON") { importIsJSON = true; importingFile = true }
                                .buttonStyle(.bordered).controlSize(.small)
                        }
                        Text("自定义网页：适配器选 generic，网址中用 {word} 占位，并填写页面选择器（如 div.zh、div.ex、#content）。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }

                    SectionCard(title: "词库备份与迁移") {
                        Text("本地词库共 \(entries.count) 条，数据保存在本设备。")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Button("导出 JSON") { exportEntries(.json) }.buttonStyle(.bordered).controlSize(.small)
                            Button("导出 CSV") { exportEntries(.csv) }.buttonStyle(.bordered).controlSize(.small)
                            Button("导入 JSON") { importIsJSON = true; importingFile = true }.buttonStyle(.bordered).controlSize(.small)
                            Button("导入 CSV") { importIsJSON = false; importingFile = true }.buttonStyle(.bordered).controlSize(.small)
                        }
                        Button("清空词典查询缓存") {
                            Task { await DictionaryEngine.shared.clearCache() }
                            app.notify("缓存已清空")
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }

                    SectionCard(title: "数据源说明") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("• dabkrs.com / bkrs.info：中文释义、分义项、固定搭配、双语平行例句、俄语释义与带重音形态表。")
                            Text("• Викисловарь (ru.wiktionary.org)：带重音原形、词性、体貌、词根、变格 / 变位表（MediaWiki API）。")
                            Text("• gramota.ru：可加入原站核对链接；其站点 WAF 禁止自动抓取，仅作人工核对。")
                            Text("• 抓取内容仅限个人学习使用，请勿公开分发；批量补全内置 1.2 秒限速。")
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("设置")
            .background(Color(.systemGroupedBackground))
            .sheet(item: $editingRule) { rule in
                SourceEditorView(rule: rule, isNew: false) { updated in
                    if let i = cfg.sources.firstIndex(where: { $0.id == updated.id }) {
                        cfg.sources[i] = updated
                    }
                    persist()
                } onDelete: { id in
                    cfg.sources.removeAll { $0.id == id }
                    persist()
                }
            }
            .sheet(isPresented: $showNewRule) {
                SourceEditorView(rule: SourceRule(id: "custom_" + UUID().uuidString.prefix(6), name: "自定义数据源", role: "zh", adapter: "generic", url: "https://example.org/?q={word}", priority: 20, enabled: true, builtin: false), isNew: true) { rule in
                    cfg.sources.append(rule)
                    persist()
                } onDelete: { _ in }
            }
            .fileImporter(isPresented: $importingFile, allowedContentTypes: [.plainText, .json, .commaSeparatedText]) { res in
                switch res {
                case .success(let url):
                    guard url.startAccessingSecurityScopedResource() else { return }
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        handleImport(text)
                    }
                case .failure(let err): app.notify(err.localizedDescription)
                }
            }
        }
    }

    private func persist() {
        DefaultSources.save(cfg)
        Task { await DictionaryEngine.shared.clearCache() }
    }

    private func exportRules() {
        guard let data = try? JSONEncoder.pretty.encode(cfg),
              let s = String(data: data, encoding: .utf8) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("slovnik-sources.json")
        try? s.write(to: url, atomically: true, encoding: .utf8)
        share([url])
    }

    private enum ExportKind { case json, csv }
    private func exportEntries(_ kind: ExportKind) {
        let text = kind == .json ? ExportImport.exportJSON(entries) : ExportImport.exportCSV(entries)
        let ext = kind == .json ? "json" : "csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("slovnik-\(LexiconText.dayKey(Date())).\(ext)")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        share([url])
    }

    private func share(_ urls: [URL]) {
        let vc = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first?.rootViewController else { return }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = root.view
            pop.sourceRect = CGRect(x: root.view.bounds.midX, y: root.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        root.present(vc, animated: true)
    }

    private func handleImport(_ text: String) {
        if importIsJSON {
            if let file = try? JSONDecoder().decode(SourceConfigFile.self, from: Data(text.utf8)) {
                cfg = file
                persist()
                app.notify("已导入 \(file.sources.count) 条数据源规则")
                return
            }
            let n = ExportImport.importJSON(text, into: modelContext)
            app.notify("已导入 \(n) 条词条")
        } else {
            let n = ExportImport.importCSV(text, into: modelContext)
            app.notify("已导入 \(n) 条词条")
        }
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 数据源编辑器

struct SourceEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State var rule: SourceRule
    let isNew: Bool
    let onSave: (SourceRule) -> Void
    let onDelete: (String) -> Void

    @State private var useJSON = false
    @State private var jsonText = "{}"
    @State private var meaningSel = ""
    @State private var bilingualSel = ""
    @State private var stressSel = ""
    @State private var scopeSel = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基本设置") {
                    TextField("名称", text: $rule.name)
                    Picker("用途", selection: $rule.role) {
                        Text("中文释义 / 例句").tag("zh")
                        Text("语法 / 重音").tag("grammar")
                    }
                    Picker("适配器", selection: $rule.adapter) {
                        Text("generic（通用网页）").tag("generic")
                        Text("dabkrs（大БКРС）").tag("dabkrs")
                        Text("bkrs（bkrs.info）").tag("bkrs")
                        Text("wiktionary（Викисловарь）").tag("wiktionary")
                    }
                    TextField("网址模板（用 {word} 占位）", text: $rule.url)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Stepper("优先级 \(rule.priority)", value: $rule.priority, in: 0...100)
                    Toggle("启用", isOn: $rule.enabled)
                }

                if rule.adapter == "generic" {
                    Section("字段提取规则") {
                        Toggle("高级 JSON 规则", isOn: $useJSON)
                        if useJSON {
                            TextEditor(text: $jsonText).frame(minHeight: 180)
                                .font(.caption.monospaced())
                        } else {
                            TextField("范围选择器（可选，如 div.entry）", text: $scopeSel)
                            TextField("主释义选择器（如 div.zh）", text: $meaningSel)
                            TextField("搭配 / 双语例句选择器（如 div.ex）", text: $bilingualSel)
                            TextField("带重音词选择器（如 div.stress）", text: $stressSel)
                            Text("支持 #id、.class、tag、tag.class、逗号分隔。")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }

                if !isNew && !rule.builtin {
                    Section {
                        Button("删除此数据源", role: .destructive) {
                            onDelete(rule.id)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "新增数据源" : "编辑数据源")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        rule.scope = scopeSel
                        if useJSON, let data = jsonText.data(using: .utf8),
                           let fields = try? JSONDecoder().decode([String: FieldRule].self, from: data) {
                            rule.fields = fields
                        } else {
                            var f: [String: FieldRule] = [:]
                            if !meaningSel.isEmpty { f["meaning"] = FieldRule(selector: meaningSel) }
                            if !bilingualSel.isEmpty { f["bilingual"] = FieldRule(selector: bilingualSel) }
                            if !stressSel.isEmpty { f["stressedWord"] = FieldRule(selector: stressSel) }
                            rule.fields = f
                        }
                        onSave(rule)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                scopeSel = rule.scope
                meaningSel = rule.fields["meaning"]?.selector ?? ""
                bilingualSel = rule.fields["bilingual"]?.selector ?? ""
                stressSel = rule.fields["stressedWord"]?.selector ?? ""
                if !rule.fields.isEmpty {
                    jsonText = (try? String(data: JSONEncoder.pretty.encode(rule.fields), encoding: .utf8)) ?? "{}"
                    useJSON = true
                }
            }
        }
    }
}
