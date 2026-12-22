import SwiftUI

/// "Summary history" (SummaryHistory.tsx), in a sheet: every summary written, newest first, each as little as it takes
/// to find it again — the period it's about and its headline. A tap opens one to be read whole (`SummaryReading`), with
/// when it was written and the way to delete it. In the list, a swipe to the left offers Delete, and so does its menu
/// (touch and hold). Deleting erases its words; the count of tasks it was written at stays, so the period's next summary
/// still waits for its turn.
struct SummaryHistory: View {
    let today: DayKey
    /// A summary deleted on the server.
    let onDeleted: (String) -> Void

    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var items: [SavedSummary]?
    @State private var failed = false
    /// "all", or a period's name.
    @State private var filter = "all"
    /// The summary open to be read.
    @State private var path: [SavedSummary] = []

    private static let periods = ["day", "week", "month", "year"]

    var body: some View {
        NavigationStack(path: $path) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(.elevated)
                .navigationTitle("Summary history")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        CloseToolbarButton { dismiss() }
                            .keyboardShortcut(.cancelAction)
                    }
                }
                .navigationDestination(for: SavedSummary.self) { s in
                    SummaryReading(saved: s, today: today) {
                        dismiss()
                    } onDelete: {
                        // Back to the list first; the summary leaves it once it's in sight.
                        path.removeAll()
                        Task {
                            try? await Task.sleep(for: .milliseconds(420))
                            remove(s)
                        }
                    }
                }
        }
        .sheetSurface(.elevated)
        .tint(.ink)
        .task { await load() }
        // The period picked has no summaries left: back to all of them.
        .onChange(of: items) { _, list in
            if filter != "all", let list, !list.contains(where: { $0.period == filter }) { filter = "all" }
        }
    }

    // MARK: The list

    @ViewBuilder
    private var content: some View {
        if failed {
            message("The history didn’t load. Check your connection and try again.")
        } else if let items {
            let present = Set(items.map(\.period))
            let shown = items.filter { filter == "all" || $0.period == filter }
            VStack(spacing: 0) {
                if items.count > 1, present.count > 1 {
                    SegmentedSwitch(label: "Show", options: [("all", "All")] + Self.periods.filter(present.contains).map {
                        ($0, AnalyticsWords.periodName($0))
                    }, selection: $filter.animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)),
                                    compact: true)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                }
                if shown.isEmpty {
                    message("No summaries yet.")
                } else {
                    List {
                        ForEach(shown) { s in
                            row(s)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .environment(\.defaultMinListRowHeight, 0)
                }
            }
        } else {
            // While the list is on its way: the shape of three rows.
            VStack(alignment: .leading, spacing: 28) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 10) {
                        Skeleton(delay: Double(i) * 0.12).frame(width: 120, height: 12)
                        GeometryReader { geo in
                            Skeleton(delay: Double(i) * 0.12 + 0.06).frame(width: geo.size.width * 0.8, height: 16)
                        }
                        .frame(height: 16)
                    }
                }
            }
            .padding(20)
            .accessibilityHidden(true)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .type(Tokens.Typography.callout)
            .foregroundStyle(.ink2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 40)
    }

    /// A summary: its period over its headline (two lines at most). A tap opens it.
    private func row(_ s: SavedSummary) -> some View {
        Button {
            path.append(s)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "\(AnalyticsWords.periodName(s.period)) · \(s.label)")
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                Text(s.summary.headline)
                    .type(Tokens.Typography.headline)
                    .foregroundStyle(.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
        .listRowBackground(Color.elevated)
        .listRowSeparatorTint(.line)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Red, as deleting is (the sheet's ink tint would make it black).
            Button(role: .destructive) { remove(s) } label: { Label("Delete", systemImage: "trash") }
                .tint(.red)
        }
        .contextMenu {
            Button(role: .destructive) { remove(s) } label: { DestructiveMenuLabel("Delete", systemImage: "trash") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(AnalyticsWords.periodName(s.period)), \(s.label). \(s.summary.headline)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Delete") { remove(s) }
    }

    // MARK: Loading and deleting

    private func load() async {
        do {
            let list = try await model.session.backend.summaries()
            withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { items = list }
        } catch APIError.unauthorized {
            store.onUnauthorized?()
        } catch {
            failed = true
        }
    }

    /// It folds away from the list at once; should the server not take it, it comes back.
    private func remove(_ s: SavedSummary) {
        withAnimation(Motion.choose(Motion.in(Tokens.Motion.base), reduceMotion: reduceMotion)) {
            items?.removeAll { $0.id == s.id }
        }
        let backend = model.session.backend
        Task {
            do {
                try await backend.deleteSummary(id: s.id)
                onDeleted(s.id)
            } catch APIError.unauthorized {
                store.onUnauthorized?()
            } catch {
                withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) {
                    items = ((items ?? []) + [s]).sorted { $0.createdAt > $1.createdAt }
                }
            }
        }
    }
}

/// One summary from the history, read whole: which period it's about, the summary as the panel shows it, and when it
/// was written. Delete (asked first) is beside the sheet's close.
private struct SummaryReading: View {
    let saved: SavedSummary
    let today: DayKey
    let onClose: () -> Void
    let onDelete: () -> Void
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(AnalyticsWords.periodName(saved.period)) · \(saved.label)")
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                    .padding(.bottom, 8)
                SummaryBody(saved: saved)
                Text("Written \(AnalyticsWords.writtenAt(saved.createdAt, today: today))")
                    .type(Tokens.Typography.caption)
                    .foregroundStyle(.ink3)
                    .padding(.top, 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(.elevated)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    asking = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete the summary of \(saved.label)")
                .accessibilityIdentifier("summary.delete")
                .confirmationDialog("Delete this summary?", isPresented: $asking, titleVisibility: .visible) {
                    Button("Delete", role: .destructive, action: onDelete)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                CloseToolbarButton(action: onClose)
            }
        }
    }
}
