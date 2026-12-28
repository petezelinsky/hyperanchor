import AuthenticationServices
import SwiftUI

/// The signed-out screen: one plain screen in the page's color, with nothing to scroll: the name, then an illustration
/// of what the app does, drawn with its own cards (SignInShowcase.swift; a picture with nothing in it to tap), then
/// Continue with Apple and with Google and the legal line, within the thumb's reach. No headline, no panel behind the
/// picture. On iPad the same, the picture larger, the buttons a column's width. It takes over from the launch screen:
/// while `splash` is on, the launch screen's sign covers it (RootView); as the sign fades, the screen rises in and the
/// picture starts.
struct SignInView: View {
    var splash = false
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var working: SignInProvider?
    @State private var error: String?
    @State private var appleNonce = Nonce.make()
    @State private var legal: URL?

    var body: some View {
        GeometryReader { geo in
            screen(geo.size, wide: widthClass == .regular && heightClass == .regular && geo.size.width >= 700)
        }
        .background(Color("LaunchBackground").ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .environment(\.openURL, OpenURLAction { url in
            legal = url
            return .handled
        })
        .sheet(item: $legal) { SafariView(url: $0).ignoresSafeArea() }
    }

    private func screen(_ size: CGSize, wide: Bool) -> some View {
        VStack(spacing: 0) {
            Wordmark(size: wide ? 24 : 22)
                .frame(height: wide ? 60 : 40)
                .rise(hidden: splash, delay: 0.06)
            SignInShowcase(playing: !splash, grow: wide)
                .frame(maxWidth: wide ? 680 : .infinity)
                .padding(.horizontal, wide ? 32 : 12)
                .padding(.top, wide ? 12 : 4)
                .rise(hidden: splash, delay: 0.1)
            actions(alignment: .center)
                .padding(.horizontal, 24)
                .frame(maxWidth: wide ? 420 : 440)
                .padding(.top, wide ? 16 : 8)
        }
        .padding(.bottom, wide ? 32 : 8)
        .frame(width: size.width, height: size.height)
    }

    /// The two ways in, a failure if there was one, and the legal line.
    private func actions(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            VStack(spacing: 10) {
                appleButton
                googleButton
            }
            .disabled(working != nil)

            if let message = error ?? model.session.notice.map({ tr($0) }) {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.redInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(.redSoft, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                    .padding(.top, 14)
                    .accessibilityIdentifier("signin.error")
            }

            // Two set lines: the documents always together on the second, neither name ever broken.
            VStack(alignment: alignment, spacing: 3) {
                let (agree, documents) = agreement
                Text(agree)
                Text(documents)
            }
            .font(.caption)
            .foregroundStyle(.ink2)
            .tint(.ink2)
            .multilineTextAlignment(alignment == .leading ? .leading : .center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 16)
        }
        .rise(hidden: splash, delay: 0.26)
    }

    /// "By continuing, you agree to the", and on the second line "Terms of Service and Privacy Policy.", the names underlined in a
    /// light gray.
    private var agreement: (agree: String, documents: AttributedString) {
        let lines = tr("By continuing, you agree to the\n[Terms of Service]({terms}) and [Privacy Policy]({privacy}).",
                       ["terms": "https://hyperanchor.app/terms", "privacy": "https://hyperanchor.app/privacy"])
            .split(separator: "\n", maxSplits: 1).map(String.init)
        let names = lines[lines.count - 1].replacing(/\[[^\]]*\]/) { $0.output.replacing(" ", with: "\u{A0}") }
        var text = (try? AttributedString(markdown: names)) ?? AttributedString()
        for run in text.runs where run.link != nil {
            text[run.range].underlineStyle = Text.LineStyle(pattern: .solid, color: .ink4)
        }
        return (lines[0], text)
    }

