import SwiftUI
import UIKit

/*
 * A row of the Agent page (the web's AgentRow.tsx): the day's task as in Tasks (its box ticks it off everywhere), with what
 * the agent made of it at the end of the row and a line of it under the title. A tap opens it: the agent's question with a
 * field for the answer, the letter to edit and copy, the parts it suggests, the things to ask on a call, or what Claude
 * will be asked. What the agent made can be changed in a few words of the person's own (Change…), and taken back (Undo).
 */
struct AgentRow: View {
    let task: TaskItem
    let item: AgentItem?
    /// The agent is reading this one right now.
    let reading: Bool
    let running: Bool
    let busy: AgentModel.Busy?
    /// Today's tokens left: what the agent can still be asked about this task (each item says what it needs).
    let left: Int
    let open: Bool
    let toggle: () -> Void
    let tick: () -> Void
    /// Asks the AI question first where the AI isn't allowed yet.
    let withAI: (@escaping () -> Void) -> Void
    /// The person answered the agent's question.
    let onAnswer: (String) -> Void

    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let short = item.map { $0.need > left } ?? false
        let label = AgentWords.label(item, parts: task.parts, busy: busy, reading: reading, short: short)
        let made = item.map { $0.kind != .none } ?? false
        let can = made && !running && !reading
        let unfolded = can && open
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                AgentTick(task: task, tick: tick)
                if can {
                    Button(action: toggle) {
                        words(label, preview: !unfolded, chevron: true, unfolded: unfolded)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel([task.title, label?.text].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityValue(unfolded ? "Expanded" : "Collapsed")
                    .accessibilityHint(unfolded ? "" : "Shows what the agent made")
                    .accessibilityIdentifier("agent.row")
                } else {
                    words(label, preview: true, chevron: false, unfolded: false)
                        .accessibilityElement(children: .combine)
                }
            }
            if unfolded, let item {
                AgentMade(task: task, item: item, busy: busy, short: short, withAI: withAI, onAnswer: onAnswer)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func words(_ label: AgentWords.Label?, preview: Bool, chevron: Bool, unfolded: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    title
                    Spacer(minLength: 0)
                    if let label { AgentLabelView(label: label).fixedSize() }
                }
                // A long title: the word or two goes under it.
                VStack(alignment: .leading, spacing: 0) {
                    title
                    if let label { AgentLabelView(label: label) }
                }
            }
            if preview, let line = AgentWords.preview(item, parts: task.parts) {
                Text(line)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 13)
        .padding(.trailing, chevron ? 44 : 12)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if chevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.ink3)
                    .rotationEffect(.degrees(unfolded ? 180 : 0))
                    .frame(width: 28, height: 28)
                    .padding(.top, 10)
                    .padding(.trailing, 8)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    private var title: some View {
        Text(task.title)
            .font(.token(Tokens.Typography.callout))
            .foregroundStyle(task.done ? .ink3 : .ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What the agent has for a task, in a word or two: it settles in as it changes.
private struct AgentLabelView: View {
    let label: AgentWords.Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if label.working {
                text.modifier(Pulse())
            } else {
                text
            }
        }
        .id(label.text)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 3)))
        .animation(Motion.choose(Motion.out(0.5), reduceMotion: reduceMotion), value: label.text)
        .accessibilityIdentifier("agent.label")
    }

    private var text: some View {
        Text(label.text)
            .font(.token(Tokens.Typography.footnote, weight: label.tone == .you ? .medium : .regular))
            .foregroundStyle(label.tone == .you ? .ink : label.tone == .quiet ? .ink3 : .ink2)
            .lineLimit(1)
    }
}

/// The task's box (18 points, as on the web's Agent page), with a 44-point target.
private struct AgentTick: View {
    let task: TaskItem
    let tick: () -> Void

    var body: some View {
        TaskCheckbox(task: task, size: 18, toggle: tick)
            .frame(width: 44, height: 48)
            .padding(.leading, -2)
    }
}

