import Foundation
import Security

enum Provider: String, CaseIterable {
    case claude, ollama, lmstudio, openai, mistral, gemini, openrouter, custom

    var label: String {
        switch self {
        case .claude: "Claude Code"
        case .ollama: "Ollama (sur ce Mac)"
        case .lmstudio: "LM Studio (sur ce Mac)"
        case .openai: "OpenAI"
        case .mistral: "Mistral"
        case .gemini: "Google Gemini"
        case .openrouter: "OpenRouter"
        case .custom: "Autre serveur compatible OpenAI"
        }
    }

    var name: String {
        switch self {
        case .ollama: "Ollama"
        case .lmstudio: "LM Studio"
        case .custom: "Le serveur"
        default: label
        }
    }

    // Every provider except Claude Code is called through the same OpenAI-compatible API.
    var address: String {
        switch self {
        case .claude, .custom: ""
        case .ollama: "http://localhost:11434/v1"
        case .lmstudio: "http://localhost:1234/v1"
        case .openai: "https://api.openai.com/v1"
        case .mistral: "https://api.mistral.ai/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openrouter: "https://openrouter.ai/api/v1"
        }
    }

    var hasOwnAddress: Bool { [.ollama, .lmstudio, .custom].contains(self) }
    var usesKey: Bool { ![.claude, .ollama, .lmstudio].contains(self) }
    // Recent Gemini models cannot stop thinking.
    var effort: Effort { self == .gemini ? .low : .off }
}

enum Keychain {
    static func query(_ provider: Provider, _ extra: [CFString: Any] = [:]) -> CFDictionary {
        extra.merging([kSecClass: kSecClassGenericPassword, kSecAttrService: "io.github.mickadoua.reformule", kSecAttrAccount: provider.rawValue]) { $1 } as CFDictionary
    }

    static func hasKey(for provider: Provider) -> Bool { SecItemCopyMatching(query(provider), nil) == errSecSuccess }

    static func key(for provider: Provider) -> String? {
        var value: CFTypeRef?
        SecItemCopyMatching(query(provider, [kSecReturnData: true]), &value)
        return (value as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    static func save(_ key: String?, for provider: Provider) throws {
        SecItemDelete(query(provider))
        guard let key else { return }
        let status = SecItemAdd(query(provider, [kSecValueData: Data(key.utf8)]), nil)
        guard status == errSecSuccess else { throw Failure(SecCopyErrorMessageString(status, nil) as String? ?? "Trousseau : erreur \(status)") }
    }
}

struct Server {
    let provider: Provider
    let address: String
    let model: String
    let effort: Effort

    var host: String { URL(string: address)?.host() ?? address }
    var isLocal: Bool { ["localhost", "127.0.0.1", "::1"].contains(host) }

    var destination: String {
        if address.isEmpty { return "Aucun serveur choisi." }
        guard isLocal else { return "Le texte est envoyé à \(host)." }
        if provider == .custom { return "Le texte est envoyé au serveur ouvert sur ce Mac." }
        // Ollama runs these models on its own servers, behind the local address.
        if provider == .ollama, model.hasSuffix("cloud") { return "Modèle en ligne d'Ollama : le texte est envoyé à ollama.com." }
        return "Le texte est envoyé à \(provider.name), sur ce Mac."
    }

    func send(_ path: String, _ body: [String: Any]? = nil) async throws -> (status: Int, json: [String: Any]) {
        let base = address.hasSuffix("/") ? String(address.dropLast()) : address
        guard let url = URL(string: base + path), ["http", "https"].contains(url.scheme), url.host() != nil else { throw Failure("Adresse invalide : \(address)") }
        var request = URLRequest(url: url, timeoutInterval: 120)
        if provider.usesKey {
            if let key = Keychain.key(for: provider) {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            } else if provider != .custom {
                throw Failure("Clé API \(provider.name) absente : à coller dans Réglages > Correction")
            }
        }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let object = try? JSONSerialization.jsonObject(with: data)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, object as? [String: Any] ?? (object as? [[String: Any]])?.first ?? [:])
        } catch {
            try Task.checkCancellation()
            switch (error as? URLError)?.code {
            case .cannotConnectToHost?: throw Failure("\(provider.name) ne répond pas sur \(address)")
            case .timedOut?: throw Failure("\(provider.name) n'a pas répondu en 2 minutes")
            default: throw Failure("\(provider.name) : \(error.localizedDescription)")
            }
        }
    }

