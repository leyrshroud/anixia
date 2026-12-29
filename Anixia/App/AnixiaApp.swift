import SwiftUI
import UIKit
import AnixCore

@main
struct AnixiaApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var crashReporter = CrashReporter.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // First thing on launch: collect a report from a previous crash, start the new journal.
        CrashReporter.shared.install()
        BellNotifier.shared.install()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(appState)
                .tint(AnixColors.indicatorLabel)
                .background(AnixColors.background.ignoresSafeArea())
                .preferredColorScheme(.dark)
                .sheet(item: $crashReporter.pendingReport) { report in
                    CrashReportSheet(report: report)
                        .presentationDetents([.large])
                }
                .onOpenURL { url in
                    DeepLinkRouter.handle(url, appState: appState)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL {
                        DeepLinkRouter.handle(url, appState: appState)
                    }
                }
                .onChange(of: scenePhase) { phase in
                    guard phase == .active else { return }
                    Task { await appState.refreshNotificationCount() }
                }
        }
        .backgroundTask(.appRefresh(BellNotifier.taskIdentifier)) {
            await BellNotifier.shared.runInBackground()
        }
    }
}

/// Accepts `anixart://release/123` as well as `https://anixart.tv/release/123`-style links.
@MainActor
enum DeepLinkRouter {
    static func handle(_ url: URL, appState: AppState) {
        if url.scheme?.lowercased() == "anixart" {
            appState.handleDeepLink(url)
            return
        }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if let index = parts.firstIndex(where: { $0.lowercased() == "release" }),
           index + 1 < parts.count,
           let id = Int(parts[index + 1]),
           let rewritten = URL(string: "anixart://release/\(id)") {
            appState.handleDeepLink(rewritten)
        }
    }
}
