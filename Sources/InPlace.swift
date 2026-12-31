import AppKit
import Carbon.HIToolbox

struct Edit: Equatable {
    var range: NSRange
    var old: String
    var new: String
}

struct Target {
    let field: Field
    let text: FieldText
    let scope: NSRange
    let lines: [NSRange]
}

struct FieldText {
    let value: String
    var leaves: [NSRange] = []
    var protected: [NSRange] = []

    init(_ value: String, runs: [(text: String, locked: Bool)]) {
        self.value = value
        let string = value as NSString
        var cursor = 0
        for run in runs {
            for part in run.text.split(separator: "\n") {
                let range = string.range(of: String(part), range: NSRange(location: cursor, length: string.length - cursor))
                guard range.location != NSNotFound else { continue }
                leaves.append(range)
                if run.locked || part.hasPrefix("@") || part.hasPrefix("#") { protected.append(range) }
                cursor = NSMaxRange(range)
            }
        }
        if leaves.isEmpty { leaves = lines }
        let pattern = #"https?://\S+|\S+@\S+|(?<!\S)[@#]\S+|`[^`]*`|:[a-z0-9_+-]+:|[\x{E000}-\x{F8FF}\x{FFFC}]"#
        let matches = try! NSRegularExpression(pattern: pattern).matches(in: value, range: NSRange(location: 0, length: string.length))
        for match in matches where !protected.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { protected.append(match.range) }
        protected.sort { $0.location < $1.location }
    }

    var lines: [NSRange] {
        var lines: [NSRange] = []
        let string = value as NSString
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byLines, .substringNotRequired]) { _, range, _, _ in
            if range.length > 0 { lines.append(range) }
        }
        return lines
    }

    func text(_ range: NSRange) -> String { (value as NSString).substring(with: range) }

    func document(_ lines: [NSRange]) -> Document {
        var doc = Document()
        for line in lines {
            var text = "", cursor = line.location
            for range in protected where NSIntersectionRange(range, line).length == range.length {
                text += self.text(NSRange(location: cursor, length: range.location - cursor))
                text += doc.protect(.literal(self.text(range)))
                cursor = NSMaxRange(range)
            }
            text += self.text(NSRange(location: cursor, length: NSMaxRange(line) - cursor))
            doc.blocks.append(Block(kind: .line(prefix: ""), text: text))
        }
        return doc
    }

    // A line is corrected entirely or left alone: half of its changes could duplicate a moved mention or link.
    func edits(_ lines: [NSRange], _ corrected: Document) -> (edits: [Edit], skipped: Int) {
        var edits: [Edit] = [], skipped = 0
        for (line, (original, block)) in zip(lines, zip(document(lines).blocks, corrected.blocks)) {
            var single = corrected
            single.blocks = [block]
            let changes = wordEdits(text(line), plainText(single), at: line.location, editable: isEditable)
            let sameOrder = tokens(original.text) == tokens(block.text)
            if sameOrder, changes.allSatisfy({ isEditable($0.range) && !$0.new.isEmpty && !$0.new.contains(where: \.isNewline) }) {
                edits += changes
            } else {
                skipped += 1
            }
        }
        return (edits, skipped)
    }

    func isEditable(_ range: NSRange) -> Bool {
        leaves.contains { NSIntersectionRange($0, range).length == range.length } && !protected.contains { NSIntersectionRange($0, range).length > 0 }
    }

    // Some apps drop line breaks from the selected text they report.
    func range(ofSelection selected: String) -> NSRange? {
        let string = value as NSString
        let kept = (0..<string.length).filter { string.character(at: $0) != 10 }
        let flat = value.replacing("\n", with: "") as NSString
        let wanted = selected.replacing("\n", with: "")
        let found = flat.range(of: wanted)
        guard found.length > 0, flat.range(of: wanted, options: .backwards).location == found.location else { return nil }
        let start = kept[found.location]
        return NSRange(location: start, length: kept[NSMaxRange(found) - 1] + 1 - start)
    }

    func excerpt(_ edits: [Edit]) -> (before: String, after: String) {
        let changed = lines.compactMap { line -> (String, String)? in
            let own = edits.filter { NSIntersectionRange($0.range, line).length > 0 }
            guard !own.isEmpty else { return nil }
            let after = NSMutableString(string: text(line))
            for edit in own.reversed() {
                after.replaceCharacters(in: NSRange(location: edit.range.location - line.location, length: edit.range.length), with: edit.new)
            }
            return (text(line), after as String)
        }
        return (readable(changed.map(\.0).joined(separator: "\n")), readable(changed.map(\.1).joined(separator: "\n")))
    }

    func applying(_ edits: [Edit]) -> String {
        let result = NSMutableString(string: value)
        for edit in edits.reversed() { result.replaceCharacters(in: edit.range, with: edit.new) }
        return result as String
    }
}

