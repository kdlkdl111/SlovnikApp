import SwiftUI
import SwiftData

struct ReviewView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var app: AppState
    @Query private var allEntries: [Entry]

    @State private var mode = 0 // 0 俄→中, 1 中→俄, 2 例句填空, 3 拼写
    @State private var scope = 0 // 0 到期, 1 全部, 2 收藏, 3 缺释义
    @State private var queue: [Entry] = []
    @State private var idx = 0
    @State private var revealed = false
    @State private var picked: String?
    @State private var spellInput = ""
    @State private var spellChecked = false
    @State private var answered = 0
    @State private var correct = 0
    @State private var finished = false

    private var current: Entry? { idx < queue.count ? queue[idx] : nil }

    private var dueCount: Int {
        allEntries.filter { $0.srsReviews > 0 && $0.srsDue <= Date() }.count
    }

    private var options: [String] {
        guard let e = current else { return [] }
        let others = allEntries.filter { LexiconText.normalizeRu($0.word) != LexiconText.normalizeRu(e.word) }
        let correctValue = mode == 1 || mode == 2 ? e.word : (e.meaning.isEmpty ? "（无释义）" : e.meaning)
        var set = [correctValue]
        for o in others.shuffled() {
            let v = mode == 1 || mode == 2 ? o.word : (o.meaning.isEmpty ? "（无释义）" : o.meaning)
            if !v.isEmpty && !set.contains(v) { set.append(v) }
            if set.count >= 4 { break }
        }
        return set.shuffled()
    }

    var body: some View {
        NavigationStack {
            Group {
                if finished {
                    doneView
                } else if let e = current {
                    cardView(e)
                } else {
                    setupView
                }
            }
            .navigationTitle("间隔重复背诵")
            .padding()
            .background(Color(.systemGroupedBackground))
        }
    }

    private var setupView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("今日待复习 \(dueCount) 词 · 词库共 \(allEntries.count) 词")
                    .font(.subheadline).foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("题型").font(.headline)
                    ForEach(0..<4, id: \.self) { i in
                        let titles = ["俄 → 中选释义", "中 → 俄选词", "例句填空", "俄语拼写"]
                        let subs = ["看俄语词回忆中文", "看中文回忆俄语", "在例句中补全目标词", "看中文写出俄语拼写"]
                        Button {
                            mode = i
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(titles[i]).font(.subheadline.weight(.semibold))
                                    Text(subs[i]).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: mode == i ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(mode == i ? Color.accentColor : .secondary)
                            }
                            .padding(12)
                            .background(mode == i ? Color.accentColor.opacity(0.10) : Color(.secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("范围").font(.headline)
                    Picker("范围", selection: $scope) {
                        Text("到期复习").tag(0)
                        Text("全部词条").tag(1)
                        Text("重点收藏").tag(2)
                        Text("缺释义（需先补）").tag(3)
                    }
                    .pickerStyle(.segmented)
                }

                Button {
                    startReview()
                } label: {
                    Label("开始背诵", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    private func cardView(_ e: Entry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(idx + 1) / \(queue.count)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("答对 \(correct)").font(.caption).foregroundStyle(.green)
                Button("退出") { queue = [] }
                    .font(.caption)
            }

            VStack(alignment: .leading, spacing: 10) {
                if mode == 0 {
                    Text(e.word).font(.largeTitle.bold())
                    Button { SpeechService.shared.speak(e.word) } label: {
                        Label("朗读", systemImage: "speaker.wave.2").font(.caption)
                    }.buttonStyle(.bordered)
                } else if mode == 1 {
                    Text(e.meaning.isEmpty ? "（无释义）" : e.meaning)
                        .font(.title2.weight(.semibold))
                    Text("请选择对应的俄语词").font(.caption).foregroundStyle(.secondary)
                } else if mode == 2 {
                    Text(cloze(e)).font(.title3)
                    if let ex = e.examples.first, !ex.zh.isEmpty {
                        Text(ex.zh).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("补全例句中缺失的词").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text(e.meaning.isEmpty ? "（无释义）" : e.meaning)
                        .font(.title2.weight(.semibold))
                    if let first = e.word.first {
                        Text("提示：\(first)…（\(e.word.count) 字母）")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    TextField("输入俄语拼写…", text: $spellInput)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { checkSpell() }
                    if !spellChecked {
                        Button("检查拼写") { checkSpell() }.buttonStyle(.bordered)
                    } else {
                        Text(LexiconText.normalizeRu(spellInput) == LexiconText.normalizeRu(e.word)
                             ? "✓ 拼写正确" : "✗ 拼写有误，见下方正确答案")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(LexiconText.normalizeRu(spellInput) == LexiconText.normalizeRu(e.word) ? .green : .red)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

            if mode != 3 {
                let opts = options
                ForEach(opts, id: \.self) { opt in
                    Button {
                        if revealed { return }
                        picked = opt
                        revealed = true
                        let target = mode == 1 || mode == 2 ? e.word : (e.meaning.isEmpty ? "（无释义）" : e.meaning)
                        if opt == target { correct += 1 }
                    } label: {
                        HStack {
                            Text(opt).font(.subheadline).lineLimit(2)
                            Spacer()
                            if revealed {
                                let target = mode == 1 || mode == 2 ? e.word : (e.meaning.isEmpty ? "（无释义）" : e.meaning)
                                if opt == target {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                } else if opt == picked {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(optionBG(opt, e))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(revealed)
                }
            }

            if revealed || (mode == 3 && spellChecked) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("正确答案：\(e.word) — \(e.meaning.isEmpty ? "（待补释义）" : e.meaning)")
                        .font(.subheadline.weight(.medium))
                    if !e.forms.isEmpty { Text(e.forms).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
                    Text("记忆强度评分").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        gradeButton(1, "重来", .red)
                        gradeButton(2, "困难", .orange)
                        gradeButton(3, "良好", .blue)
                        gradeButton(4, "简单", .green)
                    }
                }
                .padding(12)
                .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func optionBG(_ opt: String, _ e: Entry) -> Color {
        if !revealed { return Color(.secondarySystemBackground) }
        let target = mode == 1 || mode == 2 ? e.word : (e.meaning.isEmpty ? "（无释义）" : e.meaning)
        if opt == target { return Color.green.opacity(0.16) }
        if opt == picked { return Color.red.opacity(0.16) }
        return Color(.secondarySystemBackground)
    }

    private func gradeButton(_ g: Int, _ title: String, _ color: Color) -> some View {
        Button {
            current?.applyGrade(g)
            try? modelContext.save()
            answered += 1
            idx += 1
            revealed = false
            picked = nil
            spellInput = ""
            spellChecked = false
            if idx >= queue.count { finished = true }
        } label: {
            Text(title).font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }

    private var doneView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(.green)
            Text("本轮完成").font(.title.bold())
            Text("共 \(answered) 词，选择/拼写正确 \(correct) 词（\(answered == 0 ? 0 : correct * 100 / answered)%）")
                .font(.subheadline).foregroundStyle(.secondary)
            Button("返回") { finished = false; queue = [] }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func startReview() {
        let candidates: [Entry]
        switch scope {
        case 1: candidates = allEntries
        case 2: candidates = allEntries.filter(\.starred)
        case 3: candidates = allEntries.filter(\.isMeaningMissing)
        default:
            let due = allEntries.filter { $0.srsDue <= Date() }
            candidates = due.isEmpty ? Array(allEntries.prefix(20)) : due
        }
        var list = candidates
        if mode == 2 { list = list.filter { !$0.examples.isEmpty } }
        if mode != 3 { list = list.filter { !$0.meaning.isEmpty } }
        queue = Array(list.shuffled().prefix(30))
        idx = 0; answered = 0; correct = 0; finished = false
        revealed = false; picked = nil; spellInput = ""; spellChecked = false
        if queue.isEmpty { app.notify("当前范围没有可复习的词条") }
    }

    private func checkSpell() {
        guard !spellChecked, !spellInput.isEmpty, let e = current else { return }
        spellChecked = true
        if LexiconText.normalizeRu(spellInput) == LexiconText.normalizeRu(e.word) { correct += 1 }
    }

    private func cloze(_ e: Entry) -> String {
        guard let ex = e.examples.first else { return e.meaning }
        let key = LexiconText.normalizeRu(e.word)
        let words = ex.ru.split(separator: " ")
        var out: [String] = []
        for w in words {
            let cleaned = String(w).trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            if !cleaned.isEmpty && LexiconText.normalizeRu(cleaned) == key {
                out.append("_____")
            } else {
                out.append(String(w))
            }
        }
        let text = out.joined(separator: " ")
        return text.contains("_____") ? text : ex.ru
    }
}
