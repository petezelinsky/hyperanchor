import SwiftUI
import UniformTypeIdentifiers

/// Settings → Account, one level down (the web's `AccountPage`): who is signed in, at the top; the name, yours to
/// change; your data, as a CSV file or erased whole while the account stays; signing out and, last, deleting the account
/// with everything in it. What can't be taken back asks first, in the system's own alert.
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

        var question: String { self == .erase ? tr("Erase all data?") : tr("Delete your account?") }
        var consequence: String {
            switch self {
            case .erase: tr("Every task, goal and summary is deleted for good. Your account stays, and you stay signed in.")
            case .delete: tr("Your account and every task, goal and summary in it are deleted for good, and you’re signed out on every device.")
            }
        }
        var confirm: String { self == .erase ? tr("Erase everything") : tr("Delete for good") }
        var failure: String { self == .erase ? tr("Couldn’t erase the data") : tr("Couldn’t delete your account") }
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
                }
                SettingsGroup(title: tr("Your data")) {
                    ExportRow()
                    actRow(.erase, tr("Erase all data…"), busy: work.busy == .erase ? tr("Erasing…") : nil, id: "settings.erase")
                }
                SettingsGroup {
                    SignOutRow(last: false)
                    actRow(.delete, tr("Delete account…"), busy: work.busy == .delete ? tr("Deleting…") : nil, id: "settings.delete")
                }
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .settingsChrome(tr("Account"))
        .alert(alert.failed ? alert.act.failure : alert.act.question, isPresented: $alerting) {
            Button(tr("Cancel"), role: .cancel) {}
                .accessibilityIdentifier("settings.ask.cancel")
            Button(alert.failed ? tr("Try again") : alert.act.confirm, role: .destructive) { perform(alert.act) }
                .accessibilityIdentifier("settings.ask.confirm")
        } message: {
            Text(alert.failed ? tr("Check the connection and try again.") : alert.act.consequence)
        }
    }

    /// (the last of its card)
    private func actRow(_ act: Act, _ title: String, busy: String?, id: String) -> some View {
        Button {
            Haptics.warning()
            show(Alert(act: act))
        } label: {
            SettingsGoRow(title: busy ?? title, tone: .redInk, symbol: nil, busy: busy != nil)
        }
        .buttonStyle(SettingsGoStyle(last: true))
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
            // (offline, the answer can come while the question is still leaving, and one alert can't follow another then)
            if !done { try? await Task.sleep(for: .milliseconds(400)) }
            work.busy = nil
            if !done { show(Alert(act: act, failed: true)) }
        }
    }

    /// Settings closes on the emptied day, with the word that it's done over it.
    private func erase() async -> Bool {
        do {
            try await model.eraseData()
            router.showSettings = false
            model.toaster.show(tr("All data erased"))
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
                .padding(.top, 12)
            Text(verbatim: user.email.breakable)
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
}

/// The name shown in the app, yours to change (the web's `NameRow`), written right at the end of its row: saved as you
/// leave it (or press Return), and as the page goes away if it's still being typed in. It shows everywhere at once; if
/// the server can't keep it, the one before comes back and the row says so. An empty field isn't a name: the name comes
/// back.
private struct NameRow: View {
    let name: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ""
    @State private var failed = false
    @FocusState private var typing: Bool

    /// The server's own limit (`NAME_MAX` in validate.ts).
    private static let longest = 100

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            Text(tr("Name"))
                .font(.token(SettingsMetrics.words))
                .foregroundStyle(.ink)
                .fixedSize()
                .accessibilityHidden(true)
            field(large: large)
        }
        .settingsRowPlace(last: true, error: failed ? tr("Your name wasn’t saved. Check your connection and try again.") : nil)
        // The whole row takes the finger to the name.
        .contentShape(Rectangle())
        .onTapGesture { typing = true }
        .onAppear { draft = name }
        .onChange(of: typing) { _, now in if !now { save() } }
        .onDisappear(perform: save)
    }

    private func field(large: Bool) -> some View {
        TextField(tr("Name"), text: Binding(get: { draft }, set: { draft = String($0.prefix(Self.longest)) }))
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
            .accessibilityLabel(tr("Name"))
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
        say(failed: false)
        Task {
            do {
                try await model.session.rename(to: next)
            } catch APIError.unauthorized {
                model.sessionEnded()
            } catch {
                say(failed: true)
                draft = model.session.user?.name ?? name
            }
        }
    }

    private func say(failed now: Bool) {
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { failed = now }
    }
}

/// Every task as a CSV file (the web's `ExportRow`), the whole row a button: the file is fetched first, then saved where
/// the person picks, so the row can say when it is saving, when it is saved, or that it didn't come.
private struct ExportRow: View {
    @Environment(AppModel.self) private var model
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var state = Step.idle
    @State private var file: CSVFile?

    private enum Step { case idle, busy, done, failed }

    private var trail: String {
        switch state {
        case .idle, .failed: "CSV"
        case .busy: tr("Saving…")
        case .done: tr("Saved")
        }
    }

    var body: some View {
        Button(action: download) {
            SettingsGoRow(title: tr("Export tasks"), trail: trail, symbol: state == .done ? "checkmark" : "arrow.down.to.line",
                          busy: state == .busy,
                          error: state == .failed ? tr("The file didn’t download. Check your connection and try again.") : nil)
        }
        .buttonStyle(SettingsGoStyle())
        .disabled(state == .busy)
        .accessibilityIdentifier("settings.export")
        .fileExporter(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }),
                      document: file, contentType: .commaSeparatedText,
                      defaultFilename: "hyperanchor-tasks-\(clock.today.description)") { result in
            switch result {
            case .success:
                show(.done)
                Task {
                    try? await Task.sleep(for: .seconds(1.8))
                    if state == .done { show(.idle) }
                }
            case .failure(let error):
                // Closing the picker isn't a failure.
                show((error as NSError).code == NSUserCancelledError ? .idle : .failed)
            }
        }
        .onChange(of: file == nil) { _, gone in
            // The picker went away without an answer (cancelled).
            if gone, state == .busy { show(.idle) }
        }
    }

    private func download() {
        show(.busy)
        Task {
            do {
                file = CSVFile(data: try await model.session.backend.exportCSV())
            } catch APIError.unauthorized {
                show(.idle)
                model.sessionEnded()
            } catch {
                show(.failed)
            }
        }
    }

    private func show(_ next: Step) {
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { state = next }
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
