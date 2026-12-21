import SwiftUI
import UniformTypeIdentifiers

/// Settings → Account, one level down (the web's `AccountPage`): who is signed in, at the top; the name, yours to
/// change; your tasks as a CSV file; signing out. Then, apart, what can't be taken back: erasing everything in the
/// account, and deleting the account itself. Both ask first, in the system's own alert.
struct AccountSettings: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(SettingsWork.self) private var work
    @State private var alert = Alert(act: .erase)
    @State private var alerting = false

    /// What can't be taken back.
    private enum Act {
        case erase, delete

        var question: String { self == .erase ? "Erase all data?" : "Delete your account?" }
        var consequence: String {
            switch self {
            case .erase: "Every task, goal and summary is deleted for good. Your account stays, and you stay signed in."
            case .delete: "Your account and every task, goal and summary in it are deleted for good, and you’re signed out on every device."
            }
        }
        var confirm: String { self == .erase ? "Erase everything" : "Delete for good" }
        var failure: String { self == .erase ? "Couldn’t erase the data" : "Couldn’t delete your account" }
    }

    /// The alert on screen: the question, or that it didn't work.
    private struct Alert {
        var act: Act
        var failed = false
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                AccountHead(user: user)
                SettingsGroup {
                    NameRow(name: user.name)
                    ExportRow()
                    SignOutRow()
                }
                SettingsGroup {
                    actRow(.erase, "Erase all data…", busy: work.busy == .erase ? "Erasing…" : nil, id: "settings.erase")
                    actRow(.delete, "Delete account…", busy: work.busy == .delete ? "Deleting…" : nil, id: "settings.delete", last: true)
                }
                SettingsNote(text: "Erasing keeps your account. Deleting removes it with everything in it.")
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .settingsChrome("Account")
        .alert(alert.failed ? alert.act.failure : alert.act.question, isPresented: $alerting) {
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("settings.ask.cancel")
            Button(alert.failed ? "Try again" : alert.act.confirm, role: .destructive) { perform(alert.act) }
                .accessibilityIdentifier("settings.ask.confirm")
        } message: {
            Text(alert.failed ? "Check the connection and try again." : alert.act.consequence)
        }
    }

    private func actRow(_ act: Act, _ title: String, busy: String?, id: String, last: Bool = false) -> some View {
        Button {
            Haptics.warning()
            show(Alert(act: act))
        } label: {
            SettingsGoRow(title: busy ?? title, tone: .redInk, symbol: nil, busy: busy != nil)
        }
        .buttonStyle(SettingsGoStyle(last: last))
        .accessibilityIdentifier(id)
    }

    private func show(_ next: Alert) {
        alert = next
        alerting = true
    }

    private func perform(_ act: Act) {
        work.busy = act == .erase ? .erase : .delete
        Task {
            let done = act == .erase ? await erase() : await delete()
            work.busy = nil
            if !done { show(Alert(act: act, failed: true)) }
        }
    }

    /// Settings closes on the emptied day, with the word that it's done over it.
    private func erase() async -> Bool {
        do {
            try await model.eraseData()
            router.showSettings = false
            model.toaster.show("All data erased")
            return true
        } catch APIError.unauthorized {
            model.sessionEnded()
            return true
        } catch {
            return false
        }
    }

    private func delete() async -> Bool {
        let asksApple = model.session.provider == .apple && !model.launch.demo
        let outcome = await AccountDeletion.run(
            confirm: asksApple ? { try await AppleReauthentication().run().authorizationCode } : nil,
            delete: { try await model.session.deleteAccount(appleAuthorizationCode: $0) }
        )
        switch outcome {
        case .deleted:
            router.showSettings = false
            model.accountDeleted()
        case .sessionEnded:
            model.sessionEnded()
        case .cancelled:
            break
        case .failed:
            return false
        }
        return true
    }
}

/// Who is signed in: the photo or the initials, the name, the email.
private struct AccountHead: View {
    let user: AppUser
    @Environment(\.settingsMargin) private var margin

