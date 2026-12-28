import SwiftUI

/// The AI summary of the period on screen (AiSummary.tsx), in a sidebar on the right of Analytics on iPad and in a sheet on
/// iPhone. Once written, it is a few plain lines on how the period went, by Claude from the page's own numbers and task
/// titles, kept on the server so that it reads the same anywhere.
///
/// It waits for the period to have something in it: 8 tasks done in a week, 32 in a month, 128 in a year, and as many more
/// after each summary before the next. Until then a line fills towards it; the button is there only when it can be pressed.
/// Its press sends a ring of liquid glass over the page, and behind the ring Claude is already reading. Every summary
/// written can be read again, or deleted, in the history.
struct SummaryPanel: View {
    var sheet = false
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var history = false
    /// Its button was pressed before the person allowed the AI: the question comes first.
    @State private var asking = false
    private let book = SummaryBook.shared
    private let offer = AIOffer.shared
    private let lens = SummaryDock.shared.lens

    private enum Phase: Hashable {
        case unknown, waiting, reading, written(SavedSummary)

        init(_ known: SummaryBook.Known) {
            self = known.writing ? .reading : known.state.map { $0.current.map(Phase.written) ?? .waiting } ?? .unknown
        }
    }

    var body: some View {
        let of = model.analytics
        let known = book[of.summary]
        let standing = SummaryStanding(known, of.period, done: of.done(store), left: offer.left)
        let phase = Phase(known)
        VStack(spacing: 0) {
            head(of, known)
            ScrollView {
                // (Each state comes in softly in the place of the last one; another period starts at the top.)
                ZStack(alignment: .topLeading) {
                    Group {
                        switch phase {
                        case .unknown: trouble(standing)
                        case .waiting: waiting(of, known, standing)
                        case .reading: reading
                        case .written(let saved): written(saved, of, known, standing)
                        }
                    }
                    .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 6)))
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(EdgeInsets(top: 24, leading: 20, bottom: 28, trailing: 20))
                .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: phase)
                .lensContent(lens)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(of.summary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("summary.panel")
        .sheet(isPresented: $history) { SummaryHistory() }
        .aiQuestion(isPresented: $asking, feature: "AI summary") { write(of) }
        .onChange(of: known.writing) { _, writing in
            guard let words = writing ? AnalyticsWords.reading : known.fresh != nil ? AnalyticsWords.ready : standing.trouble else { return }
            AccessibilityNotification.Announcement(words).post()
        }
        // Put away, another period on screen, or a new day: what was seen here is not news any more, and the ring ends.
        .onChange(of: of.summary) { before, _ in leave(before) }
        .onChange(of: of.today) { leave(of.summary) }
        .onDisappear { leave(of.summary) }
    }

    private func leave(_ summary: String) {
        book.leave(summary)
        lens.stop(fade: false)
    }

    // MARK: The head

