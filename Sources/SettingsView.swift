import Combine
import ServiceManagement
import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case general, correction, automatic, shortcuts, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "Général"
        case .correction: "Correction"
        case .automatic: "Automatique"
        case .shortcuts: "Raccourcis"
        case .about: "À propos"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .correction: "wand.and.sparkles"
        case .automatic: "bolt.fill"
        case .shortcuts: "keyboard.fill"
        case .about: "info.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .correction: .indigo
        case .automatic: .orange
        case .shortcuts: .purple
        case .about: .blue
        }
    }
}

// @State is a macro in this SDK and the Command Line Tools ship without its plugin.
final class Box<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

struct Tile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: .rect(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct SettingsView: View {
    @ObservedObject var app: App
    @StateObject private var pane = Box<Pane?>(.general)

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane.value) { pane in
                Label { Text(pane.title) } icon: { Tile(symbol: pane.symbol, color: pane.color) }
            }
            .navigationSplitViewColumnWidth(200)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch pane.value ?? .general {
                case .general: GeneralPane(app: app)
                case .correction: CorrectionPane()
                case .automatic: AutomaticPane(app: app)
                case .shortcuts: ShortcutsPane(app: app)
                case .about: AboutPane()
                }
            }
            .formStyle(.grouped)
            .navigationTitle((pane.value ?? .general).title)
        }
    }
}

struct GeneralPane: View {
    @ObservedObject var app: App
    @StateObject private var launchAtLogin = Box(SMAppService.mainApp.status == .enabled)
    @StateObject private var trusted = Box(AXIsProcessTrusted())

    var body: some View {
        Form {
            Section("Système") {
                Toggle("Ouvrir à l'ouverture de session", isOn: Binding(get: { launchAtLogin.value }, set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        app.report(error.localizedDescription)
                    }
                    launchAtLogin.value = SMAppService.mainApp.status == .enabled
                }))
            }
            Section("Autorisation") {
                LabeledContent {
                    if trusted.value {
                        Label("Autorisée", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Autoriser…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                } label: {
                    Text("Accessibilité")
                    Text("Nécessaire au raccourci clavier, pas au clic droit")
                }
            }
            Section("Activité") {
                LabeledContent("Dernière correction", value: app.status)
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in trusted.value = AXIsProcessTrusted() }
    }
}

struct CorrectionPane: View {
    @AppStorage("provider") private var provider: Provider = .claude
    @AppStorage("model") private var model: Model = .opus
    @AppStorage("effort") private var effort: Effort = .low
    @AppStorage("mode") private var mode: Mode = .rewrite

