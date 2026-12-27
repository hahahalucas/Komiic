import SwiftUI
import UIKit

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

@Observable
final class AppPagerPosition {
    var progress: CGFloat = 0

    var catalogProgress: CGFloat { min(progress, CGFloat(CatalogPage.allCases.count - 1)) }
    var tabProgress: CGFloat { progress - catalogProgress }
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
            LazyHStack(spacing: 0) {
                ForEach(AppPage.ordered, id: \.self) { page in
                    screen(page)
                        .frame(width: width, height: size.height)
                        .clipped()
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

// UIKit owns the moving lens. Only a committed item selection reaches the pager.
@available(iOS 26.0, *)
struct LiquidTabBar: UIViewRepresentable {
    let selected: AppTab
    let tint: Color
    let select: (AppTab) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(select: select) }

    func makeUIView(context: Context) -> UITabBar {
        let bar = UITabBar()
        bar.items = AppTab.allCases.map { tab in
            let symbol = UIImage(systemName: tab.symbol + ".fill") ?? UIImage(systemName: tab.symbol)
            return UITabBarItem(title: tab.title, image: symbol, tag: tab.index)
        }
        bar.delegate = context.coordinator
        return bar
    }

    func updateUIView(_ bar: UITabBar, context: Context) {
        context.coordinator.select = select
        bar.tintColor = UIColor(tint)
        if bar.selectedItem?.tag != selected.index {
            bar.selectedItem = bar.items?[selected.index]
        }
    }

    @MainActor final class Coordinator: NSObject, UITabBarDelegate {
        var select: (AppTab) -> Void

        init(select: @escaping (AppTab) -> Void) {
            self.select = select
        }

        func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
            guard AppTab.allCases.indices.contains(item.tag) else { return }
            let log = URL.documentsDirectory.appendingPathComponent("select_\(AppTab.allCases[item.tag].rawValue)_\(Date().timeIntervalSince1970).txt")
            try? Data().write(to: log)
            select(AppTab.allCases[item.tag])
        }
    }
}

// Ask for high refresh only when UIKit already has display updates to present.
// No timer, per-frame SwiftUI state writes, or continuous redraws at rest.
@available(iOS 18.0, *)
struct TabRefreshPreference: UIViewRepresentable {
    func makeUIView(context: Context) -> RefreshView {
        let view = RefreshView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: RefreshView, context: Context) {}

    final class RefreshView: UIView {
        private var link: UIUpdateLink?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.isEnabled = false
            link = nil
            guard let screen = window?.windowScene?.screen, screen.maximumFramesPerSecond > 60 else { return }
            let peak = Float(min(120, screen.maximumFramesPerSecond))
            let preference = UIUpdateLink(view: self)
            preference.requiresContinuousUpdates = false
            preference.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: peak, preferred: peak)
            preference.isEnabled = true
            link = preference
        }
    }
}

// On earlier iOS versions the preview belongs only to the tab bar.
struct TabScrub: Equatable {
    let progress: CGFloat
    var tab: AppTab { AppTab.allCases[Int(progress.rounded())] }

    init(x: CGFloat, width: CGFloat, rightToLeft: Bool) {
        let count = CGFloat(AppTab.allCases.count)
        let distance = rightToLeft ? width - x : x
        progress = min(count - 1, max(0, distance / max(1, width / count) - 0.5))
    }
}

struct AppTabBar: View {
    static let phoneHeight: CGFloat = 62

    let selected: AppTab
    let position: AppPagerPosition
    let isPad: Bool
    let select: (AppTab) -> Void
    var phoneTint: Color = .blue
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.komiicTheme) private var theme
    @GestureState private var scrub: TabScrub?
    private var highlight: CGFloat { scrub?.progress ?? position.tabProgress }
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
            buttons.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            buttons.background(isPad ? .ultraThinMaterial : .regularMaterial, in: Capsule())
        }
    }

    private var buttons: some View {
        let layout = isPad ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 2))
        let highlightedIndex = Int(highlight.rounded())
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
        .sensoryFeedback(.selection, trigger: highlightedIndex) { _, _ in scrub != nil }
        .padding(4)
    }

    private func tabGesture(width: CGFloat) -> some Gesture {
        func preview(_ value: DragGesture.Value) -> TabScrub {
            TabScrub(x: value.location.x - inset, width: width - 2 * inset,
                     rightToLeft: layoutDirection == .rightToLeft)
        }
        return DragGesture(minimumDistance: 0)
            .updating($scrub) { value, state, _ in
                state = preview(value)
            }
            .onEnded { value in
                guard abs(value.translation.height) <= Self.phoneHeight else { return }
                select(preview(value).tab)
            }
    }

    private var indicator: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - 2 * inset) / CGFloat(AppTab.allCases.count)
            let direction: CGFloat = layoutDirection == .rightToLeft ? -1 : 1
            let lifted = scrub != nil && !reduceMotion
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
                .offset(x: highlight * width * direction)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(nil, value: position.progress)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
