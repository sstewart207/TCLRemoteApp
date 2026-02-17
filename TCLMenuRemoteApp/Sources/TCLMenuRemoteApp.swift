import SwiftUI

@main
struct TCLMenuRemoteApp: App {
    @StateObject private var vm = TVViewModel()

    var body: some Scene {
        MenuBarExtra("TCL TV", systemImage: "tv") {
            ContentView(vm: vm)
                .frame(width: 320)
                .padding(12)
        }
    }
}
