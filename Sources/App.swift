import AppKit
import Carbon.HIToolbox
import SwiftUI

final class ActionItem: NSMenuItem {
    let handler: () -> Void

    init(_ title: String, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc func fire() { handler() }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    var statusItem: NSStatusItem!
    let hud = Hud()
    let card = SuggestionCard()
    @Published var hotKey = Settings.hotKey
    @Published var status = "Prêt"
    @Published var recording = false
    @Published var recordingProblem: String?
    var recorder: Any?
    @Published var autoApps = Settings.autoApps { didSet { Settings.autoApps = autoApps } }
    var busy = false
    var keystrokes = 0
    var autoRunning = false
    var announcing = false
    var autoTask: Task<Void, Never>?
    var runTask: Task<Void, Never>?
    var checkedLines = Set<String>()
    var serviceResult: Result<Int, any Error>?

    lazy var settingsWindow: NSWindow = {
        let controller = NSHostingController(rootView: SettingsView(app: self))
        controller.sceneBridgingOptions = [.title, .toolbars]
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 720, height: 500))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = icon(busy: false)
        NSApp.servicesProvider = self
        card.onCancel = { [unowned self] in runTask?.cancel() }
        NSUpdateDynamicServices()
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if !installKeyTap() {
            status = "En attente de l'autorisation Accessibilité"
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { timer in
                guard installKeyTap() else { return }
                timer.invalidate()
                Task { @MainActor in app.report("Prêt", beep: false) }
            }
        }
        buildMenu()
    }

    // A full menu bar hides the icon behind the notch, so opening the app again shows its settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationDidResignActive(_ notification: Notification) { stopRecording() }

    func windowWillClose(_ notification: Notification) { stopRecording() }

    func showSettings() {
        NSApp.activate()
        settingsWindow.makeKeyAndOrderFront(nil)
    }

    func icon(busy: Bool) -> NSImage? {
        NSImage(systemSymbolName: busy ? "ellipsis.circle" : "pencil.and.scribble", accessibilityDescription: "Reformule")
    }

    func buildMenu() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(ActionItem("Réglages…", key: ",") { self.showSettings() })
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quitter Reformule", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    func report(_ message: String, beep: Bool = true) {
        status = message
        if beep { NSSound.beep() }
        buildMenu()
    }

    // Recording reads keys from the settings window, so it works before Accessibility is granted.
    func startRecording() {
        recordingProblem = nil
        recording = true
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let cgEvent = event.cgEvent {
                let key = HotKey(cgEvent)
                MainActor.assumeIsolated { self.record(key) }
            }
            return nil
        }
    }

    func record(_ key: HotKey) {
        if key.keyCode == Int64(kVK_Escape) {
            stopRecording()
        } else if let problem = key.problem {
            recordingProblem = problem
        } else {
            hotKey = key
            Settings.hotKey = key
            stopRecording()
        }
    }

    func stopRecording() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        recording = false
        recordingProblem = nil
    }

    func handle(_ event: CGEvent) -> Bool {
        if card.isOpen, !announcing {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if card.isReady, code == Int64(kVK_Return) || code == Int64(kVK_ANSI_KeypadEnter), event.flags.isDisjoint(with: HotKey.modifierMask) {
                card.resolve(true)
                return true
            }
            card.dismiss()
            return code == Int64(kVK_Escape) || hotKey.matches(event)
        }
        if announcing, event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) {
            card.resolve(false)
            return true
        }
        guard !recording, hotKey.matches(event) else {
            keystrokes += 1
            scheduleAuto()
            return false
        }
        autoTask?.cancel()
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0, !busy || autoRunning { runTask = Task { await run() } }
        return true
    }

    func run() async {
        if autoRunning {
            keystrokes += 1
            while autoRunning { try? await Task.sleep(for: .milliseconds(20)) }
        }
        guard !busy else { return }
        guard AXIsProcessTrusted() else { return report("Autoriser Reformule dans Réglages > Confidentialité et sécurité > Accessibilité") }
        busy = true
        statusItem.button?.image = icon(busy: true)
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in item.types.compactMap { type in item.data(forType: type).map { (type, $0) } } }
        let restore = {
            pasteboard.clearContents()
            pasteboard.writeObjects(saved.map { entries in
                let item = NSPasteboardItem()
                for (type, data) in entries { item.setData(data, forType: type) }
                return item
            })
        }
        let target = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var outcome = "Corrigé"
        var problem: String?
        do {
            try await waitForModifiersRelease()
            if let target = try await editableTarget() {
                outcome = try await correctInPlace(target)
                card.close()
                report(outcome, beep: false)
                statusItem.button?.image = icon(busy: false)
                busy = false
                return
            }
            var count = pasteboard.changeCount
            try press("c")
            let hadSelection = try await copied(pasteboard, since: count, within: 15)
            if !hadSelection {
                try press("a")
                try await Task.sleep(for: .milliseconds(80))
                count = pasteboard.changeCount
                try press("c")
                guard try await copied(pasteboard, since: count, within: 50) else { throw Failure("Rien n'a été copié") }
            }
            card.show(at: selectionAnchor())
            let correction = try await correct(pasteboard, Settings.options)
            restore()
            if card.cancelled {
                outcome = "Annulé"
            } else if correction.before == correction.after {
                outcome = "Rien à corriger"
                hud.show(outcome, busy: false)
                hud.hide(after: .seconds(1.5))
            } else {
                let (text, changes) = diff(correction.before, correction.after)
                if await card.ask(text, changes: changes, note: keptBlocks(correction.failures)) {
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target else { throw Failure("App changée : rien n'a été collé") }
                    write(correction.item, to: pasteboard)
                    try press("v")
                    // Electron apps read the pasteboard asynchronously after ⌘V.
                    try await Task.sleep(for: .milliseconds(600))
                } else {
                    outcome = "Ignoré"
                }
            }
        } catch {
            if card.cancelled, error is CancellationError { outcome = "Annulé" } else { problem = error.localizedDescription }
        }
        card.close()
        restore()
        if let problem { finish(problem) } else { report(outcome, beep: false) }
        statusItem.button?.image = icon(busy: false)
        busy = false
    }

    func editableTarget() async throws -> Target? {
        guard let app = NSWorkspace.shared.frontmostApplication, let field = Field.focused(in: app) else { return nil }
        let text = field.read()
        var scope = NSRange(location: 0, length: text.value.utf16.count)
        if let selection = field.selection, selection.length > 0 {
            guard let range = text.range(ofSelection: field.selectedText) else { return nil }
            scope = range
        }
        let lines = text.lines.filter { NSIntersectionRange($0, scope).length > 0 }
        guard !lines.isEmpty, try await field.supportsEditing(text) else {
            return nil
        }
        return Target(field: field, text: text, scope: scope, lines: lines)
    }

    func correctInPlace(_ target: Target) async throws -> String {
        card.show(at: selectionAnchor())
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var doc = target.text.document(target.lines)
        let failures = try await rewriteBlocks(&doc, Settings.options)
        if card.cancelled { return "Annulé" }
        let (found, skipped) = target.text.edits(target.lines, doc)
        let edits = found.filter { NSIntersectionRange($0.range, target.scope).length == $0.range.length }
        guard !edits.isEmpty else {
            hud.show("Rien à corriger", busy: false)
            hud.hide(after: .seconds(1.5))
            return "Rien à corriger"
        }
        let (text, changes) = diff(readable(target.text.value), readable(target.text.applying(edits)))
        guard await card.ask(text, changes: changes, note: keptBlocks(failures + skipped)) else { return "Ignoré" }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { throw Failure("App changée : rien n'a été modifié") }
        let count = keystrokes
        try await target.field.apply(edits, to: target.text) { self.keystrokes != count }
        return "Corrigé"
    }

    func scheduleAuto() {
        autoTask?.cancel()
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, autoApps.contains(id) else { return }
        autoTask = Task {
            try? await Task.sleep(for: .seconds(Settings.autoDelay))
            guard !Task.isCancelled else { return }
            await runAuto(in: id)
        }
    }

    func runAuto(in id: String) async {
        guard !busy else { return scheduleAuto() }
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == id,
              let field = Field.focused(in: app), field.isTextArea, field.selection?.length == 0 else { return }
        let text = field.read()
        let lines = text.lines.filter { !checkedLines.contains(text.text($0)) && text.text($0).contains(where: \.isLetter) }
        guard !lines.isEmpty, lines.reduce(0, { $0 + $1.length }) <= 4000 else { return }
        busy = true
        autoRunning = true
        statusItem.button?.image = icon(busy: true)
        defer {
            statusItem.button?.image = icon(busy: false)
            autoRunning = false
            busy = false
        }
        let count = keystrokes
        let interrupted = { self.keystrokes != count || NSWorkspace.shared.frontmostApplication?.bundleIdentifier != id }
        do {
            var doc = text.document(lines)
            _ = try await rewriteBlocks(&doc, Options(model: Settings.model, effort: Settings.effort, mode: .proofread))
            guard !interrupted(), field.value == text.value else { return }
            let edits = text.edits(lines, doc).edits
            guard !edits.isEmpty else {
                checkedLines.formUnion(lines.map(text.text))
                return
            }
            guard try await announce(text.excerpt(edits)) else {
                checkedLines.formUnion(lines.map(text.text))
                return report("Correction automatique annulée", beep: false)
            }
            guard !interrupted(), field.value == text.value, Field.focused(in: app).map({ CFEqual($0.element, field.element) }) ?? false else {
                return
            }
            // Both versions are remembered, so undoing a correction does not bring it back.
            defer { if !interrupted() { checkedLines.formUnion(lines.map(text.text)) } }
            try await field.apply(edits, to: text, interrupted: interrupted)
            let corrected = FieldText(text.applying(edits), runs: [])
            checkedLines.formUnion(corrected.lines.map(corrected.text))
            report(edits.count == 1 ? "1 correction automatique" : "\(edits.count) corrections automatiques", beep: false)
        } catch is CancellationError {
        } catch {
            report(error.localizedDescription, beep: false)
        }
    }

    func announce(_ excerpt: (before: String, after: String)) async throws -> Bool {
        let (text, changes) = diff(excerpt.before, excerpt.after)
        card.show(at: selectionAnchor())
        announcing = true
        defer {
            announcing = false
            card.close()
        }
        card.model.countdown = Settings.autoNotice
        card.present(text, changes: changes, note: nil)
        for remaining in stride(from: Settings.autoNotice, to: 0, by: -1) {
            card.model.countdown = remaining
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(50))
                if let choice = card.choice { return choice }
                if card.cancelled { throw CancellationError() }
            }
        }
        return true
    }

    func keptBlocks(_ failures: Int) -> String? {
        failures > 0 ? "\(failures) bloc(s) laissé(s) tel quel : mise en forme non respectée" : nil
    }

    func finish(_ problem: String?) {
        report(problem ?? "Corrigé", beep: problem != nil)
        if let problem {
            hud.show(problem, busy: false)
            hud.hide(after: .seconds(2.5))
        } else {
            hud.hide()
        }
    }

    @objc func rewrite(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        serve(pasteboard, .rewrite, error)
    }

    @objc func proofread(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        serve(pasteboard, .proofread, error)
    }

    // A service must fill the pasteboard before returning, so the main run loop is spun until Claude answers.
    func serve(_ pasteboard: NSPasteboard, _ mode: Mode, _ error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard !busy else {
            error.pointee = "Une correction est déjà en cours"
            return
        }
        busy = true
        hud.show("Reformulation…", busy: true)
        let options = Options(model: Settings.model, effort: Settings.effort, mode: mode)
        serviceResult = nil
        Task {
            do {
                let correction = try await correct(pasteboard, options)
                write(correction.item, to: pasteboard)
                serviceResult = .success(correction.failures)
            } catch {
                serviceResult = .failure(error)
            }
        }
        while serviceResult == nil { RunLoop.current.run(mode: .default, before: .now + 0.05) }
        switch serviceResult {
        case .success(let failures):
            finish(keptBlocks(failures))
        case .failure(let failure):
            error.pointee = failure.localizedDescription as NSString
            finish(failure.localizedDescription)
        case nil:
            break
        }
        busy = false
    }
}
