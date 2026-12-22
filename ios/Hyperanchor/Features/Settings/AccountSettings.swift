import SwiftUI

/// Settings → Account, one level down (the web's `AccountPage`): the name, yours to change, and the email; your tasks as
/// a CSV file; Sign out; and, last, deleting the account, which takes a second, deliberate step. For Apple accounts the
/// deletion asks to confirm the sign-in first, so the server can revoke the app's access (App Store 5.1.1(v)).
struct AccountSettings: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsWide) private var wide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var asking = false
    @State private var deleting = false
    @State private var failed = false
    @AccessibilityFocusState private var questionFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SettingsBand(title: "Profile", first: true)
                NameRow(name: user.name)
                EmailRow(email: user.email)

                SettingsBand(title: "Your data")
                ExportRow()

                // Sign out, then deleting the account: a group with no name on screen, so half the room above it (its first
                // row brings air of its own).
                Button {
                    router.showSettings = false
                    model.signOut()
                } label: {
                    SettingsGoRow(title: "Sign out", chevron: false)
                }
                .buttonStyle(SettingsGoStyle())
                .accessibilityIdentifier("settings.signOut")
                .padding(.top, 14)
                if asking {
                    question
                } else {
                    Button { asking = true } label: {
                        SettingsGoRow(title: "Delete account…", tone: .redInk, chevron: false)
                    }
                    .buttonStyle(SettingsGoStyle(last: true))
                    .accessibilityIdentifier("settings.delete")
                    .transition(.opacity)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .settingsChrome("Account")
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: asking)
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Delete your account?")
                .font(.token(Tokens.Typography.body, weight: .semibold))
                .foregroundStyle(.redInk)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($questionFocused)
            Text("Every task is erased right away, here and on the website, and you’re signed out. This can’t be undone, so export your tasks first if you might want them.")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
            if failed {
                Text("Couldn’t delete your account. Check your connection and try again.")
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.redInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .accessibilityIdentifier("settings.delete.error")
            }
            // iPhone: half the line each; iPad: at its end; under each other where the words need the room.
            ViewThatFits(in: .horizontal) {
                if wide {
                    HStack(spacing: 8) { answers }.frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    EqualWidthHStack(spacing: 8, fills: true) { answers }
                }
                VStack(alignment: .leading, spacing: 0) { answers }
            }
            .disabled(deleting)
            // (a small button's tap reaches 5 points past it on both sides)
            .padding(.top, 5)
            .padding(.bottom, -5)
        }
        .padding(16)
        .background(.redSoft, in: RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous))
        .padding(.horizontal, margin)
        .padding(.top, 8)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        // VoiceOver goes to the question as it appears.
        .onAppear { questionFocused = true }
    }

    @ViewBuilder
    private var answers: some View {
        Button("Cancel") {
            asking = false
            failed = false
        }
        .buttonStyle(OutlineButtonStyle(fill: !wide))
        .accessibilityIdentifier("settings.delete.cancel")
        Button {
            Task { await deleteAccount() }
        } label: {
            Swap(on: deleting) { Text("Delete for good") } now: { Text("Deleting…") }
        }
        .buttonStyle(OutlineButtonStyle(tone: .destructive, fill: !wide))
        .accessibilityLabel(deleting ? "Deleting…" : "Delete for good")
        .accessibilityIdentifier("settings.delete.confirm")
    }

    private func deleteAccount() async {
        deleting = true
        failed = false
        defer { deleting = false }
        do {
            var code: String?
            if model.session.provider == .apple, !model.launch.demo {
                // Apple asks apps to revoke their access; that needs a fresh authorization.
                code = try await AppleReauthentication().run().authorizationCode
            }
            try await model.session.deleteAccount(appleAuthorizationCode: code)
            router.showSettings = false
            model.accountDeleted()
        } catch APIError.unauthorized {
            model.sessionEnded()
        } catch is APIError {
            failed = true
        } catch {
            // Closed Apple's confirmation: nothing happened.
        }
    }
}

