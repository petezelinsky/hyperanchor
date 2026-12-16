import SwiftUI

/// Every summary written, newest first (`SummaryHistory`): which period it's about, when it was written, its headline.
/// A summary opens in place to be read whole, and can be deleted (a swipe, or a long press). Deleting erases its words;
/// the count of tasks it was written at stays, so the period's next summary still waits for its turn. A sheet on the
/// iPhone, a window on the iPad.
struct SummaryHistory: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var items: [SavedSummary]?
    @State private var failed = false
    @State private var filter: SummaryPeriod?
    @State private var open: String?

    private static let names: [SummaryPeriod: String] = [.day: "Day", .week: "Week", .month: "Month", .year: "Year"]

    var body: some View {
        let present = Set(items?.map(\.period) ?? [])
        let shown = (items ?? []).filter { filter == nil || $0.period == filter }
        NavigationStack {
            Group {
                if failed {
                    note("The history didn’t load. Check your connection and try again.")
                } else if items == nil {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if shown.isEmpty {
                    note("No summaries yet.")
                } else {
                    List {
                        if let items, items.count > 1, present.count > 1 {
                            filters(present)
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                        ForEach(shown) { s in
                            row(s)
                                .listRowBackground(Color.surface)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("Delete", role: .destructive) { remove(s) }
                                }
                                .contextMenu {
                                    Button("Delete", systemImage: "trash", role: .destructive) { remove(s) }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .accessibilityIdentifier("summary.history.list")
                }
            }
            .background(.surface)
            .navigationTitle("Summary history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Summary history").type(Tokens.Typography.body, weight: .semibold).foregroundStyle(.ink)
                        if let items {
                            Text(AnalyticsWords.plural(items.count, "{n} summary, newest first", "{n} summaries, newest first"))
                                .type(Tokens.Typography.caption)
                                .foregroundStyle(.ink3)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("summary.history.close")
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(.surface)
        .task { await load() }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// All, and each kind of period there is a summary of.
    private func filters(_ present: Set<SummaryPeriod>) -> some View {
        let kinds: [SummaryPeriod?] = [nil] + SummaryPeriod.allCases.filter { present.contains($0) }
        return HStack(spacing: 4) {
            ForEach(kinds, id: \.self) { kind in
                let on = filter == kind
                Button {
                    filter = kind
                } label: {
                    Text(kind.map { Self.names[$0] ?? "" } ?? "All")
                        .type(Tokens.Typography.footnote)
                        .foregroundStyle(on ? Color.onPrimary : .ink2)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 28)
                        .background(on ? Color.primaryFill : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Show")
    }

    private func row(_ s: SavedSummary) -> some View {
        let expanded = open == s.id
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { open = expanded ? nil : s.id }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(Self.names[s.period] ?? "")
                            .type(Tokens.Typography.caption, weight: .medium)
                            .foregroundStyle(.ink2)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 18)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.line2, lineWidth: 1))
                        Text(s.label).foregroundStyle(.ink2)
                        Text("·").foregroundStyle(.ink3).accessibilityHidden(true)
                        Text("Written \(SummaryWhen.written(s.createdAt))").foregroundStyle(.ink3)
                    }
                    .type(Tokens.Typography.caption)
                    .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(s.summary.headline)
                            .type(Tokens.Typography.callout, weight: .medium)
                            .foregroundStyle(.ink)
                            .lineLimit(expanded ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.ink3)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Folds it away" : "Shows it whole")
            .accessibilityAddTraits(expanded ? .isSelected : [])
            if expanded {
                SummaryBody(summary: s, noun: s.period.rawValue, headline: false)
                    .padding(.top, 14)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    private func load() async {
        do {
            let list = try await model.session.backend.savedSummaries()
            items = list
        } catch {
            failed = true
        }
    }

    /// It leaves the list at once; should the server not take it, it comes back.
    private func remove(_ s: SavedSummary) {
        withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) {
            items?.removeAll { $0.id == s.id }
        }
        Task {
            do {
                try await model.session.backend.deleteSummary(id: s.id)
                SummaryStore.shared.deleted(s.id)
            } catch APIError.server(let status, _) where status == 404 {
                SummaryStore.shared.deleted(s.id)
            } catch {
                withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) {
                    items = ((items ?? []) + [s]).sorted { $0.createdAt > $1.createdAt }
                }
            }
        }
    }
}