    var body: some View {
        Form {
            Section {
                Picker("Fournisseur", selection: $provider) {
                    ForEach(Provider.allCases, id: \.self) { Text($0.label) }
                }
            }
            if provider == .claude {
                Section {
                    Picker(selection: $model) {
                        ForEach(Model.allCases, id: \.self) { Text($0.label) }
                    } label: {
                        Text("Modèle")
                        Text("Dernière version de chaque modèle, via Claude Code")
                    }
                    EffortPicker(effort: $effort, choices: Effort.claude)
                } header: {
                    Text("Modèle")
                } footer: {
                    Text(Engine.claude(model, effort).destination).font(.callout).foregroundStyle(.secondary)
                }
            } else {
                ServerSection(provider).id(provider)
            }
            Section {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { mode in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.label)
                            Text(mode.summary).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            } header: {
                Text("Mode")
            } footer: {
                Text("Le raccourci clavier applique ce mode. Le clic droit propose les deux.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct EffortPicker: View {
    @Binding var effort: Effort
    let choices: [Effort]

    var body: some View {
        Picker(selection: $effort) {
            ForEach(choices, id: \.self) { Text($0.label) }
        } label: {
            Text("Effort")
            Text("Plus d'effort, plus de réflexion et d'attente")
        }
        .pickerStyle(.segmented)
    }
}

struct ServerSection: View {
    let provider: Provider
    @AppStorage private var address: String
    @AppStorage private var model: String
    @AppStorage private var effort: Effort
    @StateObject private var hasKey: Box<Bool>
    @StateObject private var key = Box("")
    @StateObject private var models = Box<[String]>([])
    @StateObject private var status = Box("")
    @StateObject private var trial = Box("Corrige une phrase pour vérifier les réglages")
    @StateObject private var trying = Box(false)

    init(_ provider: Provider) {
        self.provider = provider
        _address = AppStorage(wrappedValue: provider.address, provider.rawValue + "Address")
        _model = AppStorage(wrappedValue: "", provider.rawValue + "Model")
        _effort = AppStorage(wrappedValue: provider.effort, provider.rawValue + "Effort")
        _hasKey = StateObject(wrappedValue: Box(provider.usesKey && Keychain.hasKey(for: provider)))
    }

    var body: some View {
        Section {
            if provider.hasOwnAddress {
                TextField("Adresse", text: $address, prompt: Text(verbatim: "http://localhost:8080/v1"))
            }
            if provider.usesKey {
                LabeledContent("Clé API") {
                    if hasKey.value {
                        Text("Dans le trousseau")
                        Button("Retirer") { save(nil) }
                    } else {
                        SecureField("Clé API", text: $key.value, prompt: Text("Colle ta clé")).labelsHidden()
                        Button("Enregistrer") { save(key.value) }.disabled(key.value.isEmpty)
                    }
                }
            }
            LabeledContent {
                TextField("Modèle", text: $model, prompt: Text("Nom du modèle")).labelsHidden()
                Menu("Choisir") {
                    ForEach(models.value, id: \.self) { name in Button(name) { model = name } }
                }
                .fixedSize()
                .disabled(models.value.isEmpty)
            } label: {
                Text("Modèle")
                Text(status.value)
            }
            // On one row only: a modifier on the section would run once per row.
            .task(id: "\(address) \(hasKey.value)") {
                // The address changes at every key typed.
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { await loadModels() }
            }
            EffortPicker(effort: $effort, choices: Effort.allCases)
            LabeledContent {
                Button("Essayer") { Task { await test() } }.disabled(trying.value || model.isEmpty)
            } label: {
                Text("Essai")
                Text(trial.value)
            }
        } header: {
            Text("Modèle")
        } footer: {
            Text(Settings.server(provider).destination).font(.callout).foregroundStyle(.secondary)
        }
    }

    func save(_ value: String?) {
        do {
            try Keychain.save(value?.trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
        } catch {
            status.value = error.localizedDescription
        }
        key.value = ""
        hasKey.value = Keychain.hasKey(for: provider)
    }

    func loadModels() async {
        models.value = []
        guard !address.isEmpty else { return status.value = "Indique l'adresse du serveur" }
        guard hasKey.value || !provider.usesKey || provider == .custom else { return status.value = "Enregistre ta clé pour voir la liste" }
        do {
            models.value = try await Settings.server(provider).models()
            status.value = models.value.count == 1 ? "1 modèle disponible" : "\(models.value.count) modèles disponibles"
        } catch is CancellationError {
        } catch {
            status.value = error.localizedDescription
        }
    }

    func test() async {
        trying.value = true
        trial.value = "En cours…"
        let start = Date.now
        do {
            let result = try await Settings.server(provider).generate(["Je vous envoi les document demain matin."], .proofread)
            trial.value = "« \(result[0]) » en \(Date.now.timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))) s"
        } catch {
            trial.value = error.localizedDescription
        }
        trying.value = false
    }
}

struct AutomaticPane: View {
    @ObservedObject var app: App
    @AppStorage("autoDelay") private var delay = 2.0
    @AppStorage("autoNotice") private var notice = 3

    var candidates: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier.map { !app.autoApps.contains($0) } ?? false }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    func name(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { FileManager.default.displayName(atPath: $0.path) } ?? id
    }

    var body: some View {
        Form {
            Section {
                ForEach(app.autoApps, id: \.self) { id in
                    LabeledContent(name(id)) {
                        Button("Retirer") { app.autoApps.removeAll { $0 == id } }
                    }
                }
                Menu("Ajouter un programme ouvert") {
                    ForEach(candidates, id: \.processIdentifier) { candidate in
                        Button(candidate.localizedName ?? "") { app.autoApps.append(candidate.bundleIdentifier!) }
                    }
                }
            } header: {
                Text("Programmes")
            } footer: {
                Text("Dans ces programmes, les fautes sont corrigées sur place quand tu arrêtes d'écrire, sans reformuler. Une carte montre les changements juste avant ; Échap les annule. À chaque pause, les lignes nouvelles ou modifiées sont envoyées au modèle choisi dans Correction.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Déclenchement") {
                Picker("Après une pause de", selection: $delay) {
                    ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { Text("\(Int($0)) s") }
                }
                Picker("Prévenir avant de corriger pendant", selection: $notice) {
                    ForEach([1, 2, 3, 5, 8], id: \.self) { Text("\($0) s") }
                }
            }
        }
    }
}

struct ShortcutsPane: View {
    @ObservedObject var app: App

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button {
                        if app.recording { app.stopRecording() } else { app.startRecording() }
                    } label: {
                        Text(app.recording ? "Tape le raccourci…" : app.hotKey.label).frame(minWidth: 130)
                    }
                    .buttonStyle(.bordered)
                    .tint(app.recording ? .accentColor : nil)
                } label: {
                    Text("Corriger le champ actif")
                    if let problem = app.recordingProblem {
                        Text(problem).foregroundStyle(.red)
                    } else {
                        Text("La sélection, ou tout le champ s'il n'y en a pas")
                    }
                }
            } header: {
                Text("Raccourci clavier")
            } footer: {
                Text("Clique, puis tape la combinaison : elle doit contenir ⌘, ⌃ ou ⌥, et Échap annule. Les touches de gauche et de droite sont distinguées.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Reformule : corriger et reformuler", value: "Services")
                LabeledContent("Reformule : corriger seulement", value: "Services")
            } header: {
                Text("Clic droit")
            } footer: {
                Text("Sur une sélection, dans le sous-menu Services. Pour les activer ou leur donner un raccourci : Réglages Système > Clavier > Raccourcis clavier > Services > Texte.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct AboutPane: View {
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Tile(symbol: "pencil.and.scribble", color: .indigo, size: 64)
                    Text("Reformule").font(.title2.bold()).padding(.top, 4)
                    Text("Version \(version)").foregroundStyle(.secondary)
                    Text("Corrige et reformule le texte de n'importe quelle app, sans perdre la mise en forme.")
                        .multilineTextAlignment(.center).padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section("Confidentialité") {
                Text(Settings.engine.destination)
            }
            Section {
                Link("Code source", destination: URL(string: "https://github.com/mickadoua/reformule")!)
                LabeledContent("Licence", value: "Apache-2.0")
            }
        }
    }
}
