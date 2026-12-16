import SwiftUI
import UniformTypeIdentifiers

/// Settings → Account, one level down (`AccountPage` in SettingsSheet.tsx): the name (yours to change) and the email, and what you
/// signed in with; the tasks as a CSV file; signing out and, at the very end, deleting the account, which takes a
/// second, deliberate step. For Apple accounts the deletion asks to confirm the sign-in first, so the server can revoke
/// the app's access (App Store 5.1.1(v)).
struct AccountSettings: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(\.settingsMargin) private var margin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var asking = false
    @State private var deleting = false
    @State private var deleteFailed = false
    @State private var export = Export.idle
    @State private var exported: CSVFile?
    @AccessibilityFocusState private var questionFocused: Bool

    /// Where exporting the tasks is: fetching the file, saved (for a moment), or what went wrong.
    enum Export: Equatable {
        case idle, busy, done
        case failed(String)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SettingsGroup(label: "Profile", first: true) {
                    NameRow()
                    SettingsRow(title: "Email", sep: true) { SettingsValue(text: user.email) }
                    if let provider {
                        SettingsRow(title: "Signed in with", sep: true) { SettingsValue(text: provider) }
                    }
                }

                SettingsGroup(label: "Your data") {
                    SettingsRow(title: "Export tasks") { exportButton }
                    if case .failed(let message) = export {
                        SettingsError(text: message)
                            .accessibilityIdentifier("settings.export.error")
                    }
                }

                SettingsGroup(label: "Sign out or delete the account", hidden: true) {
                    Button {
                        router.showSettings = false
                        model.signOut()
                    } label: {
                        Text("Sign out")
                            .font(.token(Tokens.Typography.body, weight: .medium))
                            .foregroundStyle(.ink)
                    }
                    .buttonStyle(SettingsGoStyle())
                    .accessibilityIdentifier("settings.signOut")

                    if asking {
                        question
                    } else {
                        Button {
                            asking = true
                        } label: {
                            Text("Delete account…")
                                .font(.token(Tokens.Typography.body, weight: .medium))
                                .foregroundStyle(.redInk)
                        }
                        .buttonStyle(SettingsGoStyle(sep: true))
                        .transition(.opacity)
                        .accessibilityIdentifier("settings.delete")
                    }
                }
            }
            .padding(.horizontal, margin)
            .padding(.bottom, 12)
        }
        .settingsChrome("Account")
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: asking)
        .fileExporter(isPresented: saving, document: exported, contentType: .commaSeparatedText,
                      defaultFilename: "hyperanchor-tasks-\(clock.today.description)") { result in
            switch result {
            case .success:
                saved()
            case .failure(let error):
                let cancelled = (error as? CocoaError)?.code == .userCancelled
                export = cancelled ? .idle : .failed("Couldn’t save the file. Try again.")
            }
        }
    }

    /// The system's sheet to save the file, open while there's a file to save. Closed without saving, the button is as
    /// it was.
    private var saving: Binding<Bool> {
        Binding(get: { exported != nil }, set: { shown in
            guard !shown else { return }
            exported = nil
            if export == .busy { export = .idle }
        })
    }

    /// Apple or Google (nothing for the demo account).
    private var provider: String? {
        switch model.session.provider {
        case .apple: "Apple"
        case .google: "Google"
        case nil: nil
        }
    }

    /// Download CSV; once the file is saved, "Downloaded" for a moment.
    @ViewBuilder
    private var exportButton: some View {
        if export == .done {
            Button {} label: {
                Label("Downloaded", systemImage: "checkmark")
            }
            .buttonStyle(OutlineButtonStyle())
            .allowsHitTesting(false)
            .accessibilityIdentifier("settings.export")
        } else {
            Button(action: download) {
                Label("Download CSV", systemImage: "arrow.down.to.line")
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(export == .busy)
            .accessibilityIdentifier("settings.export")
        }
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
            if deleteFailed {
                Text("Couldn’t delete your account. Check your connection and try again.")
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.redInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .accessibilityIdentifier("settings.delete.error")
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Cancel") {
                    asking = false
                    deleteFailed = false
                }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityIdentifier("settings.delete.cancel")
                Button(deleting ? "Deleting…" : "Delete for good") {
                    Task { await deleteAccount() }
                }
                .buttonStyle(OutlineButtonStyle(tone: .destructive))
                .accessibilityIdentifier("settings.delete.confirm")
            }
            .disabled(deleting)
            .padding(.top, 6)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.redSoft, in: RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous))
        .padding(.top, 8)
        .padding(.bottom, 12)
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        // VoiceOver goes to the question as it appears.
        .onAppear { questionFocused = true }
    }

    /// Every task as a CSV file: fetched first, so the row can say when the file is saved, or that it didn't come.
    private func download() {
        export = .busy
        Task {
            do {
                exported = CSVFile(data: try await model.session.backend.exportCSV())
            } catch {
                export = .failed("The file didn’t download. Check your connection and try again.")
            }
        }
    }

    private func saved() {
        export = .done
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if export == .done { export = .idle }
        }
    }

    private func deleteAccount() async {
        deleting = true
        deleteFailed = false
        defer { deleting = false }
        do {
            var code: String?
            if model.session.provider == .apple, !model.launch.demo {
                // Apple asks apps to revoke their access; that needs a fresh authorization.
                code = try await AppleReauthentication().run().authorizationCode
            }
            try await model.session.deleteAccount(appleAuthorizationCode: code)
            router.showSettings = false
            model.store?.reset()
            model.accountChanged()
            model.session.notice = nil
        } catch is APIError {
            deleteFailed = true
        } catch {
            // Closed Apple's confirmation: nothing happened.
        }
    }
}

