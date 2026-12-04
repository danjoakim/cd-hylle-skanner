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
                        if let bruker = samling.brukernavn {
                            LabeledContent("Konto", value: bruker)
                            LabeledContent("Plater i samlingen", value: "\(samling.antall)")
                        }
                        if let sist = samling.sistOppdatert {
                            LabeledContent("Oppdatert", value: sist.formatted(.relative(presentation: .named)))
                        }
                        Button {
                            Task { await samling.oppdater(med: skanner.discogsKlient()) }
                        } label: {
                            if samling.oppdaterer {
                                HStack { ProgressView(); Text("Henter samlingen …") }
                            } else {
                                Text("Oppdater samlingen nå")
                            }
                        }
                        .disabled(samling.oppdaterer)
                        if let feil = samling.feilmelding {
                            Text(feil).font(.footnote).foregroundStyle(Color.aksent)
                        }
                    } header: {
                        Text("Discogs-samling")
                    } footer: {
                        Text("Brukes til å varsle når du har en plate fra før. Samlingen lagres på telefonen, så sjekken virker også uten dekning.")
                    }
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
        innstillinger.discogsToken = renset(discogsToken)
        innstillinger.valuta = valuta
        innstillinger.bippelyd = bippelyd
        innstillinger.lagre()
    }
}
