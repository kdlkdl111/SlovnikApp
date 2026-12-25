import SwiftUI
import SwiftData

struct InsightsView: View {
    @Query private var entries: [Entry]

    private var domainCounts: [(String, Int)] {
        let grouped = Dictionary(grouping: entries, by: { $0.domain })
        return grouped.map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
    }

    private var levelCounts: [Int] {
        [0, 1, 2, 3].map { l in entries.filter { $0.level == l }.count }
    }

    private var families: [(String, [Entry])] {
        FamilyInference.groups(entries)
    }

    private var activityDates: Set<String> {
        var set: Set<String> = []
        for e in entries {
            set.insert(LexiconText.dayKey(e.createdAt))
            for h in e.history { set.insert(LexiconText.dayKey(h.t)) }
        }
        return set
    }

    private var dueCount: Int {
        entries.filter { $0.srsReviews > 0 && $0.srsDue <= Date() }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        StatCard(title: "总词条", value: "\(entries.count)", color: .indigo)
                        StatCard(title: "待复习", value: "\(dueCount)", color: .orange)
                        StatCard(title: "词族", value: "\(families.count)", color: .teal)
                    }

                    Card(title: "行业分布") {
                        let max = domainCounts.map(\.1).max() ?? 1
                        ForEach(Array(domainCounts.enumerated()), id: \.offset) { _, item in
                            let (name, count) = item
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(name).font(.caption)
                                    Spacer()
                                    Text("\(count)").font(.caption2).foregroundStyle(.secondary)
                                }
                                GeometryReader { g in
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.indigo.opacity(0.75))
                                        .frame(width: max(4, g.size.width * CGFloat(count) / CGFloat(max)), height: 8)
                                }
                                .frame(height: 8)
                            }
                        }
                    }

                    Card(title: "掌握度") {
                        let labels = ["新词", "学习中", "巩固中", "已掌握"]
                        let colors: [Color] = [.gray, .orange, .blue, .green]
                        HStack(spacing: 8) {
                            ForEach(0..<4, id: \.self) { i in
                                VStack {
                                    Text("\(levelCounts[i])")
                                        .font(.title3.bold())
                                        .foregroundStyle(colors[i])
                                    Text(labels[i]).font(.caption2).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(colors[i].opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }

                    Card(title: "词族归纳（同词根）") {
                        if families.isEmpty {
                            Text("为词条填写词根后，这里会自动聚类同根词。").font(.caption).foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(families.prefix(20).enumerated()), id: \.offset) { _, fam in
                                let (root, items) = fam
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(root).font(.caption.weight(.semibold)).foregroundStyle(.teal)
                                    Text(items.map(\.word).joined(separator: " · "))
                                        .font(.subheadline)
                                    Text(items.map(\.meaning).filter { !$0.isEmpty }.prefix(3).joined(separator: "；"))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    Card(title: "近 12 周学习活跃度") {
                        let dates = activityDates()
                        let end = Calendar.current.startOfDay(for: Date())
                        let cols = 12
                        let rows = 7
                        HStack(alignment: .top, spacing: 3) {
                            ForEach(0..<cols, id: \.self) { c in
                                VStack(spacing: 3) {
                                    ForEach(0..<rows, id: \.self) { r in
                                        let offset = (cols - 1 - c) * 7 + (rows - 1 - r)
                                        let d = Calendar.current.date(byAdding: .day, value: -offset, to: end)!
                                        let key = LexiconText.dayKey(d)
                                        Rectangle()
                                            .fill(dates.contains(key) ? Color.indigo.opacity(0.85) : Color(.tertiarySystemFill))
                                            .frame(width: 18, height: 18)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("归纳统计")
            .background(Color(.systemGroupedBackground))
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let color: Color
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title.bold()).foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct Card<Content: View>: View {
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