    var body: some View {
        VStack(spacing: 0) {
            Avatar(user: user, size: 72)
            Text(user.name)
                .type(Tokens.Typography.title2, weight: .semibold)
                .foregroundStyle(.ink)
                .lineLimit(3)
                .padding(.top, 12)
            Text(verbatim: breakable(user.email))
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink3)
                .accessibilityLabel(user.email)
                .padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, margin + SettingsMetrics.inset)
        .padding(.top, 12)
    }

    /// A long address goes on in the next line at its @ or a dot: broken anywhere else it would get a hyphen, which reads
    /// as part of it.
    private func breakable(_ email: String) -> String {
        email.replacingOccurrences(of: "@", with: "\u{200B}@").replacingOccurrences(of: ".", with: "\u{200B}.")
    }
}

/// The name shown in the app, yours to change (the web's `NameRow`), written right at the end of its row: saved as you
/// leave it (or press Return), and as the page goes away if it's still being typed in. It shows everywhere at once; if
/// the server can't keep it, the one before comes back and the row says so. An empty field isn't a name: the name comes
/// back.
private struct NameRow: View {
    let name: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = ""
    @State private var failed = false
    @FocusState private var typing: Bool

    /// The server's own limit (`NAME_MAX` in validate.ts).
    private static let longest = 100

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 16))
        VStack(spacing: 4) {
            layout {
                Text("Name")
                    .font(.token(SettingsMetrics.words))
                    .foregroundStyle(.ink)
                    .fixedSize()
                    .accessibilityHidden(true)
                field(large: large)
            }
            if failed {
                SettingsError(text: "Your name wasn’t saved. Check your connection and try again.")
                    .accessibilityIdentifier("settings.name.error")
            }
        }
        .settingsRowPlace(last: false)
        // The whole row takes the finger to the name.
        .contentShape(Rectangle())
        .onTapGesture { typing = true }
        .onAppear { draft = name }
        .onChange(of: typing) { _, now in if !now { save() } }
        .onDisappear(perform: save)
    }

    private func field(large: Bool) -> some View {
        TextField("Name", text: Binding(get: { draft }, set: { draft = String($0.prefix(Self.longest)) }))
            .font(.token(SettingsMetrics.words))
            .foregroundStyle(typing ? .ink : .ink3)
            .multilineTextAlignment(large ? .leading : .trailing)
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.return)
            .focused($typing)
            .onSubmit { typing = false }
            .frame(maxWidth: .infinity)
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

/// Every task as a CSV file (the web's `ExportRow`), the whole row a button: the file is fetched first, then saved where
/// the person picks, so the row can say when it is saving, when it is saved, or that it didn't come.
private struct ExportRow: View {
    @Environment(AppModel.self) private var model
    @Environment(TodayClock.self) private var clock
    @State private var state = Step.idle
    @State private var file: CSVFile?

    private enum Step { case idle, busy, done, failed }

    private var trail: String {
        switch state {
        case .idle, .failed: "CSV"
        case .busy: "Saving…"
        case .done: "Saved"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: download) {
                SettingsGoRow(title: "Export tasks", trail: trail, symbol: state == .done ? "checkmark" : "arrow.down.to.line", busy: state == .busy)
            }
            .buttonStyle(SettingsGoStyle(last: state == .failed))
            .disabled(state == .busy)
            .accessibilityIdentifier("settings.export")
            if state == .failed {
                SettingsError(text: "The file didn’t download. Check your connection and try again.")
                    .padding(.top, -7)
                    .settingsRowPlace(last: false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: Tokens.Motion.fast), value: state)
        .fileExporter(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }),
                      document: file, contentType: .commaSeparatedText,
                      defaultFilename: "hyperanchor-tasks-\(clock.today.description)") { result in
            switch result {
            case .success:
                state = .done
                Task {
                    try? await Task.sleep(for: .seconds(1.8))
                    if state == .done { state = .idle }
                }
            case .failure(let error):
                // Closing the picker isn't a failure.
                state = (error as NSError).code == NSUserCancelledError ? .idle : .failed
            }
        }
        .onChange(of: file == nil) { _, gone in
            // The picker went away without an answer (cancelled).
            if gone, state == .busy { state = .idle }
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

/// The CSV the server makes of every task, as a file to save.
struct CSVFile: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
