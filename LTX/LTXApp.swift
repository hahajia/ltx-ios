import SwiftUI

@main
struct LTXApp: App {
    @UIApplicationDelegateAdaptor(LTXAppDelegate.self) private var appDelegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(store)
                .onAppear {
                    ChunkPack.normalizeProtection()
                    ChunkPack.shared.resumeIfNeeded()
                }
                .preferredColorScheme(.dark)
                .tint(Color(red: 1.0, green: 0.36, blue: 0.48))
        }
    }
}