    /// In line with the bar: the same height, the same words, the same line under them. (On a sheet, as every sheet's.)
    private func head(_ of: AnalyticsPeriod, _ known: SummaryBook.Known) -> some View {
        HStack(spacing: 8) {
            SparkMark(filled: known.state?.current != nil, breathing: known.writing)
                .frame(width: 16, height: 16)
                .foregroundStyle(.ink)
            Text(tr("AI summary"))
                .type(sheet ? Tokens.Typography.headline : Tokens.Typography.callout, weight: .semibold)
                .foregroundStyle(.ink)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
                .goesAlong()
            Text(of.name)
                .type(sheet ? Tokens.Typography.footnote : Tokens.Typography.body)
                .foregroundStyle(.ink3)
                // (Beside a longer title there is little room for it.)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            let read = { history = true }
            let any = known.state.map { $0.total > 0 } ?? false
            if sheet {
                if any { GlassIconButton(symbol: Icon.history, label: tr("Summary history"), size: 44, action: read) }
                SheetCloseButton(action: onClose)
            } else {
                if any {
                    PlainIconButton(label: tr("Summary history"), action: read) {
                        Image(systemName: Icon.history).font(.icon(15))
                    }
                }
                PlainIconButton(label: tr("Hide AI summary"), action: onClose) { LineGlyph(.sidebarTrailing) }
                    .keyboardShortcut("]", modifiers: [])
                    .help(tr("Hide AI summary (])"))
            }
        }
        .lineLimit(1)
        .padding(.leading, 20)
        .padding(.trailing, sheet ? 20 : 12)
        .padding(.top, sheet ? 10 : 0)
        .frame(height: sheet ? 66 : 56)
        .hairline(.bottom, color: sheet ? .clear : .line)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: Before it is written

    /// What it will be, and the button; or how far the period has come towards one.
    private func waiting(_ of: AnalyticsPeriod, _ known: SummaryBook.Known, _ standing: SummaryStanding) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // (Nothing is offered, nor said to be missing, until the period's tasks have come.)
            if let toGo = standing.toGo {
                Text(AnalyticsWords.lead(current: of.offset == 0))
                    .type(Tokens.Typography.callout)
                    .foregroundStyle(.ink2)
                trouble(standing)
                if standing.can {
                    button(tr("Summarize"), of)
                        .buttonStyle(PrimaryButtonStyle(fill: sheet))
                        .padding(.top, 4)
                } else if toGo == 0 {
                    fine(AnalyticsWords.spent)
                } else if of.offset == 0 {
                    VStack(alignment: .leading, spacing: 8) {
                        Meter(need: of.period.unlock, toGo: toGo)
                        fine(AnalyticsWords.unlocks(after: toGo))
                    }
                } else {
                    fine(AnalyticsWords.none(deleted: known.state?.since != nil))
                }
            }
        }
    }

    /// While Claude reads: the shape of what it will write, with a light passing over it. (In a sheet, as much of it as had
    /// the button's place.)
    private var reading: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AnalyticsWords.reading)
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink2)
                .padding(.bottom, 4)
            ForEach(Array([0.94, 0.58, 0.9, 0.66, 0.92, 0.48].prefix(sheet ? 2 : 6).enumerated()), id: \.offset) { i, share in
                GeometryReader { geo in
                    Skeleton(radius: 6, delay: Double(i) * 0.08, fill: .line2, light: .line)
                        .frame(width: geo.size.width * share)
                }
                // (The gist's two lines are the tall ones; every point's two stand together.)
                .frame(height: i < 2 ? 18 : 12)
                .padding(.top, i > 0 && i % 2 == 0 ? 8 : 0)
            }
        }
    }

    // MARK: Written

    /// The words; and under a line, when they were written, and the way to have them written again.
    private func written(_ saved: SavedSummary, _ of: AnalyticsPeriod, _ known: SummaryBook.Known, _ standing: SummaryStanding) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            SummaryBody(of: saved, fresh: known.fresh == saved.id)
            VStack(alignment: .leading, spacing: 12) {
                trouble(standing)
                VStack(alignment: .leading, spacing: 0) {
                    fine(AnalyticsWords.written(saved, today: of.today))
                    if of.offset == 0, let toGo = standing.toGo, toGo > 0 { fine(AnalyticsWords.another(after: toGo)) }
                }
                if standing.can {
                    button(tr("Write again"), of).buttonStyle(SecondaryButtonStyle(compact: true))
                } else if standing.toGo == 0 {
                    fine(AnalyticsWords.spent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            .hairline(.top, color: .line2)
        }
        .id(saved.id)
    }

    private func fine(_ words: String) -> some View {
        Text(words)
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
    }

    @ViewBuilder
    private func trouble(_ standing: SummaryStanding) -> some View {
        if let words = standing.trouble {
            Text(words)
                .type(Tokens.Typography.footnote, weight: .medium)
                .foregroundStyle(.ink)
        }
    }

    // MARK: Writing

    private func button(_ words: String, _ of: AnalyticsPeriod) -> some View {
        Button {
            guard AIConsent.shared.granted else { return asking = true }
            // The ring goes out from where the button was pressed; from its middle, if that wasn't a finger.
            if lens.holding { lens.release() } else if !reduceMotion { lens.tap() }
            write(of)
        } label: {
            HStack(spacing: 7) {
                SparkMark().frame(width: 14, height: 14)
                Text(words)
            }
        }
        .pressesLens(lens, enabled: AIConsent.shared.granted)
        .accessibilityIdentifier("summary.write")
    }

    private func write(_ of: AnalyticsPeriod) {
        let input = of.summaryInput(store)
        Task {
            do {
                try await book.write(model.session.backend, account: of.account, input, offer: offer)
            } catch {
                store.onUnauthorized?()
            }
        }
    }
}

/// A line that fills towards the summary, and "5/8" beside it.
private struct Meter: View {
    let need: Int
    let toGo: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let have = max(0, need - toGo)
        HStack(spacing: 12) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.line2)
                    Capsule().fill(.ink).frame(width: geo.size.width * CGFloat(have) / CGFloat(need))
                }
            }
            .frame(height: 6)
            .clipShape(Capsule())
            .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.data), value: have)
            Text(verbatim: "\(num(have))/\(num(need))")
                .type(Tokens.Typography.footnote, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(.ink)
        }
        .accessibilityHidden(true)
    }
}

/// A quiet icon in the sidebar's head, as the other sidebar has.
private struct PlainIconButton<Glyph: View>: View {
    let label: String
    let action: () -> Void
    @ViewBuilder let glyph: Glyph

    var body: some View {
        Button(action: action) {
            glyph
                .foregroundStyle(.ink3)
                .frame(width: 28, height: 28)
                .tapArea(8)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Text(label) }
    }
}
