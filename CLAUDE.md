# Hyperanchor

One product, two clients: the web app (Next.js, repo root, deployed at hyperanchor.app) and the native
iPhone/iPad app (`ios/`, SwiftUI). Both talk to the same API (`src/app/api`) and show the same tasks.

## Mission: make life easier!

Hyperanchor helps a person get what they want and shape their day. Check every screen, feature and change against
these three principles, and drop whatever fails one of them:

1. **Simple to use!** Minimal and easy to control. Looking at a screen takes no effort and adds no cognitive load.
2. **Clear at first glance!** One look tells a person what they can do here and how to do it.
3. **Nothing in the way!** No barriers between a person and their goals: no extra steps and no needless limits
   (for example, as many goals as a person needs, not a fixed three).

New concepts stay black and white for now: no new colors (blue, red, green…) until the concept is right. Color, and
later gamification, come after that.

## Rule: every interface change lands in both

- Any change to the interface — copy, layout, behavior, colors, a new screen or control — is made **in the web
  and in iOS** in the same piece of work. The web is the reference for behavior; iOS follows it with native
  interactions (swipes, context menus, sheets) rather than copying web widgets.
- Colors, radii and shadows live in `design/tokens.json`. Change them there and run `npm run tokens`, which
  rewrites the token block in `src/app/globals.css` and `ios/Hyperanchor/Design/Tokens.swift`. Never edit the
  generated parts by hand.
- Calculations shared by both (dates, sorting, analytics in `src/lib/dates.ts`, `tasks.ts`, `stats.ts`) have Swift
  ports in `ios/Hyperanchor/Model/`. Change both, then run `node scripts/ios-fixtures.mjs`: it runs the web's code and
  rewrites the expected values the iOS parity tests check.
- Server/API changes keep both clients working: the web uses the cookie session, the app `Authorization: Bearer`.
- Verify both before calling it done:
  - Web: `npm run typecheck` and `npm run build`; look at the change in a browser (light and dark, phone width).
  - iOS: build and run the tests (below), run it in the simulator and look at the screens you touched in light
    and dark, on a small iPhone and on iPad.

## Commands

```bash
npm run typecheck && npm run build        # web
npm run tokens                            # regenerate design tokens for web + iOS
npm run i18n                              # every sentence in the code has its Russian, Polish and Belarusian
```

Xcode is installed in `/Applications` and selected with `xcode-select`, so Xcode commands need no prefix. The
Analytics page's shader (`LiquidLens.metal`) needs Xcode's Metal Toolchain: after installing Xcode, run
`xcodebuild -downloadComponent MetalToolchain` once.

```bash
xcodebuild -project ios/Hyperanchor.xcodeproj -scheme Hyperanchor -destination 'platform=iOS Simulator,name=iPhone 17' build
xcodebuild -project ios/Hyperanchor.xcodeproj -scheme Hyperanchor -destination 'platform=iOS Simulator,name=iPhone 17' test
```

The app accepts launch arguments for working without a server: `-demo` (signed in, sample tasks, in-memory
backend) and `-uitest` (the same, reset on every launch; used by the UI tests), plus `-signedOut`, `-offline`,
`-today YYYY-MM-DD`, `-appearance light|dark`, `-tab …` (see `ios/README.md`).

The Xcode project uses folders synchronized with disk: add files under `ios/Hyperanchor/` (or the test / widget
folders) and they're part of the target, no project edits needed.

## Conventions

- Web: see `README.md` (stack, API, env). Server changes must not break the web: run typecheck and build.
- Web languages (English, Русский, Polski, Беларуская): every word a person reads goes through `tr("…")` /
  `trn(n, "…", "…")` / `rich("…", {…})` from `src/lib/i18n.ts` — the English sentence in the code is the key. Add its
  Russian, Polish and Belarusian to `src/lib/locales/ru.ts`, `pl.ts` and `be.ts` in the same piece of work and run
  `npm run i18n`: it fails when a sentence is missing from any of the lists. Dates and numbers go through
  `src/lib/dates.ts` and `num()`, never `toLocale…("en-US")`. The pages the server draws (sign-in, legal) stay in
  English.
- iOS: Swift 6, SwiftUI, iOS 17+, no third-party dependencies. Design rules from the README apply: neutral grays,
  black primary buttons, one accent that means today / done / progress; red only for destructive actions and
  drops, green only for rises in analytics; never color body text with the accent.
