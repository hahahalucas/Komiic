import SwiftUI
import UIKit
import UserNotifications

@main
@MainActor
struct KomiicApp: App {
    @UIApplicationDelegateAdaptor(KomiicAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil {
                Color.clear
            } else {
                AppContainerView()
            }
        }
    }
}

@MainActor
private struct AppContainerView: View {
    @StateObject private var library: LibraryStore
    @StateObject private var downloads: DownloadStore
    @StateObject private var content: AppContentStore
    @StateObject private var imageSources: ImageSourceStore
    @StateObject private var settings: ReaderSettings

    init() {
        SessionCookieStore.shared.restore()
        let settings = ReaderSettings()
        let content = AppContentStore()
        let imageSources = ImageSourceStore(primary: { mode in content.account(mode: mode).imageSourceAccount })
        _settings = StateObject(wrappedValue: settings)
        _content = StateObject(wrappedValue: content)
        _imageSources = StateObject(wrappedValue: imageSources)
        _downloads = StateObject(wrappedValue: DownloadStore(imageLoader: { page, url in
            try await imageSources.imageData(for: page, baseURL: url)
        }))
        _library = StateObject(wrappedValue: LibraryStore(initialMode: settings.contentMode))
    }

    var body: some View {
        let theme = KomiicTheme(palette: settings.palette)
        RootView()
            .environmentObject(library)
            .environmentObject(downloads)
            .environmentObject(settings)
            .environmentObject(content)
            .environmentObject(imageSources)
            .environment(\.komiicTheme, theme)
            .tint(theme.accent)
            .preferredColorScheme(settings.theme.colorScheme)
            .task {
                #if targetEnvironment(simulator)
                Task { await inspectCatalogScroll() }
                #endif
                downloads.applyCachePolicy(settings.cachePolicy)
                OrientationController.apply(settings.orientation)
            }
            .onChange(of: settings.orientation) { _, value in OrientationController.apply(value) }
            .onChange(of: settings.cachePolicy) { _, value in downloads.applyCachePolicy(value) }
            .onReceive(NotificationCenter.default.publisher(for: .komiicSessionDidChange).receive(on: DispatchQueue.main)) { _ in
                content.synchronizeSessionScopes()
                library.synchronizeSessionScopes()
            }
    }
}

final class KomiicAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .allButUpsideDown
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : Self.orientationMask
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                           withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

enum OrientationController {
    @MainActor static func apply(_ orientation: ReaderOrientation) {
        guard UIDevice.current.userInterfaceIdiom != .pad else {
            KomiicAppDelegate.orientationMask = .all
            return
        }
        KomiicAppDelegate.orientationMask = orientation.mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation.mask)) { _ in }
        }
    }
}

#if targetEnvironment(simulator)
@MainActor
private func inspectCatalogScroll() async {
    let documents = URL.documentsDirectory
    func record(_ value: String, _ name: String) {
        try? value.write(to: documents.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    func pause(_ milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }
    await pause(2400)
    guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else {
        record("No window", "failed")
        return
    }
    func descendants(_ view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { descendants($0) }
    }
    func describe(_ view: UIView) -> String {
        let rect = view.convert(view.bounds, to: window)
        var text = "\(type(of: view)) \(rect) bottom=\(rect.maxY) safe=\(view.safeAreaInsets) clips=\(view.clipsToBounds)"
        if let scroll = view as? UIScrollView {
            text += " content=\(scroll.contentSize) adjusted=\(scroll.adjustedContentInset) offset=\(scroll.contentOffset)"
        }
        return text
    }
    let views = descendants(window)
    let scrolls = views.compactMap { $0 as? UIScrollView }
    var log = ([window as UIView] + scrolls).map { describe($0) }.joined(separator: "\n") + "\n"
    guard let feed = scrolls.first(where: { $0.contentSize.height > window.bounds.height * 1.3 && $0.convert($0.bounds, to: window).contains(CGPoint(x: window.bounds.midX, y: window.bounds.midY)) }) else {
        record(log, "failed")
        return
    }
    var view: UIView? = feed
    while let v = view {
        log += "  \(describe(v))\n"
        view = v.superview
    }
    let end = feed.contentSize.height - feed.bounds.height + feed.adjustedContentInset.bottom
    for (index, delta) in [CGFloat(0), 170, 210, 250, end + feed.adjustedContentInset.top].enumerated() {
        feed.setContentOffset(CGPoint(x: 0, y: delta - feed.adjustedContentInset.top), animated: false)
        await pause(700)
        log += "position \(index) \(describe(feed))\n"
        record(log, "stage\(index)")
        for _ in 0..<150 {
            if FileManager.default.fileExists(atPath: documents.appendingPathComponent("ack\(index)").path) { break }
            await pause(100)
        }
    }
}
#endif
