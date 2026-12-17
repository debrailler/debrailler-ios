import SwiftUI

@main
struct DebraillerApp: App {
    @StateObject private var settings: AppSettings

    init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ui-test-reset-onboarding") {
            UserDefaults.standard.removeObject(forKey: ScanView.guideCompletionKey)
        }
        if arguments.contains("--ui-test-reset-settings") {
            AppSettings.reset()
            UserDefaults.standard.removeObject(forKey: "lastScanSubject")
        }
        #endif
        _settings = StateObject(wrappedValue: AppSettings())
    }

    var body: some Scene {
        WindowGroup {
            ScanView()
                .environmentObject(settings)
                .environment(\.locale, settings.resolvedLocale)
                .preferredColorScheme(settings.theme.colorScheme)
                .onAppear { settings.applyWindowInterfaceStyle() }
        }
    }
}
