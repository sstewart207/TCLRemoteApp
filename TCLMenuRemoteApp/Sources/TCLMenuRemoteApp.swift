import SwiftUI

@main
struct TCLMenuRemoteApp: App {
    var body: some Scene {
        MenuBarExtra("TCL TV", systemImage: "tv") {
            ContentView()
                .frame(width: 320)
                .padding(12)
        }
    }
}

