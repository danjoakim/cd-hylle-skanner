import SwiftUI

/// Om albumet: omtale fra Wikipedia, sjanger og sporliste fra Discogs. Hentes når platen åpnes.
struct AlbuminfoSeksjon: View {
    let releaseId: Int
    let masterId: Int?

    @Environment(Albuminfolager.self) private var lager
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Skanner.self) private var skanner
    @State private var visHeleOmtalen = false
    @State private var visSpor = false

    var body: some View {
        Group {
            if let info = lager.info(for: releaseId) {
                if info.erTom {
                    Section("Om albumet") {
                        Text("Fant ingen omtale av dette albumet.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    innhold(info)
                }
            } else if lager.feilet.contains(releaseId) && !lager.henter.contains(releaseId) {
                Section("Om albumet") {
                    Button("Fikk ikke hentet omtalen. Prøv igjen") { Task { await hent() } }
                }
            } else {
                // Må alltid vise noe her: uten innhold blir .task under aldri kjørt.
                Section("Om albumet") {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Henter omtale …").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task(id: releaseId) { await hent() }
    }

    @ViewBuilder
    private func innhold(_ info: Albuminfo) -> some View {
        if let omtale = info.omtale {
            Section {
                Text(omtale.tekst)
                    .lineLimit(visHeleOmtalen ? nil : 6)
                    .onTapGesture { visHeleOmtalen.toggle() }
                if let side = omtale.side {
                    Link(destination: side) {
                        Label(omtale.sprak == "no" ? "Les mer på Wikipedia" : "Les mer på engelsk Wikipedia",
                              systemImage: "book")
                    }
                }
            } header: {
                Text("Om albumet")
            } footer: {
                Text("Fra Wikipedia, artikkelen «\(omtale.tittel)». Teksten kan brukes fritt (CC BY-SA 4.0) når kilden oppgis.")
            }
        }

        let sjanger = (info.sjangre + info.stiler).joined(separator: ", ")
        if !sjanger.isEmpty || !info.spor.isEmpty || info.merknader != nil {
            Section {
                if !sjanger.isEmpty {
                    LabeledContent("Sjanger", value: sjanger)
                }
                if !info.spor.isEmpty {
                    DisclosureGroup(isExpanded: $visSpor) {
                        ForEach(Array(info.spor.enumerated()), id: \.offset) { _, spor in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(spor.posisjon)
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 26, alignment: .leading)
                                Text(spor.tittel)
                                Spacer(minLength: 4)
                                Text(spor.varighet)
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } label: {
                        Text(info.spor.count == 1 ? "1 spor" : "\(info.spor.count) spor")
                    }
                }
                if let merknader = info.merknader {
                    Text(merknader)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(8)
                }
            } header: {
                Text(info.omtale == nil ? "Om albumet" : "Denne utgaven")
            } footer: {
                Text("Fra Discogs.")
            }
        }
    }

    private func hent() async {
        await lager.hent(releaseId: releaseId, masterId: masterId,
                         discogs: innstillinger.harDiscogs ? skanner.discogsKlient() : nil)
    }
}
