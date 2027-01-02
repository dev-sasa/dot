<p align="center"><img src="docs/banner.png" alt="Dot – the answer, quietly in your menu bar" width="100%"></p>

# Dot

A tiny menu bar app for macOS. Copy or select a multiple-choice (or short free-text) question, press a shortcut, and a small dot in the menu bar shows the answer — no need to look at a chat window.

Ein winziges Menüleisten-Programm für macOS. Frage markieren, Tastenkürzel drücken, und ein kleiner Punkt in der Menüleiste zeigt die Antwort an. *(Deutsche Kurzanleitung unten.)*

## How it works

1. Select the question (with all options) in any app.
2. Press **⌃⌥⌘L** (changeable).
3. Dot copies the selection, sends it to an AI (Claude or OpenAI) and shows the answer next to the dot:
   - `B` or `B, C` — letters of the correct options, counted top to bottom (A = first option)
   - a number or short text for questions without options
4. Dot colors: grey = ready · green = answer · **red = error** (click for the reason) · **orange = the AI is not sure** (the answer gets a `?`, double-check it) · **yellow = same question sent twice** (nothing is sent again) · ring = paused · **purple = Caps Lock on** (answer hidden; turn Caps Lock off to see it again).

**Screen selection:** when a question can't be selected (image, PDF, video), press **⌃⌥⌘S**, drag a rectangle around it, and Dot reads it from the picture. This needs the *Screen & System Audio Recording* permission (Dot asks on first use; quit and reopen Dot after allowing it). The picture is only sent to your AI provider and deleted right away.

**History:** the dot's menu has a **History** submenu with your last 10 questions and answers. Click an entry to see the full question. It also powers the duplicate check, so any of the last 10 questions is recognized if you send it again.

**Permissions:** the **Settings** window shows whether *Accessibility* and *Screen recording* are granted (green = granted, red = missing). *Enable …* opens the matching System Settings pane. *Restart Dot* is needed once after granting.

Other features: pause shortcut (**⌃⌥⌘P**, changeable), start at login, German/English UI (follows the system language). Everything else lives in the **Settings** submenu of the dot (see below).

> ⚠️ Your question text is sent to the AI provider you configure. Don't use it where that isn't allowed (e.g. exams, confidential material). You are responsible for how you use this tool.

## Install

**Requirements:** macOS 13 or newer, an API key from [Anthropic](https://console.anthropic.com) or [OpenAI](https://platform.openai.com) (an API account with credit — a chat subscription is not enough).

1. Download `Dot-x.y.z.pkg` from the Releases page and open it.
   The package is not notarized, so macOS may block it: right-click → **Open**, or *System Settings → Privacy & Security → Open Anyway*.
2. Dot starts and appears in the menu bar.
3. Click the dot → **Settings …** (⌘,), pick your provider, paste your key, click *Save*.
4. Select a question and press ⌃⌥⌘L. macOS asks for the **Accessibility** permission (needed to copy your selection) — click *Open System Settings* and enable *Dot* under *Privacy & Security → Accessibility*.
   If *Dot* is not in that list yet, press the shortcut once with some text selected, or add it with the **+** button (`/Applications/Dot.app`). Then quit and reopen Dot once.

## Settings (click the dot → Settings …)

A settings window opens with:

| setting | what it does |
|---|---|
| AI provider | choose Claude or OpenAI |
| Model | pick a model from the list or type any model name your provider offers; empty = the provider's default |
| API key | paste the key for the active provider and click *Save* (shows whether a key is stored) |
| Shortcuts | *Change …* next to *Answer question* (⌃⌥⌘L), *Screen selection* (⌃⌥⌘S) and *Pause on/off* (⌃⌥⌘P): press a new key combination |
| Permissions | *Accessibility* and *Screen recording* with a green (granted) / red (missing) dot; *Enable …* opens the matching System Settings pane, *Restart Dot* applies a new permission |
| Start at login | Dot starts when you log in |
| Blink the Caps Lock LED | optional: also show the answer as blinks (A = 1×, B = 2× …) |
| Open config file in TextEdit | advanced options, see below |

The main menu also has **Paused** (no requests are sent while it is checked) and **Quit**.

## Configuration

`~/Library/Application Support/Dot/config.json` (see [`config.example.json`](config.example.json)):

| key | meaning |
|---|---|
| `provider` | `"anthropic"` (Claude) or `"openai"` |
| `anthropic_key`, `anthropic_model` | Claude key (`sk-ant-…`) and model |
| `api_key`, `model` | OpenAI key (`sk-…`) and model |
| `led` | `true` blinks the Caps Lock LED (A = 1×, B = 2× …); default `false` (also in the Settings menu) |

You normally don't need to edit this file — use the Settings menu. The key stays on your Mac (file mode 600) and is only sent to the provider's API.

## Build from source

```bash
./scripts/build.sh        # → build/Dot.app (universal)
./scripts/make-pkg.sh     # → build/Dot-1.0.0.pkg (installer)
VERSION=1.2.0 ./scripts/make-pkg.sh
```

Needs Xcode Command Line Tools (`xcode-select --install`).

```
Sources/Dot/Dot.swift        menu bar app (status dot, shortcuts, menu)
Sources/CLI/dot-answer.swift helper: reads the clipboard, asks the AI, writes the status
Tools/makeicon.swift         generates the app icon
Tools/makebanner.swift       generates docs/banner.png
scripts/                     build + installer scripts
```

Dot talks to its helper through a small status file in `~/Library/Application Support/Dot/`.

## Uninstall

Quit Dot from its menu, then delete `/Applications/Dot.app` and `~/Library/Application Support/Dot`.

## Deutsch – Kurzanleitung

1. `Dot-x.y.z.pkg` öffnen (bei Warnung: Rechtsklick → Öffnen).
2. Auf den Punkt in der Menüleiste klicken → **Einstellungen …**, Anbieter wählen (Claude oder OpenAI), Schlüssel einfügen, speichern.
3. Frage markieren, **⌃⌥⌘L** drücken. Beim ersten Mal die Bedienungshilfen-Berechtigung für *Dot* erlauben (steht *Dot* nicht in der Liste: Kürzel einmal drücken oder mit **+** hinzufügen, dann Dot neu starten).
4. Antwort steht neben dem Punkt. Rot = Fehler, Orange = KI ist unsicher (Antwort mit „?“), Gelb = gleiche Frage doppelt, Lila = Caps Lock an (Antwort versteckt), Ring = pausiert (⌃⌥⌘P). Kürzel, Anbieter und Autostart änderst du unter **Einstellungen**.
5. Frage als Bild, PDF oder Video? **⌃⌥⌘S** drücken, Rahmen um die Frage ziehen – Dot liest sie aus dem Bild (braucht die Berechtigung „Bildschirmaufnahme“). Unter **Verlauf** siehst du die letzten 10 Fragen mit Antworten. In den **Einstellungen** siehst du unter **Berechtigungen**, was Dot schon darf (grün) und was noch fehlt (rot); ein Klick öffnet die passende Systemeinstellung.

## License

MIT — see [LICENSE](LICENSE). Made by [sasa](https://bysasa.dev).
