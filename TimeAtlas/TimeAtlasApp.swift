import SwiftUI
import Foundation

@main
struct TimeAtlasApp: App {
    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-preset") || args.contains("-tour") || args.contains("-demo") {
            TimelineData.shared.prepareForAutomation()
        }
    }

    var body: some Scene {
        WindowGroup {
            TimelineScreen()
                .preferredColorScheme(.dark)
        }
    }
}