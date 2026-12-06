import SwiftUI

struct InnstillingerVisning: View {
    @Environment(Innstillinger.self) private var innstillinger
    @Environment(Samling.self) private var samling
    @Environment(Skanner.self) private var skanner
    @Environment(\.dismiss) private var lukk

    @State private var leverandor: Leverandor = .gemini
    @State private var geminiNokkel = ""
    @State private var geminiModell = ""
    @State private var mistralNokkel = ""
    @State private var mistralModell = ""
    @State private var discogsToken = ""
    @State private var valuta = "EUR"
    @State private var bippelyd = true
    @State private var speilTilDiscogs = true
    @State private var nettside = ""
    @State private var nettsideBruker = ""
    @State private var nettsidePassord = ""
    @State private var importbeskjed: String?
    @State private var lastet = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Bildemodell", selection: $leverandor) {
                        ForEach(Leverandor.allCases) { leverandor in
                            Text(leverandor.navn).tag(leverandor)
                        }
                    }
                } footer: {
                    Text("Bildemodellen leser ryggene. Bildene sendes til leverandøren du velger her.")
                }

                if leverandor == .gemini {
                    Section {
                        SecureField("API-nøkkel", text: $geminiNokkel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Modell", text: $geminiModell)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Link("Hent nøkkel i Google AI Studio", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    } header: {
                        Text("Google Gemini")
                    } footer: {
                        Text("Standard er \(Innstillinger.standardGeminiModell). Har du brukt gemini-2.5-pro før, kan du skrive den inn her.")
                    }
                } else {
                    Section {
                        SecureField("API-nøkkel", text: $mistralNokkel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Modell", text: $mistralModell)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Link("Hent nøkkel hos Mistral", destination: URL(string: "https://console.mistral.ai/api-keys")!)
                    } header: {
                        Text("Mistral")
                    } footer: {
                        Text("Standard er \(Innstillinger.standardMistralModell). Andre Mistral-modeller som kan lese bilder, er mistral-large-latest og mistral-small-latest.")
                    }
                }

                Section {
                    SecureField("Personlig token", text: $discogsToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Valuta for pris", selection: $valuta) {
                        ForEach(Innstillinger.valutaer, id: \.self) { valuta in
                            Text(valuta).tag(valuta)
                        }
                    }
                    Link("Lag token på Discogs", destination: URL(string: "https://www.discogs.com/settings/developers")!)
                } header: {
                    Text("Discogs")
                } footer: {
                    Text("Brukes til å bekrefte funnene og hente år, omslag og laveste pris. Discogs har ikke norske kroner som valuta.")
                }

                if !innstillinger.discogsToken.isEmpty {
                    Section {
                        Toggle("Legg nye plater på Discogs også", isOn: $speilTilDiscogs)
                        if let bruker = samling.discogsBruker {
                            LabeledContent("Konto", value: bruker)
                        }
                        if let sist = samling.sistImportert {
                            LabeledContent("Sist hentet", value: sist.formatted(.relative(presentation: .named)))
                        }
                        Button {
                            Task {
                                if let nye = await samling.hentFraDiscogs(med: skanner.discogsKlient()) {
                                    importbeskjed = nye == 0 ? "Ingen nye plater" : "\(nye) nye plater lagt inn"
                                }
                            }
                        } label: {
                            if samling.importerer {
                                HStack { ProgressView(); Text("Henter samlingen …") }
                            } else {
                                Text("Hent samlingen fra Discogs")
                            }
                        }
                        .disabled(samling.importerer)
                        if let importbeskjed {
                            Text(importbeskjed).font(.footnote).foregroundStyle(.secondary)
                        }
                        if let feil = samling.feilmelding {
                            Text(feil).font(.footnote).foregroundStyle(Color.aksent)
                        }
                    } header: {
                        Text("Discogs-samling")
                    } footer: {
                        Text("Henting legger inn plater som mangler i Min samling, og fjerner aldri noe. Samlingen i appen virker også uten Discogs.")
                    }
                }

                Section {
                    TextField("Adresse", text: $nettside)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("Brukernavn i WordPress", text: $nettsideBruker)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Applikasjonspassord", text: $nettsidePassord)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Nettside")
                } footer: {
                    Text("Anmeldelser sendes som utkast til WordPress. Lag et applikasjonspassord under Profil → Applikasjonspassord i WordPress (ikke det vanlige passordet). Nettsiden må ha tillegget «Olavesen anmeldelser».")
                }

                Section {
                    Toggle("Bippelyd ved strekkode", isOn: $bippelyd)
                } footer: {
                    Text("Telefonen vibrerer uansett. Lyden følger lydløs-bryteren.")
                }

                Section {
                    Text("Nøklene lagres i nøkkelringen på telefonen og havner aldri i koden eller på GitHub.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Innstillinger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt") { lukk() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lagre") {
                        lagre()
                        lukk()
                    }
                }
            }
            .onAppear(perform: last)
        }
    }

    private func last() {
        guard !lastet else { return }
        lastet = true
        leverandor = innstillinger.leverandor
        geminiNokkel = innstillinger.geminiNokkel
        geminiModell = innstillinger.geminiModell
        mistralNokkel = innstillinger.mistralNokkel
        mistralModell = innstillinger.mistralModell
        discogsToken = innstillinger.discogsToken
        valuta = innstillinger.valuta
        bippelyd = innstillinger.bippelyd
        speilTilDiscogs = innstillinger.speilTilDiscogs
        nettside = innstillinger.nettside
        nettsideBruker = innstillinger.nettsideBruker
        nettsidePassord = innstillinger.nettsidePassord
    }

    private func lagre() {
        func renset(_ tekst: String) -> String {
            tekst.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        innstillinger.leverandor = leverandor
        innstillinger.geminiNokkel = renset(geminiNokkel)
        innstillinger.geminiModell = renset(geminiModell).isEmpty ? Innstillinger.standardGeminiModell : renset(geminiModell)
        innstillinger.mistralNokkel = renset(mistralNokkel)
        innstillinger.mistralModell = renset(mistralModell).isEmpty ? Innstillinger.standardMistralModell : renset(mistralModell)
        if renset(discogsToken) != innstillinger.discogsToken {
            // Et nytt token kan høre til en annen konto.
            samling.glemDiscogs()
        }
        innstillinger.discogsToken = renset(discogsToken)
        innstillinger.valuta = valuta
        innstillinger.bippelyd = bippelyd
        innstillinger.speilTilDiscogs = speilTilDiscogs
        innstillinger.nettside = renset(nettside)
        innstillinger.nettsideBruker = renset(nettsideBruker)
        innstillinger.nettsidePassord = renset(nettsidePassord)
        innstillinger.lagre()
    }
}