/// A task the agent has nothing for here (left to the person, or done): its box and its words.
struct PlainAgentRow: View {
    let task: TaskItem
    let tick: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            AgentTick(task: task, tick: tick)
            Text(task.title)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(task.done ? .ink3 : .ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 13)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        .background(task.done ? Color.canvas : .surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(task.done ? .clear : .line, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

/// A task just given to the agent, while it reads it (it joins the day with what the agent made for it).
struct PendingAgentRow: View {
    let title: String

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(.checkRing, lineWidth: 1.5)
                .background(.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .frame(width: 18, height: 18)
                .frame(width: 44, height: 48)
                .padding(.leading, -2)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(title)
                    .font(.token(Tokens.Typography.callout))
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("Reading…")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
                    .modifier(Pulse())
            }
            .padding(.vertical, 13)
            .padding(.trailing, 44)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        }
        .background(.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// What the agent made for a task, inside its open row, and what to do with it: the question and the answer's field; the
/// letter (or what Claude will be asked), to edit; the parts it suggests; the things to ask, to tick off.
private struct AgentMade: View {
    let task: TaskItem
    let item: AgentItem
    let busy: AgentModel.Busy?
    /// Too few tokens left today for one more request about it: an answer is kept for later, and nothing can be changed.
    let short: Bool
    let withAI: (@escaping () -> Void) -> Void
    let onAnswer: (String) -> Void

    @Environment(AgentModel.self) private var agent
    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var text = ""
    /// What the result is, as the server last sent it: it changes when the agent writes it again, not when the person
    /// edits it.
    @State private var known = ""
    @State private var keepSoon: Task<Void, Never>?
    @State private var copied = false
    @State private var changing = false
    @State private var ask = ""
    @State private var answer = ""
    @State private var waiting: String?
    @FocusState private var focus: AgentFocus?

    private var stamp: String {
        let body = (try? JSONEncoder().encode(item.body)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return "\(item.kind.rawValue):\(item.undo):\(item.redo):\(split):\(body)"
    }

    /// Split: the suggested parts became the task's own.
    private var split: Bool { item.kind == .parts && task.parts?.isEmpty == false }

    /// Busy: the agent works on it, here or elsewhere.
    private var off: Bool { busy != nil || item.working }
    private var side: CGFloat { narrow ? 14 : 44 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .onAppear {
            known = stamp
            text = item.body.text ?? ""
            answer = item.answer ?? agent.drafts[item.taskId] ?? ""
            waiting = item.answer
        }
        // Written again by the agent (an answer, a change, Undo): the new words take the place of the old.
        .onChange(of: stamp) { _, now in
            guard now != known else { return }
            known = now
            text = item.body.text ?? ""
        }
        .onChange(of: item.answer) { _, now in
            if now != waiting, let now { answer = now }
            waiting = now
        }
        .onChange(of: focus) { was, _ in
            if was == .box { keep() }
        }
        .onDisappear { keep() }
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .ask: question
        case .letter, .web: written
        case .parts: if split { ownParts } else { parts }
        case .questions: questions
        case .none: EmptyView()
        }
    }

    // MARK: The question

    private var question: some View {
        let words = AgentRules.oneLine(answer).trimmingCharacters(in: .whitespaces)
        let send = {
            // The words as they are now (the last letter typed may not be drawn yet).
            let words = AgentRules.oneLine(answer).trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty, !off, !(short && words == item.answer) else { return }
            onAnswer(words)
        }
        return VStack(alignment: .leading, spacing: 0) {
            Text(item.question ?? "")
                .type(Tokens.Typography.body)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 42)
                .padding(.trailing, side)
            HStack(spacing: 8) {
                // While the agent works on the answer, the field and its button stay, only not to be used.
                AgentField(placeholder: "A few words", text: $answer, max: AgentRules.answerMax, off: off, focus: $focus, id: .answer) { send() }
                    .accessibilityLabel("Your answer")
                    .accessibilityHint(item.question ?? "")
                    .accessibilityIdentifier("agent.answer")
                // Out of tokens, the answer is kept: the agent picks it up once they start over.
                Button(short ? "Save" : "Answer") { send() }
                    .buttonStyle(AgentButtonStyle(kind: .primary))
                    .disabled(words.isEmpty || (short && words == item.answer))
                    .opacity(off ? 0.4 : 1)
                    .accessibilityIdentifier("agent.answer.send")
            }
            .padding(.leading, 42)
            .padding(.trailing, side)
            .padding(.top, 4)
            .padding(.bottom, 9)
        }
    }

    // MARK: A letter, or what Claude will be asked

    private var written: some View {
        let letter = item.kind == .letter
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (item.body.text ?? "") : text.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = letter ? nil : AgentRules.claudeLink(prompt)
        return VStack(alignment: .leading, spacing: 0) {
            if !letter {
                lead("The agent has no web access. Claude does, and with Hyperanchor connected it can tick this task off.")
                    .padding(.bottom, 9)
            }
            TextField("", text: $text, axis: .vertical)
                .font(.system(size: narrow ? 16 : 14))
                .lineSpacing(narrow ? 4 : 6)
                .foregroundStyle(.ink)
                .disabled(off)
                .focused($focus, equals: .box)
                .autocorrectionDisabled()
                .onChange(of: text) { _, now in
                    if now.count > AgentRules.textMax { text = String(now.prefix(AgentRules.textMax)) }
                    keepLater()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(focus == .box ? Color.surface : .surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(focus == .box ? Color.ink : .line, lineWidth: focus == .box ? 1.5 : 1))
                .opacity(off ? 0.4 : 1)
                .padding(.leading, 42)
                .padding(.trailing, side)
                .padding(.top, 3)
                .accessibilityLabel(letter ? "The draft, yours to edit" : "What Claude will be asked, yours to edit")
                .accessibilityIdentifier("agent.text")
            if changing {
                changeLine.padding(.top, 6)
            } else if letter {
                foot {
                    Button(copied ? "Copied" : "Copy") {
                        keep()
                        copy(text.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .buttonStyle(AgentButtonStyle(kind: .primary))
                    .frame(minWidth: 72)
                    .disabled(off)
                    .accessibilityIdentifier("agent.copy")
                    more
                }
                .padding(.top, 6)
            } else {
                // Too long for an address: Claude gets the start, and all of it is here to copy.
                if link?.cut == true {
                    lead("Too long for a link: Claude gets only the start. Copy all of it to paste there.")
                        .padding(.top, 10)
                }
                foot {
                    // Claude, asked this: it has the web, and with Hyperanchor connected it ticks the task off.
                    Button {
                        keep()
                        if item.openedAt == nil { Task { await agent.edit(item.taskId, AgentEdit(opened: true)) } }
                        if let url = link?.url { openURL(url) }
                    } label: {
                        Label("Open in Claude", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(AgentButtonStyle(kind: .primary))
                    .accessibilityHint("Opens Claude, which has the web")
                    .accessibilityIdentifier("agent.openClaude")
                    if link?.cut == true {
                        Button(copied ? "Copied" : "Copy") {
                            keep()
                            copy(prompt)
                        }
                        .buttonStyle(AgentButtonStyle(kind: .plain))
                    }
                }
                .padding(.top, link?.cut == true ? 0 : 6)
            }
        }
    }

    // MARK: Parts, suggested

    private var parts: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array((item.body.parts ?? []).enumerated()), id: \.offset) { _, p in
                    HStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(.checkRing, style: StrokeStyle(lineWidth: 1.25, dash: [2.5, 2]))
                            .frame(width: 16, height: 16)
                            .frame(width: 28, alignment: .leading)
                            .accessibilityHidden(true)
                        Text(p.title)
                            .type(Tokens.Typography.body)
                            .foregroundStyle(.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 8)
                            .padding(.trailing, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        SizeTag(size: p.taskSize)
                    }
                    .frame(minHeight: 36)
                    .padding(.leading, 38)
                    .padding(.trailing, narrow ? 10 : 40)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 4)
            .opacity(off ? 0.4 : 1)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Parts the agent suggests for “\(task.title)”")
            if changing {
                changeLine
            } else {
                foot {
                    Button("Split") { splitTask() }
                        .buttonStyle(AgentButtonStyle(kind: .primary))
                        .disabled(off)
                        .accessibilityIdentifier("agent.split")
                    more
                }
            }
        }
    }

    // MARK: Parts, the task's own

    /// Split: the task's own parts, to tick off as in Tasks (the last one ticks the task).
    private var ownParts: some View {
        VStack(spacing: 0) {
            ForEach(task.parts ?? []) { p in
                Button { flip(p) } label: {
                    HStack(spacing: 0) {
                        CheckCircle(checked: p.done, size: 16)
                            .frame(width: 28, alignment: .leading)
                        Text(p.title)
                            .type(Tokens.Typography.body)
                            .foregroundStyle(p.done ? .ink3 : .ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 8)
                            .padding(.trailing, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        SizeTag(size: p.size, done: p.done)
                    }
                    .frame(minHeight: 44)
                    .padding(.leading, 38)
                    .padding(.trailing, narrow ? 10 : 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle(radius: 7, pressed: .surface2))
                .sensoryFeedback(.selection, trigger: p.done)
                .accessibilityLabel(p.done ? "Mark “\(p.title)” as open" : "Mark “\(p.title)” as done")
                .accessibilityAddTraits(p.done ? .isSelected : [])
                .accessibilityIdentifier("agent.part")
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Parts of “\(task.title)”")
    }

    // MARK: Things to ask on a call

    private var questions: some View {
        let lines = item.body.items ?? []
        let ticked = Set(item.ticks)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    let done = ticked.contains(line)
                    Button { tickLine(line) } label: {
                        HStack(spacing: 0) {
                            CheckCircle(checked: done, size: 16)
                                .frame(width: 28, alignment: .leading)
                            Text(line)
                                .type(Tokens.Typography.body)
                                .foregroundStyle(done ? .ink3 : .ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 8)
                                .padding(.trailing, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(minHeight: 44)
                        .padding(.leading, 38)
                        .padding(.trailing, narrow ? 10 : 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressStyle(radius: 7, pressed: .surface2))
                    .sensoryFeedback(.selection, trigger: done)
                    .accessibilityLabel("Tick off: \(line)")
                    .accessibilityAddTraits(done ? .isSelected : [])
                    .accessibilityIdentifier("agent.line")
                }
            }
            .padding(.horizontal, 4)
            .opacity(off ? 0.4 : 1)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Things to ask for “\(task.title)”")
            if changing {
                changeLine
            } else {
                foot(flat: true) {
                    more
                    Button(copied ? "Copied" : "Copy") { copy(lines.map { "- \($0)" }.joined(separator: "\n")) }
                        .buttonStyle(AgentButtonStyle(kind: .plain))
                        .disabled(off)
                }
            }
        }
    }

    // MARK: What to do with it

    private func lead(_ words: String) -> some View {
        Text(words)
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 42)
            .padding(.trailing, side)
    }

    /// One black button, then the quiet ones (`flat`: quiet ones only, their words where the lines above start).
    private func foot<Content: View>(flat: Bool = false, @ViewBuilder _ buttons: () -> Content) -> some View {
        HStack(spacing: 4) {
            buttons()
        }
        .padding(.leading, flat ? 32 : 42)
        .padding(.trailing, side)
        .padding(.bottom, 4)
    }

    private var canChange: Bool { !short && !off && item.kind.changeable(inParts: split) }

    @ViewBuilder
    private var more: some View {
        if canChange {
            Button("Change…") {
                withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) { changing = true }
                focus = .change
            }
            .buttonStyle(AgentButtonStyle(kind: .plain))
            .accessibilityIdentifier("agent.change")
        }
        if item.undo > 0 && !split {
            Button("Undo") { step(.undo) }
                .buttonStyle(AgentButtonStyle(kind: .plain))
                .disabled(off)
                .accessibilityIdentifier("agent.undo")
        }
        if item.redo > 0 && !split {
            Button("Redo") { step(.redo) }
                .buttonStyle(AgentButtonStyle(kind: .plain))
                .disabled(off)
                .accessibilityIdentifier("agent.redo")
        }
    }

    /// A change asked for in a few words, in place of the actions (Return sends it).
    private var changeLine: some View {
        let words = AgentRules.oneLine(ask).trimmingCharacters(in: .whitespaces)
        let send = {
            let words = AgentRules.oneLine(ask).trimmingCharacters(in: .whitespaces)
            guard !words.isEmpty, !off else { return }
            sendChange(words)
        }
        return HStack(spacing: 4) {
            AgentField(placeholder: AgentWords.changePlaceholder(item.kind), text: $ask, max: AgentRules.wordsMax, off: off, focus: $focus, id: .change) { send() }
                .accessibilityLabel("What should the agent change?")
                .accessibilityIdentifier("agent.changeWords")
                .padding(.trailing, 4)
            Button("Change") { send() }
                .buttonStyle(AgentButtonStyle(kind: .primary))
                .disabled(words.isEmpty)
                .opacity(off ? 0.4 : 1)
                .accessibilityIdentifier("agent.change.send")
            Button("Cancel") { cancel() }
                .buttonStyle(AgentButtonStyle(kind: .plain))
        }
        .padding(.leading, 42)
        .padding(.trailing, side)
        .padding(.bottom, 4)
    }

    // MARK: Doing

    /// The person's edits are kept a moment after they stop typing, as they leave the field, and before anything else.
    private func keepLater() {
        keepSoon?.cancel()
        keepSoon = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { keep() }
        }
    }

    /// The words as edited, if they differ from what is kept.
    private var editedText: String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && t != (item.body.text ?? "") ? t : nil
    }

    private func keep() {
        keepSoon?.cancel()
        guard item.kind == .letter || item.kind == .web, let t = editedText else { return }
        var kept = item
        kept.body.text = t
        known = "\(kept.kind.rawValue):\(kept.undo):\(kept.redo):\(split):" + ((try? JSONEncoder().encode(kept.body)).map { String(decoding: $0, as: UTF8.self) } ?? "")
        Task { await agent.edit(item.taskId, AgentEdit(text: t)) }
    }

    private func copy(_ words: String) {
        UIPasteboard.general.string = words
        copied = true
        UIAccessibility.post(notification: .announcement, argument: "Copied")
        Task {
            try? await Task.sleep(for: .milliseconds(1800))
            copied = false
        }
    }

    private func cancel() {
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) {
            changing = false
            ask = ""
        }
        focus = nil
    }

    private func sendChange(_ words: String) {
        let edited = item.kind == .letter ? editedText : nil
        keepSoon?.cancel()
        withAI {
            Task {
                switch await agent.change(item.taskId, words: words, text: edited) {
                case .failed:
                    return
                case .item(let got):
                    cancel()
                    agent.tell(AgentWords.said(title: task.title, parts: task.parts, item: got, left: .max))
                case .same:
                    cancel()
                }
            }
        }
    }

    /// The suggestions become the task's own parts, each still to do: "Split into 4 parts", with Undo ("Split undone").
    private func splitTask() {
        let next = (item.body.parts ?? []).map { TaskPart(id: Parts.newID(), title: $0.title, size: $0.taskSize, done: false) }
        guard !next.isEmpty else { return }
        let outcome = withAnimation(TaskActions.motion(Motion.settle)) {
            store.changeParts(task.id, to: next, undone: "Split undone", toast: next.count == 1 ? "Split into 1 part" : "Split into \(next.count) parts")
        }
        guard let notice = outcome.notice else { return }
        if let step = notice.undo {
            toaster.show(notice.message, action: "Undo") { [store] in
                withAnimation(TaskActions.motion(Motion.settle)) { _ = store.undo(step) }
            }
        } else {
            toaster.show(notice.message)
        }
    }

    /// One of the task's own parts ticked, or opened again (⌘Z or a shake takes it back, as in Tasks).
    private func flip(_ part: TaskPart) {
        withAnimation(TaskActions.motion(Motion.settle)) { _ = store.togglePart(task.id, part: part.id) }
    }

    private func step(_ s: AgentEdit.Step) {
        keep()
        Task { await agent.edit(item.taskId, AgentEdit(step: s)) }
    }

    /// Ticked off by its words, so a line stays ticked through a change, Undo and Redo.
    private func tickLine(_ line: String) {
        let next = item.ticks.contains(line) ? item.ticks.filter { $0 != line } : item.ticks + [line]
        Task { await agent.edit(item.taskId, AgentEdit(ticks: Array(next.suffix(AgentRules.callMax * 5)))) }
    }
}

/// Where the keyboard is in an open result: the letter's box, the answer's field, the change's.
private enum AgentFocus: Hashable { case box, answer, change }

/// A field on the line, with its words (the web's `.ag-in`): Return sends.
private struct AgentField: View {
    let placeholder: String
    @Binding var text: String
    let max: Int
    let off: Bool
    var focus: FocusState<AgentFocus?>.Binding
    let id: AgentFocus
    let submit: () -> Void
    @Environment(\.narrowWindow) private var narrow

    private var focused: Bool { focus.wrappedValue == id }

    var body: some View {
        TextField(placeholder, text: $text)
            .font(.system(size: narrow ? 16 : 14))
            .foregroundStyle(.ink)
            .submitLabel(.send)
            .onSubmit(submit)
            .disabled(off)
            .focused(focus, equals: id)
            .onChange(of: text) { _, now in
                if now.count > max { text = String(now.prefix(max)) }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: narrow ? 36 : 30)
            .background(focused ? Color.surface : .surface2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(focused ? Color.ink : .line2, lineWidth: focused ? 1.5 : 1))
            .opacity(off ? 0.4 : 1)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture { focus.wrappedValue = id }
    }
}
