import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case capture, lexicon, insights, review, settings
}

final class AppState: ObservableObject {
    @Published var tab: AppTab = .capture
    @Published var toast: String = ""
    @Published var editingEntry: Entry?
    @Published var showSettings = false

    func notify(_ msg: String) {
        toast = msg
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if toast == msg { toast = "" }
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var entries: [Entry]
    @StateObject private var app = AppState()

    var body: some View {
        TabView(selection: $app.tab) {
            CaptureView()
                .tabItem { Label("速记", systemImage: "square.and.pencil") }
                .tag(AppTab.capture)
            LexiconView()
                .tabItem { Label("词库", systemImage: "books.vertical") }
                .tag(AppTab.lexicon)
            InsightsView()
                .tabItem { Label("归纳", systemImage: "chart.bar") }
                .tag(AppTab.insights)
            ReviewView()
                .tabItem { Label("背诵", systemImage: "brain") }
                .tag(AppTab.review)
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .environmentObject(app)
        .overlay(alignment: .bottom) {
            if !app.toast.isEmpty {
                Text(app.toast)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.black.opacity(0.82), in: Capsule())
                    .padding(.bottom, 74)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.toast)
        .task {
            guard !StoreSettings.seeded, entries.isEmpty else { return }
            for e in SeedCorpus.entries() { modelContext.insert(e) }
            try? modelContext.save()
            StoreSettings.seeded = true
        }
    }
}

// MARK: - 联网查询结果卡片

struct LookupResultCard: View {
    let result: LookupResult
    var onApplyMeaning: (() -> Void)?
    var onApplyGrammar: (() -> Void)?
    var onApplyExamples: (() -> Void)?
    var onApplyAll: (() -> Void)?

    @State private var showAllExamples = false
    @State private var showTables = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("联网查询结果 · \(result.query)", systemImage: "globe")
                    .font(.headline)
                Spacer()
                if result.cached {
                    Text("缓存").font(.caption2).foregroundStyle(.secondary)
                }
            }

            // 数据源状态
            if !result.reports.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(result.reports) { r in
                            Label(r.ok ? r.name : "\(r.name) 失败",
                                  systemImage: r.ok ? "checkmark.circle.fill" : "exclamationmark.circle")
                                .font(.caption2)
                                .foregroundStyle(r.ok ? .green : .orange)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color(.secondarySystemBackground), in: Capsule())
                        }
                    }
                }
            }

            // 中文释义
            VStack(alignment: .leading, spacing: 6) {
                Text("中文释义").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if result.meaning.isEmpty {
                    Text("未获取到释义").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text(result.meaning).font(.subheadline.weight(.medium))
                }
                ForEach(result.senses.prefix(6), id: \.self) { s in
                    Text("· \(s)").font(.caption).foregroundStyle(.secondary)
                }
                if !result.ruDefinition.isEmpty {
                    Text("俄语释义：\(result.ruDefinition.prefix(220))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))

            // 语法与重音
            if result.hasGrammar {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Викисловарь · 语法").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        if !result.stressedWord.isEmpty {
                            VStack(alignment: .leading) {
                                Text("带重音").font(.caption2).foregroundStyle(.secondary)
                                Text(result.stressedWord).font(.title3.weight(.semibold))
                            }
                        }
                        if !result.pos.isEmpty { InfoChip(label: "词性", value: result.pos) }
                        if !result.aspect.isEmpty { InfoChip(label: "体貌", value: result.aspect) }
                        if !result.root.isEmpty { InfoChip(label: "词根", value: result.root) }
                    }
                    if !result.forms.isEmpty {
                        Text(result.forms.prefix(360))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(showTables ? nil : 3)
                    }
                    if !result.tables.isEmpty {
                        Button(showTables ? "收起变格 / 变位表" : "展开变格 / 变位表（\(result.tables.count)）") {
                            showTables.toggle()
                        }
                        .font(.caption)
                        if showTables {
                            ForEach(Array(result.tables.enumerated()), id: \.offset) { _, table in
                                ScrollView(.horizontal) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array(table.enumerated()), id: \.offset) { _, row in
                                            HStack(spacing: 8) {
                                                ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                                    Text(cell).font(.caption2).frame(minWidth: 56, alignment: .leading)
                                                }
                                            }
                                        }
                                    }
                                    .padding(8)
                                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            }

            // 固定搭配
            if !result.collocations.isEmpty {
                Text("固定搭配").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(result.collocations.prefix(showAllExamples ? 12 : 5)) { c in
                    HStack(alignment: .top) {
                        Text(c.ru).font(.subheadline)
                        Spacer(minLength: 8)
                        Text(c.zh).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }
                }
            }

            // 双语例句
            if !result.examples.isEmpty {
                Text("双语平行例句").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(result.examples.prefix(showAllExamples ? 16 : 4)) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.ru).font(.caption)
                        Text(e.zh).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                }
                if result.collocations.count > 5 || result.examples.count > 4 {
                    Button(showAllExamples ? "收起" : "显示全部例句") { showAllExamples.toggle() }
                        .font(.caption)
                }
            }

            // 操作按钮
            HStack(spacing: 8) {
                if let onApplyMeaning = onApplyMeaning, result.hasMeaning {
                    Button("仅填释义", action: onApplyMeaning).buttonStyle(.bordered).controlSize(.small)
                }
                if let onApplyGrammar = onApplyGrammar, result.hasGrammar {
                    Button("仅填语法", action: onApplyGrammar).buttonStyle(.bordered).controlSize(.small)
                }
                if let onApplyExamples = onApplyExamples, result.hasExamples {
                    Button("仅填例句", action: onApplyExamples).buttonStyle(.bordered).controlSize(.small)
                }
            }
            if let onApplyAll = onApplyAll, (result.hasMeaning || result.hasGrammar || result.hasExamples) {
                Button(action: onApplyAll) {
                    Label("一键填入全部（只填空，不覆盖）", systemImage: "arrow.down.to.line")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            // 原站核对链接
            if !result.links.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(result.links) { link in
                            if let u = URL(string: link.url) {
                                Link(link.title, destination: u).font(.caption2)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator), lineWidth: 0.6))
    }
}

struct InfoChip: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.weight(.medium))
        }
    }
}
