import SwiftUI

/// iPad: the sidebar on the left for the whole height (`Sidebar` in Sidebar.tsx). It can be hidden, with its button or
/// `[`, and stays as it was left. The name on top; the pages (Tasks: the day, the week, the month; Goals; Roadmap;
/// Analytics; the Agent, where the server offers the AI); saving's status; and the account at the foot, which
/// opens the account panel.
struct Sidebar: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Wordmark(size: 18)
                Spacer(minLength: 0)
                Button { router.showSearch = true } label: {
                    Image(systemName: "magnifyingglass").font(.icon(15)).foregroundStyle(.ink3).frame(width: 28, height: 28).tapArea(8)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(tr("Search"))
                .accessibilityIdentifier("sidebar.search")
                SidebarButton(hide: true)
            }
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(height: 56)
            .hairline(.bottom)

            VStack(spacing: 2) {
                ForEach(Router.Page.shown) { page in
                    PageRow(page: page, current: router.page == page) { router.go(to: page, today: clock.today) }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)

            Spacer(minLength: 0)
            SyncStatus()
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            AccountRow(user: user)
                .padding(10)
        }
        .frame(width: 248)
        .frame(maxHeight: .infinity)
        .background(.canvas)
        .overlay(alignment: .trailing) { Rectangle().fill(.line).frame(width: 1) }
        // The keyboard comes up over the work area; the sidebar stays whole.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Sidebar"))
    }
}

/// A page in the sidebar: its icon and name, raised when it's the one on screen.
struct PageRow: View {
    let page: Router.Page
    let current: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                TabGlyph(line: page)
                    .foregroundStyle(current ? .ink : .ink2)
                Text(page.label)
                    .font(.token(Tokens.Typography.footnote, weight: current ? .semibold : .medium))
                    .foregroundStyle(.ink)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            // The page on screen: a flat gray, the color a row takes while pressed (no shadow).
            .background {
                if current { RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).fill(.line) }
            }
            .contentShape(TallerShape(by: 4))
        }
        .buttonStyle(RowPressStyle(radius: Tokens.Radius.sm, pressed: .line))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("page.\(page.rawValue)")
    }
}

/// The account at the sidebar's foot: avatar, name and email, and three dots, one above the other. On a flat gray while
/// its panel is open (no shadow, as the page on screen above it).
private struct AccountRow: View {
    let user: AppUser
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        let open = router.showAccount
        Button {
            router.showAccount = true
        } label: {
            HStack(spacing: 10) {
                Avatar(user: user, size: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text(user.name).font(.token(Tokens.Typography.footnote, weight: .semibold)).foregroundStyle(.ink)
                    Text(user.email).font(.token(Tokens.Typography.caption)).foregroundStyle(.ink3).truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: Icon.more)
                    .font(.icon(13))
                    .rotationEffect(.degrees(90))
                    .foregroundStyle(open ? .ink : .ink3)
                    .frame(width: 16)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 48)
            .background {
                if open { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.line) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle(radius: 10, pressed: .line))
        .accessibilityLabel(tr("{name}: account", ["name": user.name]))
        .accessibilityIdentifier("account")
        .popover(isPresented: $router.showAccount, arrowEdge: .bottom) {
            AccountPanel(user: user)
        }
    }
}

/// A row that shows its press as a quiet rounded tile (the web's hover).
struct RowPressStyle: ButtonStyle {
    var radius: CGFloat = Tokens.Radius.sm
    var pressed: Color = .surface3

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? pressed : .clear, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
    }
}

/// iPad's account panel (`AccountPanel` in Sidebar.tsx): who is signed in; Settings (Usage is in it); signing out as the
/// last line. Words only, as on the web. (iPhone has a page for it: `ProfileScreen`.)
struct AccountPanel: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    /// What a line asked for, done once the panel has gone (a window can't open while it is still leaving).
    @State private var then: (() -> Void)?
    private let offer = AIOffer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Avatar(user: user, size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    Text(user.name).font(.token(Tokens.Typography.footnote, weight: .semibold)).foregroundStyle(.ink)
                    Text(user.email).font(.token(Tokens.Typography.caption)).foregroundStyle(.ink3).truncationMode(.middle)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .accessibilityElement(children: .combine)

            rule
            PanelRow(title: tr("Settings")) { go { router.openSettings() } }
                .accessibilityIdentifier("settings")
            rule
            PanelRow(title: tr("Sign out")) { go { model.askSignOut() } }
                .accessibilityIdentifier("account.signOut")
        }
        .padding(6)
        .frame(width: 300)
        .presentationBackground(.elevated)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .task { await offer.refresh(model.session.backend) }
        .onDisappear {
            then?()
            then = nil
        }
    }

    private var rule: some View {
        Rectangle().fill(.line).frame(height: 1).padding(.horizontal, -6).padding(.vertical, 6)
    }

    private func go(_ run: @escaping () -> Void) {
        then = run
        router.showAccount = false
    }
}

/// A line in the account panel: its name, as the web's menu has it. 44 pt tall to tap.
private struct PanelRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.ink)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityLabel(title)
    }
}

/// The month to pick a day from, opened from the title (the web's MiniMonth): `CalendarMonth`, with the days that still
/// hold something to do dark and the rest quiet. iPhone (`large`): bigger days, in a sheet; iPad: a popover. Picking a
/// day closes it.
struct DayPicker: View {
    var large = false
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(TaskStore.self) private var store
    @State private var range: ClosedRange<DayKey>?

    var body: some View {
        CalendarMonth(picked: router.selected, today: clock.today, around: router.selected, large: large,
                      busy: { day in store.tasks(on: day).contains { !$0.done } },
                      onMonth: { first, last in range = first...last }) { day in
            router.select(day)
            router.showDayPicker = false
        }
        .task(id: range) { if let range { await store.load(range) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Pick a day"))
        .accessibilityIdentifier("dayPicker")
    }
}

extension Router.Page {
    /// The pages the sidebar lists: the Agent only where the server offers the AI (as the web lists it).
    @MainActor static var shown: [Router.Page] { allCases.filter { $0 != .agent || AIOffer.shared.voice == true } }
}

extension Router {
    /// A page from the sidebar or the row at iPhone's foot (the sidebar's Analytics, from Analytics itself: the period running
    /// now).
    func go(to page: Page, today: DayKey) {
        selectedTask = nil
        if page == .tasks {
            goHome(today: today)
        } else if page == .analytics, self.page == page, wide {
            goToToday(today)
        } else {
            focus = false
            open(page)
        }
    }
}
