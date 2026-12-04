import SwiftUI

/// Fanelinjen nederst: jakten i butikken, samlingen hjemme og ønskelisten.
struct RotVisning: View {
    var body: some View {
        TabView {
            HovedVisning()
                .tabItem { Label("Jakt", systemImage: "binoculars.fill") }
            SamlingVisning()
                .tabItem { Label("Samling", systemImage: "square.stack.fill") }
            OnskelisteVisning()
                .tabItem { Label("Ønskeliste", systemImage: "star.fill") }
        }
    }
}