/// The name shown in the app, yours to change (the web's `NameRow`): saved as you leave the field (or press Return), and
/// as the page goes away if it's still being typed in. It shows everywhere at once; if the server can't keep it, the one
/// before comes back and the row says so. An empty field isn't a name: the name comes back.
private struct NameRow: View {
    let name: String
    @Environment(AppModel.self) private var model
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsRowHeight) private var height
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = ""
    @State private var failed = false
    @FocusState private var typing: Bool

    /// The server's own limit (`NAME_MAX` in validate.ts).
    private static let longest = 100

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        title
                        field
                    }
                } else {
                    HStack(spacing: 16) {
                        title.fixedSize()
                        Spacer(minLength: 0)
                        field.frame(maxWidth: 240)
                    }
                }
            }
            .frame(minHeight: height)
            if failed {
                Text("Your name wasn’t saved. Check your connection and try again.")
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.redInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("settings.name.error")
            }
        }
        .padding(.horizontal, margin)
        .overlay(alignment: .bottom) { SettingsLine() }
        .onAppear { draft = name }
        .onChange(of: typing) { _, now in if !now { save() } }
        .onDisappear(perform: save)
    }

    private var title: some View {
        Text("Name")
            .font(.token(Tokens.Typography.body, weight: .medium))
            .foregroundStyle(.ink)
            .accessibilityHidden(true)
    }

    private var field: some View {
        TextField("Name", text: Binding(get: { draft }, set: { draft = String($0.prefix(Self.longest)) }))
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(.ink)
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($typing)
            .onSubmit { typing = false }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(typing ? Color.elevated : .surface2, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
                    .strokeBorder(failed ? Color.redInk : typing ? .ink : .line2, lineWidth: typing ? 1.5 : 1)
            }
            .animation(.easeOut(duration: Tokens.Motion.fast), value: typing)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel("Name")
            .accessibilityIdentifier("settings.name")
    }

    private func save() {
        let next = draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !next.isEmpty else {
            draft = model.session.user?.name ?? name
            return
        }
        guard next != model.session.user?.name else { return }
        draft = next
        failed = false
        Task {
            do {
                try await model.session.rename(to: next)
            } catch APIError.unauthorized {
                model.sessionEnded()
            } catch {
                failed = true
                draft = model.session.user?.name ?? name
            }
        }
    }
}

/// The email the account signed in with: one line at the end of the row, cut in the middle; at accessibility sizes,
/// under the title, shrinking rather than breaking (a hyphen in an address would read as part of it).
private struct EmailRow: View {
    let email: String
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsRowHeight) private var height
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            Text("Email")
                .font(.token(Tokens.Typography.body, weight: .medium))
                .foregroundStyle(.ink)
                .fixedSize()
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(email)
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(.ink3)
                .lineLimit(1)
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.5 : 1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .padding(.vertical, typeSize.isAccessibilitySize ? 8 : 0)
        .padding(.horizontal, margin)
        .accessibilityElement(children: .combine)
    }
}

/// Every task as a CSV file (the web's `ExportRow`): fetched first, then saved where the person picks, so the row can
/// say when the file is saved, or that it didn't come. One button all along, as wide as the longer of its words.
private struct ExportRow: View {
    @Environment(AppModel.self) private var model
    @Environment(TodayClock.self) private var clock
    @Environment(\.settingsMargin) private var margin
    @State private var state = Step.idle
    @State private var file: CSVFile?

    private enum Step { case idle, busy, done, failed }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(title: "Export tasks", last: true) {
                Button(action: download) {
                    Swap(on: state == .done) {
                        Label("Download CSV", systemImage: "arrow.down.to.line")
                    } now: {
                        Label("Downloaded", systemImage: "checkmark")
                    }
                }
                .buttonStyle(OutlineButtonStyle())
                .disabled(state == .busy)
                .accessibilityLabel(state == .done ? "Downloaded" : "Download CSV")
                .accessibilityIdentifier("settings.export")
            }
            if state == .failed {
                Text("The file didn’t download. Check your connection and try again.")
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.redInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, margin)
                    .padding(.bottom, 8)
            }
        }
        .animation(.easeOut(duration: Tokens.Motion.fast), value: state)
        .fileExporter(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }),
                      document: file, contentType: .commaSeparatedText,
                      defaultFilename: "hyperanchor-tasks-\(clock.today.description)") { result in
            switch result {
            case .success:
                state = .done
                AccessibilityNotification.Announcement("Downloaded").post()
            case .failure(let error):
                // Closing the picker isn't a failure.
                state = (error as NSError).code == NSUserCancelledError ? .idle : .failed
            }
        }
        .onChange(of: file == nil) { _, gone in
            // The picker went away without an answer (cancelled).
            if gone, state == .busy { state = .idle }
        }
        .task(id: state) {
            // "Downloaded" for a moment, then the button is itself again.
            guard state == .done else { return }
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { state = .idle }
        }
    }

    private func download() {
        state = .busy
        Task {
            do {
                file = CSVFile(data: try await model.session.backend.exportCSV())
            } catch APIError.unauthorized {
                state = .idle
                model.sessionEnded()
            } catch {
                state = .failed
            }
        }
    }
}