    @ViewBuilder
    private var appleButton: some View {
        if model.launch.demo {
            // UI tests and demos can't drive the system sheet: a stand-in that signs in to the demo account.
            Button { Task { await signInStub(.apple) } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "apple.logo")
                    Text(working == .apple ? tr("Signing in…") : tr("Continue with Apple"))
                }
            }
            .buttonStyle(ProviderButtonStyle())
            .accessibilityIdentifier("signin.apple")
        } else {
            SignInWithAppleButton(.continue) { request in
                appleNonce = Nonce.make()
                request.requestedScopes = [.fullName, .email]
                request.nonce = Nonce.sha256(appleNonce)
            } onCompletion: { result in
                Task { await finishApple(result) }
            }
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
            .frame(height: ProviderButtonStyle.height)
            .clipShape(Capsule())
            .accessibilityIdentifier("signin.apple")
        }
    }

    private var googleButton: some View {
        Button { Task { await signInWithGoogle() } } label: {
            HStack(spacing: 8) {
                if working == .google {
                    ProgressView().tint(scheme == .dark ? .black : .white)
                } else {
                    Image("GoogleG").resizable().frame(width: 18, height: 18)
                }
                Text(working == .google ? tr("Signing in…") : tr("Continue with Google"))
            }
        }
        .buttonStyle(ProviderButtonStyle())
        .accessibilityIdentifier("signin.google")
    }

    // MARK: Flows

    private func finishApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .success(let authorization):
            guard let credential = AppleCredential(authorization) else { return fail(tr("Sign-in didn’t work. Please try again.")) }
            await complete(.apple) {
                try await model.session.signIn(provider: .apple, idToken: credential.identityToken, nonce: appleNonce, name: credential.name)
            }
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { fail(tr("Sign-in didn’t work. Please try again.")) }
        }
    }

    private func signInWithGoogle() async {
        if model.launch.demo { return await signInStub(.google) }
        let oauth = GoogleOAuth(clientID: AppConfig.googleClientID)
        guard !oauth.clientID.isEmpty else { return fail(GoogleOAuth.Failure.notConfigured.errorDescription!) }
        await complete(.google) {
            let callback = try await webAuthentication.authenticate(using: oauth.authorizationURL, callbackURLScheme: oauth.callbackScheme, preferredBrowserSession: .shared)
            let idToken = try await oauth.idToken(from: callback)
            try await model.session.signIn(provider: .google, idToken: idToken, nonce: oauth.nonce, name: nil)
        }
    }

    private func signInStub(_ provider: SignInProvider) async {
        await complete(provider) {
            try await model.session.signIn(provider: provider, idToken: "demo", nonce: nil, name: nil)
        }
    }

    private func complete(_ provider: SignInProvider, _ run: () async throws -> Void) async {
        working = provider
        error = nil
        defer { working = nil }
        do {
            try await run()
            model.accountChanged()
        } catch ASWebAuthenticationSessionError.canceledLogin {
            // Closed the sheet.
        } catch let e as APIError {
            fail(e == .offline ? tr("You’re offline. Connect to the internet to sign in.") : tr("Sign-in didn’t work. Please try again."))
        } catch {
            fail((error as? LocalizedError)?.errorDescription ?? tr("Sign-in didn’t work. Please try again."))
        }
    }

    private func fail(_ message: String) {
        error = message
    }
}

/// "Continue with Google" (and the demo's Apple stand-in), matching the system Sign in with Apple button next to it:
/// a full-width pill, black (white in dark mode), 48 points, the mark centered next to the label.
struct ProviderButtonStyle: ButtonStyle {
    static let height: CGFloat = 48
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18.5, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
            .padding(.horizontal, 16)
            .frame(height: Self.height)
            .frame(maxWidth: .infinity)
            .background(scheme == .dark ? Color.white : Color.black, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// Hidden while the launch screen hands over; then fades in from a little below, after `delay`.
private struct Rise: ViewModifier {
    let hidden: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden && !reduceMotion ? 14 : 0)
            .animation(reduceMotion ? .easeInOut(duration: 0.35) : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.7).delay(delay), value: hidden)
    }
}

private extension View {
    func rise(hidden: Bool, delay: Double) -> some View {
        modifier(Rise(hidden: hidden, delay: delay))
    }
}
