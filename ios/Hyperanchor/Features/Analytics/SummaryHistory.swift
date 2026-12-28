import SwiftUI

/// Every summary written, newest first, in a sheet (SummaryHistory.tsx): the period each is about and its gist, as little
/// as it takes to find it again. One opens to be read whole, with when it was written and the way to delete it; in the
/// list a swipe to the left offers that too, and so does a row's menu. Deleting erases its words; the count of tasks it
/// was written at stays, so the period's next summary still waits for its turn.
struct SummaryHistory: View {
    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var items: [SavedSummary]?
    /// What went wrong, in English (`tr` where it is said).
    @State private var problem: String?
    /// "all", or a kind of period.
    @State private var filter = "all"
    /// The summary open to be read.
    @State private var path: [SavedSummary] = []

    var body: some View {
        NavigationStack(path: $path) {
            list
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(.surface)
                .navigationTitle(tr("Summary history"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        CloseToolbarButton { dismiss() }.keyboardShortcut(.cancelAction)
                    }
                }
                .navigationDestination(for: SavedSummary.self) { saved in
                    SummaryReading(saved: saved, today: model.clock.today, onClose: { dismiss() }) { remove(saved) }
                }
        }
        .sheetSurface(.surface)
        .tint(.ink)
        .task {
            do {
                items = try await model.session.backend.summaries()
            } catch APIError.unauthorized {
                store.onUnauthorized?()
            } catch {
                problem = mark("The history didn’t load. Check your connection and try again.")
            }
        }
    }

    // MARK: The list

    @ViewBuilder
    private var list: some View {
        if let items {
            let kinds = ["day", "week", "month", "year"].filter { kind in items.contains { $0.period == kind } }
            // (The kind picked has no summaries left: all of them again.)
            let active = kinds.contains(filter) ? filter : "all"
            let shown = items.filter { active == "all" || $0.period == active }
            VStack(spacing: 0) {
                if kinds.count > 1 {
                    let show = SegmentedSwitch(label: tr("Show"), options: (["all"] + kinds).map { ($0, AnalyticsWords.kind($0)) },
                                               selection: Binding(get: { active }, set: { filter = $0 }), compact: true)
                    // (In some languages all five are wider than a phone: there they slide.)
                    ViewThatFits(in: .horizontal) {
                        show
                        ScrollView(.horizontal, showsIndicators: false) { show.padding(.horizontal, 16) }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                }
                if let problem { said(tr(problem)) }
                if shown.isEmpty {
                    said(tr("No summaries yet."))
                } else {
                    List(shown) { row($0) }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                }
            }
        } else if let problem {
            said(tr(problem))
        } else {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        Skeleton().frame(width: 128, height: 12)
                        Skeleton().frame(height: 16).padding(.trailing, 72)
                    }
                }
            }
            .padding(20)
        }
    }

    private func said(_ words: String) -> some View {
        Text(words)
            .type(Tokens.Typography.callout)
            .foregroundStyle(.ink2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
    }

    private func row(_ saved: SavedSummary) -> some View {
        Button {
            problem = nil
            path = [saved]
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(AnalyticsWords.about(saved, today: model.clock.today))
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                Text(saved.summary.headline)
                    .type(Tokens.Typography.callout, weight: .medium)
                    .foregroundStyle(.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
            // (A card each, as everything in a list is.)
            .padding(.horizontal, Card.side)
            .background { TaskCardFace(done: false, picked: false) }
            .contentShape(Rectangle())
        }
        .cardShape()
        .cardRow(wide: false)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // (Red, as deleting is: the sheet's ink would make it black.)
            Button(role: .destructive) { remove(saved) } label: { Label(tr("Delete"), systemImage: "trash") }
                .tint(.red)
        }
        .contextMenu {
            Button(role: .destructive) { remove(saved) } label: { DestructiveMenuLabel(tr("Delete"), systemImage: "trash") }
        }
    }

    /// From the list, or from its own page: then back in the list first, where its row folds away.
    private func remove(_ saved: SavedSummary) {
        Haptics.remove()
        let reading = !path.isEmpty
        path = []
        Task {
            if reading { try? await Task.sleep(for: .milliseconds(420)) }
            await delete(saved)
        }
    }

    /// Its row leaves at once; should the server not take it, it comes back, and the list says so.
    private func delete(_ saved: SavedSummary) async {
        problem = nil
        withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { items?.removeAll { $0.id == saved.id } }
        let backend = model.session.backend
        do {
            try await backend.deleteSummary(id: saved.id)
            await SummaryBook.shared.forget(backend, account: model.analytics.account, saved)
        } catch APIError.unauthorized {
            store.onUnauthorized?()
        } catch {
            withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) {
                problem = mark("The summary wasn’t deleted. Check your connection and try again.")
                items = ((items ?? []) + [saved]).sorted { $0.createdAt > $1.createdAt }
            }
        }
    }
}

/// One summary from the history, read whole. Delete asks first.
private struct SummaryReading: View {
    let saved: SavedSummary
    let today: DayKey
    let onClose: () -> Void
    let onDelete: () -> Void
    @State private var asking = false

    var body: some View {
        let about = AnalyticsWords.about(saved, today: today)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(about)
                SummaryBody(of: saved)
                Text(AnalyticsWords.written(saved, today: today)).padding(.top, 16)
            }
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 12, leading: 20, bottom: 28, trailing: 20))
        }
        .background(.surface)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.warning()
                    asking = true
                } label: {
                    ToolbarSign(symbol: "trash")
                }
                .tint(.ink)
                .accessibilityLabel(tr("Delete the summary of {label}", ["label": about]))
                .accessibilityIdentifier("summary.delete")
                .confirmationDialog(tr("Delete this summary?"), isPresented: $asking, titleVisibility: .visible) {
                    Button(tr("Delete"), role: .destructive, action: onDelete)
                }
            }
            // (Each a button of its own: a finger that means to close never deletes.)
            if #available(iOS 26.0, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
            ToolbarItem(placement: .topBarTrailing) { CloseToolbarButton(action: onClose).keyboardShortcut(.cancelAction) }
        }
    }
}

