import SwiftUI

enum AppPage: Hashable {
    case catalog(CatalogPage)
    case favorites, library, account

    static let ordered = CatalogPage.allCases.map(AppPage.catalog) + [.favorites, .library, .account]

    var tab: AppTab {
        switch self {
        case .catalog: return .home
        case .favorites: return .favorites
        case .library: return .library
        case .account: return .account
        }
    }

    var index: Int { Self.ordered.firstIndex(of: self) ?? 0 }
}

// A bottom-bar drag has one stop for Home, regardless of the selected catalog section.
struct TabScrub: Equatable {
    let home: CatalogPage
    var progress: CGFloat
    var isSettling = false

    var tab: AppTab { AppTab.allCases[Int(progress.rounded())] }

    init(home: CatalogPage, startX: CGFloat, x: CGFloat, width: CGFloat, rightToLeft: Bool) {
        self.home = home
        let count = CGFloat(AppTab.allCases.count)
        let slot = max(1, width / count)
        let start = rightToLeft ? width - startX : startX
        let origin = min(count - 1, max(0, floor(start / slot)))
        let translation = (x - startX) * (rightToLeft ? -1 : 1)
        progress = min(count - 1, max(0, origin + translation / slot))
    }

    func shows(_ page: AppPage) -> Bool {
        page.tab != .home || page == .catalog(home)
    }

    func offset(for page: AppPage, from scrollProgress: CGFloat) -> CGFloat {
        // Translate existing pages in place so their own scroll positions survive the preview.
        let normal = CGFloat(page.index) - scrollProgress
        return CGFloat(page.tab.index) - progress - normal
    }
}

@Observable
final class AppPagerPosition {
    var progress: CGFloat = 0
    var scrub: TabScrub?

    var catalogProgress: CGFloat {
        if let scrub { return CGFloat(AppPage.catalog(scrub.home).index) }
        return min(progress, CGFloat(CatalogPage.allCases.count - 1))
    }
    var tabProgress: CGFloat { scrub?.progress ?? (progress - catalogProgress) }
    var homeOpacity: Double { opacity(for: .home) }
    var settledPage: AppPage? {
        let index = progress.rounded()
        guard abs(progress - index) < 0.01 else { return nil }
        return AppPage.ordered[Int(index)]
    }

    func opacity(for tab: AppTab) -> Double {
        max(0, 1 - Double(abs(tabProgress - CGFloat(tab.index))))
    }
}

struct SlidingTabs<Screen: View>: View {
    @Binding var scrollPage: AppPage?
    let position: AppPagerPosition
    let didSettle: (AppPage) -> Void
    @ViewBuilder let screen: (AppPage) -> Screen
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrolling = false

    var body: some View {
        GeometryReader { viewport in
            pager(size: viewport.size)
                .frame(width: viewport.size.width, height: viewport.size.height)
                .clipped()
        }
    }

    @ViewBuilder private func pager(size: CGSize) -> some View {
        if #available(iOS 18.0, *) {
            scrollView(size: size)
                .onScrollPhaseChange { _, phase in
                    scrolling = phase != .idle
                    if phase == .idle { reportSettledPage() }
                }
        } else {
            scrollView(size: size)
        }
    }

    private func scrollView(size: CGSize) -> some View {
        let width = max(1, size.width)
        let rightToLeft = layoutDirection == .rightToLeft
        return ScrollView(.horizontal) {
            // Keep slots in the layout even when a drag previews nonadjacent pages.
            HStack(spacing: 0) {
                ForEach(AppPage.ordered, id: \.self) { page in
                    PagerSlot(page: page, position: position, reduceMotion: reduceMotion,
                              width: width, height: size.height, rightToLeft: rightToLeft) {
                        screen(page)
                    }
                    .id(page)
                }
            }
            .scrollTargetLayout()
            .onGeometryChange(for: CGFloat.self) { geometry in
                let frame = geometry.frame(in: .named(PagerSpace.pages))
                let offset = rightToLeft ? frame.maxX - width : -frame.minX
                return min(max(0, offset / width), CGFloat(AppPage.ordered.count - 1))
            } action: { progress in
                position.progress = progress
                if !scrolling { reportSettledPage() }
            }
        }
        .coordinateSpace(.named(PagerSpace.pages))
        .scrollIndicators(.hidden, axes: .horizontal)
        .contentMargins(.horizontal, 0, for: .scrollContent)
        .contentMargins(.bottom, 0, for: .scrollContent)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $scrollPage, anchor: .center)
    }

    private func reportSettledPage() {
        // A canceled drag settles on the original page. The scroll target can change before that.
        if let page = position.settledPage { didSettle(page) }
    }

    private enum PagerSpace { case pages }
}

private struct PagerSlot<Screen: View>: View {
    let page: AppPage
    let position: AppPagerPosition
    let reduceMotion: Bool
    let width: CGFloat
    let height: CGFloat
    let rightToLeft: Bool
    @ViewBuilder let screen: () -> Screen
    @State private var loaded = false

