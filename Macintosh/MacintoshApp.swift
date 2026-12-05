import SwiftUI

// MARK: - Macintosh — Native Customer App
// Universal SwiftUI app: iPhone, iPad, Mac and iMac (two targets share
// this code: iOS + macOS). iPhone / iPad / Mac / iMac only — no other
// Apple device family is a platform or a catalog entry for this app.
// NOT a website. The reception dashboard is a separate website — it is
// NOT in this repo; this app links to it and is ready to share data with
// it through the backend integration point in AppStore.swift.
//
// Brand: black + orange #F47A20, clean premium minimal.
// Default theme is LIGHT — the customer enables Dark mode themselves
// (Settings or the assistant); the choice is saved on the device.
// Arabic primary, English toggle. Assistant model: Google Gemini Flash
// (see GeminiAssistant.swift) with a simulated fallback when no API key
// is configured. No payments, no real WhatsApp API, no real Google/Apple
// auth in this build — all simulated and labelled as such.

@main
struct MacintoshApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
        #if os(macOS)
        .windowStyle(.titleBar)
        .windowResizability(.contentSize)
        #endif
    }
}