/// The name shown in the app, yours to change (`NameRow` in SettingsSheet.tsx): saved as you leave the field or press
/// Return, and as the page goes if it's still in it. An empty field isn't a name: the name comes back. It shows
/// everywhere once the server has kept it; if it can't, the one before comes back and the row says so.
private struct NameRow: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @State private var failed = false
    /// The name on its way to the server (asked once, however the field is left).
    @State private var sending: String?
    @FocusState private var editing: Bool

    /// The server's limit (`NAME_MAX`).
    private static let longest = 100

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        VStack(spacing: 0) {
            SettingsRow(title: "Name", titleHidden: true) {
                TextField("Name", text: $draft)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($editing)
                    .onSubmit { save() }
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(.ink)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: 240, minHeight: 36)
                    .background(editing ? Color.elevated : Color.surface2, in: shape)
                    .overlay(shape.strokeBorder(editing ? Color.ink : Color.line2, lineWidth: editing ? 1.5 : 1))
                    .animation(.easeOut(duration: Tokens.Motion.fast), value: editing)
                    .accessibilityLabel("Name")
                    .accessibilityIdentifier("settings.name")
                    // The field takes what the name leaves, up to its width.
                    .layoutPriority(1)
            }
            if failed {
                SettingsError(text: "Your name wasn’t saved. Check your connection and try again.")
                    .accessibilityIdentifier("settings.name.error")
            }
        }
        .onAppear { draft = model.session.user?.name ?? "" }
        .onChange(of: draft) { _, text in
            if text.count > Self.longest { draft = String(text.prefix(Self.longest)) }
        }
        .onChange(of: editing) { _, now in
            if !now { save() }
        }
        .onDisappear { save(leaving: true) }
    }

    private func save(leaving: Bool = false) {
        let before = model.session.user?.name ?? ""
        let next = draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !next.isEmpty else {
            if !leaving { draft = before }
            return
        }
        if !leaving { draft = next }
        guard next != before, next != sending else { return }
        sending = next
        failed = false
        Task {
            do {
                try await model.session.rename(next)
            } catch {
                if !editing { draft = model.session.user?.name ?? before }
                failed = true
            }
            if sending == next { sending = nil }
        }
    }
}
