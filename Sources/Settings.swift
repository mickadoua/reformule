import Foundation

enum Model: String, CaseIterable {
    case fable, opus, sonnet, haiku

    var label: String {
        switch self {
        case .fable: "Fable (le plus fin, ~10 s)"
        case .opus: "Opus"
        case .sonnet: "Sonnet"
        case .haiku: "Haiku"
        }
    }
}

enum Effort: String, CaseIterable {
    case off = "none", low, medium, high

    // Claude Code has no level without thinking.
    static let claude: [Effort] = [.low, .medium, .high]

    var label: String {
        switch self {
        case .off: "Aucun"
        case .low: "Faible"
        case .medium: "Moyen"
        case .high: "Élevé"
        }
    }
}

enum Mode: String, CaseIterable {
    case rewrite, proofread

    var label: String { self == .rewrite ? "Corriger et reformuler" : "Corriger seulement" }

    var summary: String {
        self == .rewrite ? "Orthographe, grammaire, ponctuation et tournures plus naturelles" : "Orthographe, grammaire et ponctuation, en changeant le moins de mots possible"
    }

    var task: String {
        switch self {
        case .rewrite: "Tu corriges et reformules des textes : orthographe, grammaire, accords, ponctuation, tournures plus claires et naturelles."
        case .proofread: "Tu corriges des textes : orthographe, grammaire, accords, ponctuation. Ne reformule pas : change le moins de mots possible."
        }
    }
}

enum Engine {
    case claude(Model, Effort)
    case server(Server)

    var destination: String {
        switch self {
        case .claude: "Le texte est envoyé à Anthropic par Claude Code, avec le compte connecté, et décompté sur son abonnement ou sa facturation."
        case .server(let server): server.destination
        }
    }
}

struct Options {
    let engine: Engine
    let mode: Mode
}

@MainActor enum Settings {
    static let defaults = UserDefaults.standard

    static var provider: Provider {
        get { defaults.string(forKey: "provider").flatMap(Provider.init) ?? .claude }
        set { defaults.set(newValue.rawValue, forKey: "provider") }
    }

    static func server(_ provider: Provider) -> Server {
        let text = { (key: String) in defaults.string(forKey: provider.rawValue + key)?.trimmingCharacters(in: .whitespaces) ?? "" }
        let address = text("Address")
        return Server(provider: provider, address: address.isEmpty ? provider.address : address, model: text("Model"), effort: Effort(rawValue: text("Effort")) ?? provider.effort)
    }

    static var engine: Engine { provider == .claude ? .claude(model, effort) : .server(server(provider)) }

    static var model: Model {
        get { defaults.string(forKey: "model").flatMap(Model.init) ?? .opus }
        set { defaults.set(newValue.rawValue, forKey: "model") }
    }

    static var effort: Effort {
        get { defaults.string(forKey: "effort").flatMap(Effort.init) ?? .low }
        set { defaults.set(newValue.rawValue, forKey: "effort") }
    }

    static var mode: Mode {
        get { defaults.string(forKey: "mode").flatMap(Mode.init) ?? .rewrite }
        set { defaults.set(newValue.rawValue, forKey: "mode") }
    }

    static var hotKey: HotKey {
        get { defaults.data(forKey: "hotKey").flatMap { try? JSONDecoder().decode(HotKey.self, from: $0) } ?? .default }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "hotKey") }
    }

    static var autoApps: [String] {
        get { defaults.stringArray(forKey: "autoApps") ?? [] }
        set { defaults.set(newValue, forKey: "autoApps") }
    }

    static var autoDelay: Double {
        get { defaults.object(forKey: "autoDelay") as? Double ?? 2 }
        set { defaults.set(newValue, forKey: "autoDelay") }
    }

    static var autoNotice: Int {
        get { defaults.object(forKey: "autoNotice") as? Int ?? 3 }
        set { defaults.set(newValue, forKey: "autoNotice") }
    }

    static var options: Options { Options(engine: engine, mode: mode) }
}