    var body: some View {
        let scrub = reduceMotion ? nil : position.scrub
        let visible = scrub?.shows(page) ?? true
        let offset = scrub?.offset(for: page, from: position.progress) ?? 0
        Color.clear
            .frame(width: width, height: height)
            .overlay {
                // Defer heavy feeds until a swipe or a drag brings them near the viewport.
                if loaded || (visible && abs(CGFloat(page.index) - position.progress + offset) <= 1.1) {
                    screen()
                        .frame(width: width, height: height)
                        .clipped()
                        .onAppear { loaded = true }
                }
            }
            .opacity(visible ? 1 : 0)
            .offset(x: offset * width * (rightToLeft ? -1 : 1))
            .allowsHitTesting(scrub == nil)
    }
}

struct AppTabBar: View {
    static let phoneHeight: CGFloat = 62

    let selected: AppTab
    let position: AppPagerPosition
    let isPad: Bool
    let select: (AppTab) -> Void
    var homePage: CatalogPage = .all
    var phoneTint: Color = .blue
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.komiicTheme) private var theme
    @GestureState private var pressed = false
    private var inset: CGFloat { isPad ? 0 : 7 }
    private var tint: Color { isPad ? theme.accent : phoneTint }

    var body: some View {
        surface
            .frame(maxWidth: isPad ? 420 : .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("主标签页")
    }

    @ViewBuilder private var surface: some View {
        if reduceTransparency {
            buttons.background(theme.card, in: Capsule())
        } else if #available(iOS 26.0, *) {
            buttons.glassEffect(.regular.interactive(isPad), in: Capsule())
        } else {
            buttons.background(isPad ? .ultraThinMaterial : .regularMaterial, in: Capsule())
        }
    }

    private var buttons: some View {
        let layout = isPad ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 2))
        let highlightedIndex = Int(position.tabProgress.rounded())
        return HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                Button { select(tab) } label: {
                    layout {
                        Image(systemName: tab.symbol)
                            .symbolVariant(isPad ? .none : .fill)
                            .font(.system(size: isPad ? 16 : 23, weight: .medium))
                        Text(tab.title).font((isPad ? Font.subheadline : .caption2).weight(isPad ? .medium : .semibold))
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(tab.index == highlightedIndex ? tint : Color.primary)
                    .frame(maxWidth: .infinity, minHeight: isPad ? 44 : Self.phoneHeight - 8)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected == tab ? [.isSelected] : [])
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, inset)
        .background { indicator }
        .overlay {
            if !isPad {
                // One touch surface keeps ownership when the finger crosses button boundaries.
                // The buttons remain available to VoiceOver and keyboard users.
                GeometryReader { geometry in
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(tabGesture(width: geometry.size.width))
                }
                .accessibilityHidden(true)
            }
        }
        .onChange(of: pressed) { _, isPressed in
            // SwiftUI also resets GestureState when the system cancels a touch.
            if !isPressed, position.scrub?.isSettling == false { select(selected) }
        }
        .sensoryFeedback(.selection, trigger: highlightedIndex) { _, _ in
            pressed && position.scrub?.isSettling == false
        }
        .padding(4)
    }

    private func tabGesture(width: CGFloat) -> some Gesture {
        func scrub(_ value: DragGesture.Value) -> TabScrub {
            TabScrub(home: homePage, startX: value.startLocation.x - inset, x: value.location.x - inset,
                     width: width - 2 * inset, rightToLeft: layoutDirection == .rightToLeft)
        }
        return DragGesture(minimumDistance: 0)
            .updating($pressed) { _, pressed, _ in pressed = true }
            .onChanged { value in
                let distance = abs(value.translation.width)
                guard position.scrub?.isSettling == false ||
                        (distance >= 3 && distance > abs(value.translation.height)) else { return }
                position.scrub = scrub(value)
            }
            .onEnded { value in
                let end = scrub(value)
                if position.scrub?.isSettling == false {
                    position.scrub = end
                } else if abs(value.translation.height) > Self.phoneHeight {
                    return
                }
                select(end.tab)
            }
    }

    private var indicator: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - 2 * inset) / CGFloat(AppTab.allCases.count)
            let direction: CGFloat = layoutDirection == .rightToLeft ? -1 : 1
            let lifted = pressed && !reduceMotion
            let fill = Color.primary.opacity(colorScheme == .dark ? 0.15 : 0.075)
            Capsule().fill(isPad ? theme.accent.opacity(0.18) : fill)
                .overlay {
                    if lifted {
                        Capsule().strokeBorder(.white.opacity(0.55), lineWidth: 1)
                    }
                }
                .frame(width: width + 2 * inset, height: geometry.size.height)
                .scaleEffect(x: lifted ? 1.05 : 1, y: lifted ? 1.10 : 1)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: lifted)
                .offset(x: position.tabProgress * width * direction)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(nil, value: position.progress)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

