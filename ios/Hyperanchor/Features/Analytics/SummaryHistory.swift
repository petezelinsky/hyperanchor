import SwiftUI

/// "Summary history" (SummaryHistory.tsx), in a sheet: every summary written, newest first — which period it's about,
/// when it was written, its headline. Tapping one opens it in place, to be read whole. One can be deleted: the trash
/// button asks first (a second tap deletes; the question goes away by itself after a few seconds), or Delete from its
/// menu (touch and hold). Deleting erases its words; the count of tasks it was written at stays, so the period's next
/// summary still waits for its turn.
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
    @State private var open: String?
    /// The summary whose trash button was tapped once: its second tap deletes.
    @State private var asking: String?

    private static let periods = ["day", "week", "month", "year"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let items, items.count > 1, Set(items.map(\.period)).count > 1 {
                    filters(Set(items.map(\.period)))
                }
                ScrollView {
                    content
                }
            }
            .background(.elevated)
            .navigationTitle("Summary history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Summary history")
                            .type(Tokens.Typography.body, weight: .semibold)
                            .foregroundStyle(.ink)
                        Text(items.map { AnalyticsWords.historyCount($0.count) } ?? " ")
                            .type(Tokens.Typography.caption)
                            .foregroundStyle(.ink3)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: Icon.close)
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                }
            }
        }
        .presentationBackground(.elevated)
        .tint(.ink)
        .task { await load() }
        // The question goes away by itself after a few seconds.
        .task(id: asking) {
            guard asking != nil else { return }
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { asking = nil } }
        }
    }

    // MARK: The list

    @ViewBuilder
    private var content: some View {
        if failed {
            message("The history didn’t load. Check your connection and try again.")
        } else if let items {
            let shown = items.filter { filter == "all" || $0.period == filter }
            if shown.isEmpty {
                message("No summaries yet.")
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { s in
                        row(s)
                            .transition(.opacity)
                    }
                }
            }
        } else {
            // While the list is on its way: the shape of three rows.
            VStack(alignment: .leading, spacing: 20) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 8) {
                        Skeleton(delay: Double(i) * 0.12).frame(width: 160, height: 12)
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
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 40)
    }

    /// All, and each period there are summaries of.
    private func filters(_ present: Set<String>) -> some View {
        let options = ["all"] + Self.periods.filter(present.contains)
        return HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let on = filter == option
                Button {
                    withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { filter = option }
                } label: {
                    Text(option == "all" ? "All" : AnalyticsWords.periodName(option))
                        .type(Tokens.Typography.footnote)
                        .foregroundStyle(on ? Color.onPrimary : .ink2)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(on ? Color.primaryFill : .clear, in: Capsule())
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                        .padding(.vertical, -8)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .hairline()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Show")
        .sensoryFeedback(.selection, trigger: filter)
    }

    /// A summary: its period, its name and when it was written, its headline (two lines, all of it when open); open,
    /// the rest of it under them.
    private func row(_ s: SavedSummary) -> some View {
        let expanded = open == s.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Button {
                    withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { open = expanded ? nil : s.id }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(AnalyticsWords.periodName(s.period))
                                .fontWeight(.medium)
                                .foregroundStyle(.ink2)
                                .padding(.horizontal, 6)
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.line2, lineWidth: 1))
                            // "Written today at 9:05 PM" moves to the next line whole, as the web's piece does.
                            (Text(s.label).foregroundStyle(.ink2)
                                + Text("  ·  " + "Written \(AnalyticsWords.writtenAt(s.createdAt, today: today))".replacingOccurrences(of: " ", with: "\u{00A0}")))
                                .foregroundStyle(.ink3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .type(Tokens.Typography.caption)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(s.summary.headline)
                                .type(Tokens.Typography.callout, weight: .medium)
                                .foregroundStyle(.ink)
                                .lineLimit(expanded ? nil : 2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.ink3)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(AnalyticsWords.periodName(s.period)), \(s.label), Written \(AnalyticsWords.writtenAt(s.createdAt, today: today)). \(s.summary.headline)")
                .accessibilityAddTraits(expanded ? .isSelected : [])
                delete(s)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 14)
            if expanded {
                SummaryBody(saved: s)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                    .transition(.opacity)
            }
        }
        .hairline()
        .contextMenu {
            Button("Delete", systemImage: "trash", role: .destructive) { remove(s) }
        }
    }

    /// The trash button; tapped once, it asks ("Delete", in red), and a second tap deletes.
    @ViewBuilder
    private func delete(_ s: SavedSummary) -> some View {
        if asking == s.id {
            Button {
                remove(s)
            } label: {
                Text("Delete")
                    .type(Tokens.Typography.footnote, weight: .medium)
                    .foregroundStyle(.redInk)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(.redSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .padding(.vertical, -6)
            }
            .buttonStyle(.plain)
            .transition(.opacity)
        } else {
            Button {
                withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { asking = s.id }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(.ink3)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .help("Delete")
            .accessibilityLabel("Delete the summary of \(s.label)")
        }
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
        asking = nil
        withAnimation(Motion.choose(Motion.in(Tokens.Motion.base), reduceMotion: reduceMotion)) {
            items?.removeAll { $0.id == s.id }
            if open == s.id { open = nil }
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

/// A summary read whole in the history (SummaryBody.tsx, its headline already on show): what Claude saw, numbered, each
/// on a soft card; then the one thing to try, the only dark block of the sheet.
private struct SummaryBody: View {
    let saved: SavedSummary
    @ScaledMetric(relativeTo: .caption2) private var number: CGFloat = 20

    var body: some View {
        let s = saved.summary
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(s.points.enumerated()), id: \.offset) { i, point in
                HStack(alignment: .top, spacing: 12) {
                    Text(Stats.num(i + 1))
                        .type(Tokens.Typography.caption2, weight: .semibold)
                        .foregroundStyle(.ink2)
                        .monospacedDigit()
                        .frame(width: number, height: number)
                        .background(.surface, in: Circle())
                        .overlay(Circle().strokeBorder(.line, lineWidth: 1))
                        .accessibilityHidden(true)
                    Text(point)
                        .type(Tokens.Typography.body)
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .background(.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.line, lineWidth: 1))
            }
            if !s.next.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .medium))
                        .opacity(0.7)
                        .accessibilityHidden(true)
                    (Text(AnalyticsWords.next(saved.period)).fontWeight(.semibold) + Text(" ") + Text(s.next).foregroundStyle(Color.onPrimary.opacity(0.85)))
                        .type(Tokens.Typography.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(.onPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(.primaryFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .textSelection(.enabled)
    }
}