func tokens(_ text: String) -> [String] { text.matches(of: #/⟦\d+⟧/#).map { String($0.output) } }

func wordEdits(_ before: String, _ after: String, at offset: Int, editable: (NSRange) -> Bool = { _ in true }) -> [Edit] {
    let words = { (text: String) in text.matches(of: #/\w+|\s+|[^\w\s]/#).map { String($0.output) } }
    let old = words(before), new = words(after)
    var removed = Set<Int>(), inserted = Set<Int>()
    for change in new.difference(from: old) {
        switch change {
        case .remove(let index, _, _): removed.insert(index)
        case .insert(let index, _, _): inserted.insert(index)
        }
    }
    var hunks: [(old: Range<Int>, new: Range<Int>)] = []
    var i = 0, j = 0
    while i < old.count || j < new.count {
        let start = (i, j)
        while removed.contains(i) { i += 1 }
        while inserted.contains(j) { j += 1 }
        guard start != (i, j) else { i += 1; j += 1; continue }
        var hunk = (old: start.0..<i, new: start.1..<j)
        // An empty selection cannot be checked before replacing, so the edit borrows a neighbouring word.
        if hunk.old.isEmpty || hunk.new.isEmpty {
            let previous = start.0 > 0 ? old[start.0 - 1].utf16.count : 0
            let location = offset + old[..<start.0].joined().utf16.count - previous
            let hasNext = i < old.count && j < new.count
            if start.0 > 0, start.1 > 0, !hasNext || editable(NSRange(location: location, length: previous)) {
                hunk = (start.0 - 1..<i, start.1 - 1..<j)
            } else if hasNext {
                i += 1
                j += 1
                hunk = (start.0..<i, start.1..<j)
            }
        }
        if let last = hunks.last, last.old.upperBound > hunk.old.lowerBound {
            hunks[hunks.count - 1] = (last.old.lowerBound..<hunk.old.upperBound, last.new.lowerBound..<hunk.new.upperBound)
        } else {
            hunks.append(hunk)
        }
    }
    return hunks.map { hunk in
        let text = old[hunk.old].joined()
        let location = offset + old[..<hunk.old.lowerBound].joined().utf16.count
        return Edit(range: NSRange(location: location, length: text.utf16.count), old: text, new: new[hunk.new].joined())
    }
}

func normalized(_ text: String) -> String { text.replacing("\u{A0}", with: " ") }

func moved(_ point: Int, by edits: [Edit]) -> Int {
    edits.reduce(point) { result, edit in
        let new = edit.new.utf16.count
        if point >= NSMaxRange(edit.range) { return result + new - edit.range.length }
        return point > edit.range.location ? result - max(0, point - edit.range.location - new) : result
    }
}

func isSame(_ selected: String, as text: String) -> Bool {
    normalized(selected) == normalized(text)
}

func nextGuess(_ guess: Int, selected: String, in value: String, wanted offset: Int) -> Int? {
    let text = FieldText(normalized(value), runs: [])
    guard let found = text.range(ofSelection: normalized(selected)), found.location != offset else { return nil }
    let newlines = { (location: Int) in (value as NSString).substring(to: location).utf16.count { $0 == 10 } }
    return guess + (offset - newlines(offset)) - (found.location - newlines(found.location))
}

@MainActor struct Field {
    let element: AXUIElement

    static func focused(in app: NSRunningApplication) -> Field? {
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.5)
        // Electron apps only build their accessibility tree once asked to.
        AXUIElementSetAttributeValue(application, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let field = Field(element: focused as! AXUIElement)
        AXUIElementSetMessagingTimeout(field.element, 0.5)
        var settable: DarwinBoolean = false
        AXUIElementIsAttributeSettable(field.element, kAXSelectedTextRangeAttribute as CFString, &settable)
        guard settable.boolValue, field.string(kAXSubroleAttribute) != kAXSecureTextFieldSubrole, !field.value.isEmpty else { return nil }
        return field
    }

    var isTextArea: Bool { string(kAXRoleAttribute) == kAXTextAreaRole }
    var value: String { string(kAXValueAttribute) ?? "" }
    var selectedText: String { string(kAXSelectedTextAttribute) ?? "" }

    var selection: CFRange? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value)
        return axValue(value, .cfRange, CFRange())
    }

    func string(_ attribute: String) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value as? String
    }

    func select(_ location: Int, _ length: Int) {
        var range = CFRange(location: location, length: length)
        guard let value = AXValueCreate(.cfRange, &range) else { return }
        AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value)
    }

    func read() -> FieldText {
        var runs: [(text: String, locked: Bool)] = []
        var budget = 3000
        func visit(_ element: AXUIElement, _ locked: Bool) {
            guard budget > 0 else { return }
            budget -= 1
            let node = Field(element: element)
            let role = node.string(kAXRoleAttribute)
            if role == kAXStaticTextRole { return runs.append((node.value, locked)) }
            let locked = locked || role == "AXLink" || node.string(kAXSubroleAttribute) == "AXCodeStyleGroup"
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
            for child in children as? [AXUIElement] ?? [] { visit(child, locked) }
        }
        visit(element, false)
        return FieldText(value, runs: runs)
    }

    func selects(_ text: String, at location: Int, attempts: Int = 4) async throws -> Bool {
        guard location >= 0 else { return false }
        select(location, text.utf16.count)
        for _ in 0..<attempts {
            if isSame(selectedText, as: text) { return true }
            try await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    // In Slack the end of a line and the start of the next share one offset: words touching a line break are selected with the arrow keys.
    func selectsWord(_ text: String, at location: Int, startsLine: Bool, endsLine: Bool) async throws -> Bool {
        guard startsLine || endsLine else { return try await selects(text, at: location, attempts: 15) }
        select(startsLine ? location + 1 : location, 0)
        try await Task.sleep(for: .milliseconds(60))
        if startsLine { pressArrow(kVK_LeftArrow) }
        for _ in text { pressArrow(kVK_RightArrow, .maskShift) }
        for _ in 0..<30 {
            if isSame(selectedText, as: text) { return true }
            try await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    var caretLine: Int? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXInsertionPointLineNumberAttribute as CFString, &value)
        return value as? Int
    }

    func placeCaret(at location: Int, line: Int?) async {
        select(location, 0)
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(60))
            guard let reached = selection?.location else { return }
            let reachedLine = caretLine
            let isBefore = (reached, reachedLine ?? 0) < (location, line ?? 0)
            if reached == location, reachedLine == line || abs((reachedLine ?? 0) - (line ?? 0)) > 1 { return }
            guard abs(reached - location) <= 2 else { return }
            pressArrow(isBefore ? kVK_RightArrow : kVK_LeftArrow)
        }
        select(location, 0)
    }

    // Slack leaves line breaks out of its offsets, other apps count them: the position is confirmed by reading the selection back.
    func locate(_ text: String, near offset: Int, in value: String) async throws -> Int? {
        let newlines = (value as NSString).substring(to: offset).utf16.count { $0 == 10 }
        // Both ends are left out: an offset touching a line break may land on either line.
        let lead = text.count > 2 ? String(text.prefix(1)).utf16.count : 0
        let text = text.count > 2 ? String(text.dropFirst().dropLast()) : text
        let offset = offset + lead
        for start in Set([offset - newlines, offset]).sorted() {
            var guess = start
            for _ in 0..<3 {
                if try await selects(text, at: guess, attempts: 15) { return guess - lead }
                let selected = selectedText
                guard let next = nextGuess(guess, selected: selected, in: value, wanted: offset), next != guess else { break }
                guess = next
            }
        }
        return nil
    }

    func supportsEditing(_ text: FieldText) async throws -> Bool {
        guard let leaf = text.leaves.last else { return false }
        let selection = selection, line = caretLine
        let found = try await locate(text.text(leaf), near: leaf.location, in: text.value) != nil
        if let selection {
            if selection.length == 0 { await placeCaret(at: selection.location, line: line) } else { select(selection.location, selection.length) }
        }
        return found
    }

    func becomes(_ expected: String, from current: String) async throws {
        for _ in 0..<100 {
            if normalized(value) == normalized(expected) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw Failure(normalized(value) == normalized(current) ? "Remplacement refusé par cette app" : "Texte inattendu après un remplacement : arrêt (⌘Z pour annuler)")
    }

    func apply(_ edits: [Edit], to text: FieldText, interrupted: () -> Bool) async throws {
        guard !edits.isEmpty else { return }
        let before = selection, line = caretLine
        var done: [Edit] = []
        let outcome: Result<Void, any Error>
        do {
            try await replace(edits, in: text, done: &done, interrupted: interrupted)
            outcome = .success(())
        } catch {
            outcome = .failure(error)
        }
        if let before, !interrupted() {
            let start = moved(before.location, by: done), end = moved(before.location + before.length, by: done)
            if end > start { select(start, end - start) } else { await placeCaret(at: start, line: line) }
        }
        try outcome.get()
    }

    func replace(_ edits: [Edit], in text: FieldText, done: inout [Edit], interrupted: () -> Bool) async throws {
        var current = text.value
        for edit in edits.reversed() {
            guard !interrupted() else { throw Failure("Frappe reprise : correction arrêtée") }
            guard normalized(value) == normalized(current) else { throw Failure("Le texte a changé : correction arrêtée") }
            guard let leaf = text.leaves.first(where: { NSIntersectionRange($0, edit.range).length == edit.range.length }) else { continue }
            let string = current as NSString
            let growth = string.length - (text.value as NSString).length
            let later = edits.filter { $0.range.location > edit.range.location && NSMaxRange($0.range) > NSMaxRange(leaf) }
            let laterGrowth = later.reduce(0) { $0 + $1.new.utf16.count - $1.old.utf16.count }
            let leafText = string.substring(with: NSRange(location: leaf.location, length: leaf.length + growth - laterGrowth))
            guard let start = try await locate(leafText, near: leaf.location, in: current) else { throw Failure("Position du texte introuvable dans cette app") }
            let position = start + edit.range.location - leaf.location
            let end = NSMaxRange(edit.range)
            let startsLine = edit.range.location > 0 && string.character(at: edit.range.location - 1) == 10
            let endsLine = end < string.length && string.character(at: end) == 10
            guard try await selectsWord(edit.old, at: position, startsLine: startsLine, endsLine: endsLine) else { throw Failure("Mot introuvable dans cette app") }
            let expected = string.replacingCharacters(in: edit.range, with: edit.new)
            guard !interrupted() else { throw Failure("Frappe reprise : correction arrêtée") }
            // Slack reports success when its selected text is set but ignores the change, so the word is typed.
            insert(edit.new)
            try await becomes(expected, from: current)
            current = expected
            done.append(Edit(range: NSRange(location: position, length: edit.old.utf16.count), old: edit.old, new: edit.new))
        }
    }
}

// One keyboard event carries at most 20 UTF-16 units.
func chunks(_ text: String) -> [[UniChar]] {
    text.reduce(into: [[UniChar]]()) { chunks, character in
        let units = Array(character.utf16)
        if let last = chunks.last, last.count + units.count <= 20 { chunks[chunks.count - 1] += units } else { chunks.append(units) }
    }
}

func insert(_ text: String) {
    let source = CGEventSource(stateID: .hidSystemState)
    for units in chunks(text) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
            event?.flags = []
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
        }
    }
}

func pressArrow(_ code: Int, _ flags: CGEventFlags = []) {
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}

// Slack draws its bullets with private icon characters.
func readable(_ text: String) -> String { text.replacing(#/[\u{E000}-\u{F8FF}]/#, with: "•  ") }
