import SwiftUI

@main
struct MyCamsApp: App {
    @StateObject private var store = CameraStore()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}
