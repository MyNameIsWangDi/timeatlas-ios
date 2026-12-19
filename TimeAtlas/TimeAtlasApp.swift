import SwiftUI

@main
struct TimeAtlasApp: App {
    var body: some Scene {
        WindowGroup {
            TimelineScreen()
                .preferredColorScheme(.dark)
        }
    }
}
