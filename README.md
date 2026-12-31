# Reformule

Corrects and rephrases the text of the focused field, in any macOS app, without losing its formatting.

[Website (in French)](https://reformule.dm-consulting.tech/) · [Project page on dm-consulting.tech](https://www.dm-consulting.tech/en/open-source/reformule) · [Apache-2.0](LICENSE)

<p>
  <img src="docs/carte-clair.png" width="48%" alt="Correction card next to the text">
  <img src="docs/carte-automatique.png" width="48%" alt="Automatic correction card with its countdown">
</p>

<sub>The app interface is in French for now. Text is corrected in its own language and never translated.</sub>

## What it does

A shortcut (right ⌘ + / by default) reads the selection, or the whole field when nothing is selected, has it corrected by Claude through Claude Code, then shows the changes in a card next to the text: deletions struck through, additions highlighted. Return or Remplacer applies them; Esc, a click elsewhere or typing dismisses them. Only the changed words are replaced when the app allows it, so the rest of the text is left alone.

Reformule can also correct on its own, in the programs you choose. When you stop typing, the card shows the changes with a countdown, then they are applied. Esc cancels them, and typing again stops the correction. This mode only fixes mistakes, it never rephrases. No program is active at first.

The same corrections are in the right-click menu on a selection, under Services: "Reformule : corriger et reformuler" and "Reformule : corriger seulement". They replace the selection directly, without a card or the clipboard, and need no Accessibility permission. If they do not show up, enable them in System Settings > Keyboard > Keyboard Shortcuts > Services > Text.

## Requirements

- macOS 26 on Apple silicon
- [Claude Code](https://code.claude.com) installed and signed in, with `claude` in `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`
- Xcode Command Line Tools (`xcode-select --install`)

## Download

No download: Reformule is built from source. A signed, notarised app would need a paid Apple Developer account, which this project does not have.

```sh
git clone https://github.com/mickadoua/reformule.git
cd reformule
./build.sh install
open ~/Applications/Reformule.app
```

Then allow Reformule in System Settings > Privacy & Security > Accessibility: it needs it to read the shortcut, read the focused field and replace words in it. The app is signed ad hoc, so macOS treats it as a new app after every build:

```sh
tccutil reset Accessibility io.github.mickadoua.reformule
```

## Settings

Everything is set in the Settings window, opened from the menu bar icon (Réglages…, ⌘,) or by opening Reformule again from Spotlight or the Finder, which helps when the notch hides the icon:

- **Général** (General): launch at login, Accessibility permission status
- **Correction**: model (Fable, Opus by default, Sonnet or Haiku, each in its latest version through Claude Code aliases), effort (low by default, medium or high), mode (correct and rephrase, or correct only)
- **Automatique** (Automatic): programs where Reformule corrects on its own, pause before it starts (2 s by default), how long the changes are shown first (3 s by default)
- **Raccourcis** (Shortcuts): shortcut recorded from the keyboard, telling left and right keys apart, and a reminder of the right-click Services

## How it works

1. Reformule reads the focused field through the Accessibility API and splits it into lines. URLs, code, links, @mentions and #channels are replaced by tokens the model must copy back.
2. `claude -p` receives the lines and returns as many corrected lines, as JSON. The call uses no tools, no MCP servers, no CLAUDE.md and none of the user's hooks.
3. A line whose tokens changed or moved is left as it was.
4. Reformule shows the changes in a card next to the text cursor, or under the pointer when the app does not expose its position.
5. It selects each changed word, checks that the selection is the expected word, types the replacement, checks the result, then puts the cursor back. It stops at the first surprise.

When an app does not allow this, the shortcut falls back to copy and paste: ⌘C (after ⌘A if nothing is selected), correction, then the HTML, RTF and plain text are rebuilt and pasted with ⌘V, and the original clipboard is restored. Automatic correction never uses this fallback.

## Limitations

- Automatic correction has been tried in Slack and the Zen browser only. @mentions have not been tested in a real message yet.
- A correction takes several seconds, the time for Claude to answer.
- With the copy and paste fallback, underline, strikethrough and colors are lost, and content with images, image emoji or tables is not modified.
- With that fallback in VS Code and JetBrains, ⌘C without a selection copies the current line: that line is what gets corrected.
- Apps that replace the context menu, like many Electron apps, do not show Services: only the shortcut works there.

## Testing without the shortcut

```sh
build/Reformule.app/Contents/MacOS/Reformule --pasteboard
```

Processes the clipboard content with the saved settings and writes the result back, without Accessibility.

## Privacy

Text is sent to Anthropic by Claude Code, with the signed-in account, and counts against its subscription or billing. In automatic mode, new or changed lines are sent at every pause, only in the programs you chose. Password fields are never read.

## License

[Apache-2.0](LICENSE). Reformule is a project of [DM Consulting](https://www.dm-consulting.tech).
