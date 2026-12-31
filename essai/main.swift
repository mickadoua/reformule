import AppKit
import SwiftUI

@MainActor var app: App!

func check(_ name: String, _ ok: Bool, _ detail: String = "") { print(ok ? "OK   \(name)" : "FAIL \(name) \(detail)") }
func local(_ path: String, _ model: String = "m", _ provider: Provider = .custom) -> Server { Server(provider: provider, address: "http://127.0.0.1:9911/\(path)/v1", model: model, effort: .off) }
func outcome<T>(_ body: () async throws -> T) async -> String { do { return "\(try await body())" } catch { return "ERR[\(type(of: error))] \(error.localizedDescription)" } }

@MainActor func unit() async {
    check("lot unique", batches(["a", "b"]) == [["a", "b"]])
    check("lots par taille", batches([String(repeating: "x", count: 3000), String(repeating: "y", count: 2000), "z"]).map(\.count) == [1, 2])
    check("lots par nombre", batches(Array(repeating: "a", count: 120)).map(\.count) == [50, 50, 20])
    check("bloc géant seul", batches([String(repeating: "x", count: 9000), "z"]).map(\.count) == [1, 1])
    check("json nu", numberedBlocks(#"{"001":"a","002":"b"}"#, 2) == ["a", "b"])
    check("pensée et clôture", numberedBlocks("<think>{hum}</think>\n```json\n{\"1\":\"a\",\"2\":\"b\"}\n```", 2) == ["a", "b"])
    check("bloc manquant", numberedBlocks(#"{"001":"a"}"#, 2) == nil)
    check("texte libre", numberedBlocks("Bonjour", 1) == nil)
    let blocks = (1...12).map { "ligne \($0)" }
    for path in ["ok", "sans-schema", "sans-effort", "sans-rien", "morceaux"] {
        let result = await outcome { try await local(path).generate(blocks, .proofread) }
        check(path, result == "\(blocks.map { $0.uppercased() })", result)
    }
    for path in ["refus", "vide", "html"] { print("     \(path):", await outcome { try await local(path).generate(["a"], .proofread) }) }
    print("     sans modèle:", await outcome { try await local("ok", "").generate(["a"], .proofread) })
    print("     éteint:", await outcome { try await Server(provider: .lmstudio, address: Provider.lmstudio.address, model: "m", effort: .off).generate(["a"], .proofread) })
    print("     adresse sans schéma:", await outcome { try await Server(provider: .custom, address: "localhost:9911/v1", model: "m", effort: .off).generate(["a"], .proofread) })
    print("     modèles:", await outcome { try await local("ok").models() })
    let start = Date.now
    let task = Task { await outcome { try await local("lent").generate(["a"], .proofread) } }
    try? await Task.sleep(for: .milliseconds(300))
    task.cancel()
    let cancelled = await task.value
    check("annulation", cancelled.contains("CancellationError") && Date.now.timeIntervalSince(start) < 1.5, cancelled)
    for provider in [Provider.openai, .mistral, .gemini, .openrouter] {
        let server = Server(provider: provider, address: provider.address, model: "gpt-test", effort: .off)
        try? Keychain.save(nil, for: provider)
        print("     \(provider) sans clé:", await outcome { try await server.generate(["a"], .proofread) })
        print("     \(provider) enregistre:", await outcome { try Keychain.save("cle-bidon-é", for: provider) })
        check("\(provider) trousseau", Keychain.hasKey(for: provider) && Keychain.key(for: provider) == "cle-bidon-é")
        try? Keychain.save("cle-bidon", for: provider)
        print("     \(provider) clé fausse:", await outcome { try await server.generate(["a"], .proofread) })
        print("     \(provider) liste:", await outcome { "\(try await server.models().prefix(5))" })
        try? Keychain.save(nil, for: provider)
        check("\(provider) retirée", !Keychain.hasKey(for: provider))
    }
}

@MainActor func tables(_ view: NSView) -> [NSTableView] { (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables) }

@MainActor func find(_ element: Any, _ label: String) -> NSAccessibilityProtocol? {
    guard let element = element as? NSAccessibilityProtocol else { return nil }
    if element.accessibilityLabel() == label || element.accessibilityTitle() == label, element.accessibilityRole() == .button { return element }
    for child in element.accessibilityChildren() ?? [] { if let found = find(child, label) { return found } }
    return nil
}

@MainActor func shot(_ provider: String, _ row: Int, _ path: String) async {
    UserDefaults.standard.set(provider, forKey: "provider")
    app = App()
    NSApplication.shared.setActivationPolicy(.regular)
    let window = app.settingsWindow
    window.setContentSize(NSSize(width: 720, height: 640))
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    try? await Task.sleep(for: .seconds(1))
    tables(window.contentView!).first?.selectRowIndexes([row], byExtendingSelection: false)
    try? await Task.sleep(for: .seconds(4))
    if provider == "ollama" {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 654, y: 640 - 307), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(event, atStart: false) }
        }
        try? await Task.sleep(for: .seconds(20))
    }
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", path]
    try? capture.run()
    capture.waitUntilExit()
    print("capture", provider, capture.terminationStatus)
    if let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-vue.png")))
    }
}

setvbuf(stdout, nil, _IONBF, 0)
Task { @MainActor in
    let arguments = CommandLine.arguments
    if arguments[1] == "unit" { await unit() } else { await shot(arguments[2], Int(arguments[3])!, arguments[4]) }
    exit(0)
}
NSApplication.shared.run()
