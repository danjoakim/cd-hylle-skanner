import SwiftUI

@main
@MainActor
struct CDSkannerApp: App {
    @State private var innstillinger: Innstillinger
    @State private var onskeliste: Onskeliste
    @State private var skanner: Skanner
    @State private var samling = Samling()
    @State private var vurderinger = Vurderinger()
    @State private var albuminfo = Albuminfolager()
    @State private var kritikere = Kritikere()
    @State private var albumlister = Albumlister()

    init() {
        Skrift.settOpp()
        let innstillinger = Innstillinger()
        _innstillinger = State(initialValue: innstillinger)
        _onskeliste = State(initialValue: Onskeliste())
        _skanner = State(initialValue: Skanner(innstillinger: innstillinger))
    }

    var body: some Scene {
        WindowGroup {
            RotVisning()
                .tint(.aksent)
                .environment(innstillinger)
                .environment(onskeliste)
                .environment(skanner)
                .environment(samling)
                .environment(vurderinger)
                .environment(albuminfo)
                .environment(kritikere)
                .environment(albumlister)
        }
    }
}
