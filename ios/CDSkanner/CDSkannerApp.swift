import SwiftUI

@main
@MainActor
struct CDSkannerApp: App {
    @State private var innstillinger: Innstillinger
    @State private var onskeliste: Onskeliste
    @State private var skanner: Skanner

    init() {
        let innstillinger = Innstillinger()
        _innstillinger = State(initialValue: innstillinger)
        _onskeliste = State(initialValue: Onskeliste())
        _skanner = State(initialValue: Skanner(innstillinger: innstillinger))
    }

    var body: some Scene {
        WindowGroup {
            HovedVisning()
                .environment(innstillinger)
                .environment(onskeliste)
                .environment(skanner)
        }
    }
}
