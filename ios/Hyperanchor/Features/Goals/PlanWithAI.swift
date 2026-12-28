import SwiftUI

/// "Plan with ✦ AI", its switch, and between them an "i": a tap on it says in two lines what that is, with a small picture of it.
struct PlanWithAI: View {
    @Binding var isOn: Bool
    /// iPad's foot has it smaller, beside Save.
    var small = false
    @State private var asks = false

    var body: some View {
        HStack(spacing: 0) {
            AISentence(text: tr("Plan with {ai}"), tone: small ? .ink2 : .ink, size: small ? 12 : 13)
                .type(small ? Tokens.Typography.footnote : Tokens.Typography.callout, weight: small ? .medium : .regular)
                .contentShape(Rectangle())
                .onTapGesture { isOn.toggle() }
                .accessibilityHidden(true)
            Button { asks = true } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: small ? 14 : 15.5))
                    .foregroundStyle(.ink3)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .popover(isPresented: $asks, attachmentAnchor: .rect(.rect(CGRect(x: 8, y: 11, width: 24, height: 22))), arrowEdge: .bottom) { PlanWithAIWords() }
            .accessibilityLabel(tr("What is it?"))
            .accessibilityIdentifier("goal.ai.info")
            Spacer(minLength: 12)
            Toggle(isOn: $isOn) { Text(tr("Plan with AI")) }
                .appSwitch(label: false)
                .padding(.trailing, 2)
                .accessibilityHint(tr("Each week, AI suggests small steps for this goal in Tasks."))
                .accessibilityIdentifier("goal.ai")
        }
        .frame(minHeight: 44)
    }
}

private struct PlanWithAIWords: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepsInWeek()
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Each week AI writes a few small steps towards this goal.")).foregroundStyle(.ink)
                Text(tr("They wait in Suggested. You add the ones you like.")).foregroundStyle(.ink3)
            }
            .type(Tokens.Typography.footnote)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 272, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .modifier(PopoverSurface())
        .presentationCompactAdaptation(.popover)
    }
}

/// The picture: a week, and steps that come to three of its days, dashed as everything is that is only suggested. One of them is taken,
/// and is a task.
private struct StepsInWeek: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var came = 0
    @State private var taken = false
    private static let on = [1, 3, 5], box: CGFloat = 20

    var body: some View {
        let letters = Dates.weekdayNames(.least)
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let step = Self.on.firstIndex(of: i), here = step.map { $0 < came } ?? false, mine = taken && step == 1
                VStack(spacing: 9) {
                    ZStack {
                        if step != nil {
                            DashedBox(size: Self.box).opacity(mine ? 0 : 1)
                            CheckCircle(checked: false, size: Self.box).opacity(mine ? 1 : 0).scaleEffect(mine ? 1 : 0.7)
                        }
                    }
                    .frame(width: Self.box, height: Self.box)
                    .offset(y: here ? 0 : -16)
                    .opacity(here ? 1 : 0)
                    Text(letters[i])
                        .font(.system(size: 12, weight: mine ? .semibold : .regular))
                        .foregroundStyle(mine ? .ink : .ink3)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 12)
        .background(.press, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return (came, taken) = (3, true) }
            try? await Task.sleep(for: .milliseconds(360))
            for n in 1...3 {
                withAnimation(.spring(duration: 0.42, bounce: 0.28)) { came = n }
                try? await Task.sleep(for: .milliseconds(170))
            }
            try? await Task.sleep(for: .milliseconds(620))
            withAnimation(.spring(duration: 0.34, bounce: 0.34)) { taken = true }
        }
    }
}