    func problem(_ reply: (status: Int, json: [String: Any])) -> String {
        let error = reply.json["error"]
        let message = (error as? [String: Any])?["message"] ?? error ?? reply.json["message"] ?? reply.json["detail"]
        return "\(provider.name) : \((message as? String ?? "erreur \(reply.status)").prefix(200))"
    }

    func models() async throws -> [String] {
        let reply = try await send("/models")
        guard reply.status == 200, let list = reply.json["data"] as? [[String: Any]] else { throw Failure(problem(reply)) }
        // Gemini lists "models/gemini-…" but expects the bare name.
        let names = list.compactMap { $0["id"] as? String }.map { $0.replacing(#/^models\//#, with: "") }
        return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func generate(_ blocks: [String], _ mode: Mode) async throws -> [String] {
        guard !model.isEmpty else { throw Failure("Aucun modèle choisi pour \(provider.name) : Réglages > Correction") }
        var results: [String] = []
        for batch in batches(blocks) { results += try await correct(batch, mode) }
        return results
    }

    // Numbered keys instead of an array: the schema then forces small models to return every block, once and in order.
    func correct(_ blocks: [String], _ mode: Mode) async throws -> [String] {
        let keys = blocks.indices.map { String(format: "%03d", $0 + 1) }
        let input = try JSONSerialization.data(withJSONObject: Dictionary(uniqueKeysWithValues: zip(keys, blocks)), options: [.sortedKeys, .withoutEscapingSlashes])
        let schema: [String: Any] = ["type": "object", "properties": Dictionary(uniqueKeysWithValues: keys.map { ($0, ["type": "string"]) }),
                                     "required": keys, "additionalProperties": false]
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": instructions(mode, format: "Le message est un objet JSON de blocs numérotés : renvoie seulement un objet JSON avec les mêmes numéros, chaque bloc traité séparément.")],
                ["role": "user", "content": String(decoding: input, as: UTF8.self)],
            ],
            "reasoning_effort": effort.rawValue,
            "response_format": ["type": "json_schema", "json_schema": ["name": "blocs", "strict": true, "schema": schema]],
        ]
        var reply = try await send("/chat/completions", body)
        // Servers and models that do not know an option refuse the whole request: it is sent again without that option.
        while [400, 422].contains(reply.status) {
            let options = problem(reply).contains(#/reasoning|think/#) ? ["reasoning_effort", "response_format"] : ["response_format", "reasoning_effort"]
            guard let refused = options.first(where: { body[$0] != nil }) else { break }
            body[refused] = nil
            reply = try await send("/chat/completions", body)
        }
        guard reply.status == 200 else { throw Failure(problem(reply)) }
        let content = ((reply.json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"]
        let text = content as? String ?? (content as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
        guard let results = numberedBlocks(text, blocks.count) else { throw Failure("Réponse inutilisable de \(model)") }
        // Small Mistral models put their corrections in bold, whatever the instructions say.
        return zip(blocks, results).map { block, result in block.contains("*") ? result : result.replacing("*", with: "") }
    }
}

// Long texts are split because local servers silently cut what exceeds their context, often 4,096 tokens.
func batches(_ blocks: [String]) -> [[String]] {
    blocks.reduce(into: [[String]]()) { batches, block in
        if let last = batches.last, last.count < 50, last.reduce(block.count, { $0 + $1.count }) <= 4000 {
            batches[batches.count - 1].append(block)
        } else {
            batches.append([block])
        }
    }
}

// Models that ignore the schema may think aloud first or wrap the JSON in a code fence.
func numberedBlocks(_ text: String, _ count: Int) -> [String]? {
    let answer = text.components(separatedBy: "</think>").last ?? text
    guard let start = answer.firstIndex(of: "{"), let end = answer.lastIndex(of: "}"), start < end,
          let object = try? JSONSerialization.jsonObject(with: Data(answer[start...end].utf8)) as? [String: String] else { return nil }
    let numbered = Dictionary(object.compactMap { key, value in Int(key).map { ($0, value) } }) { $1 }
    let blocks = (1...count).compactMap { numbered[$0] }
    return blocks.count == count ? blocks : nil
}
