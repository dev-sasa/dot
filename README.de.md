<p align="center"><img src="docs/banner.png" alt="Dot – die Antwort, leise in deiner Menüleiste" width="100%"></p>

# Dot

[English](README.md) · **Deutsch**

Ein winziges Menüleisten-Programm für macOS. Markiere oder kopiere eine Multiple-Choice-Frage (oder eine kurze Freitext-Frage), drücke ein Tastenkürzel, und ein kleiner Punkt in der Menüleiste zeigt dir die Antwort an. Du musst dafür nicht in ein Chat-Fenster schauen.

## So funktioniert es

1. Markiere die Frage (mit allen Antwortoptionen) in einer beliebigen App.
2. Drücke **⌃⌥⌘L** (änderbar).
3. Dot kopiert die Markierung, schickt sie an eine KI (Claude oder OpenAI) und zeigt die Antwort neben dem Punkt an:
   - `B` oder `B, C` – Buchstaben der richtigen Optionen, von oben nach unten gezählt (A = erste Option)
   - eine Zahl oder ein kurzer Text bei Fragen ohne Optionen
4. Farben des Punkts: grau = bereit · grün = Antwort · **rot = Fehler** (Klick zeigt den Grund) · **orange = die KI ist unsicher** (die Antwort bekommt ein `?`, bitte selbst prüfen) · **gelb = dieselbe Frage zweimal geschickt** (es wird nichts erneut gesendet) · Ring = pausiert · **lila = Caps Lock an** (Antwort versteckt; schalte Caps Lock aus, um sie wieder zu sehen).

**Bildschirm-Ausschnitt:** Lässt sich eine Frage nicht markieren (Bild, PDF, Video), drücke **⌃⌥⌘S**, ziehe einen Rahmen darum, und Dot liest sie aus dem Bild. Dafür braucht Dot die Berechtigung *Bildschirm- & Systemaudio-Aufnahme* (Dot fragt beim ersten Mal; nach dem Erlauben Dot beenden und neu öffnen). Das Bild geht nur an deinen KI-Anbieter und wird sofort gelöscht.

**Verlauf:** Im Menü des Punkts gibt es ein Untermenü **Verlauf** mit deinen letzten 10 Fragen und Antworten. Ein Klick zeigt die ganze Frage. Der Verlauf ist auch die Grundlage der Doppel-Prüfung: Jede der letzten 10 Fragen wird erkannt, wenn du sie noch einmal schickst.

**Berechtigungen:** Das Fenster **Einstellungen** zeigt, ob *Bedienungshilfen* und *Bildschirmaufnahme* erteilt sind (grün = erteilt, rot = fehlt). *Aktivieren …* öffnet die passende Systemeinstellung. Nach dem Erteilen ist einmal *Dot neu starten* nötig.

Weitere Funktionen: Pause-Kürzel (**⌃⌥⌘P**, änderbar), Start beim Anmelden, Oberfläche auf Deutsch oder Englisch (folgt der Systemsprache). Alles Weitere findest du im Fenster **Einstellungen** (siehe unten).

> ⚠️ Der Text deiner Frage wird an den von dir eingestellten KI-Anbieter gesendet. Nutze Dot nicht dort, wo das nicht erlaubt ist (z. B. in Prüfungen oder bei vertraulichem Material). Du bist selbst dafür verantwortlich, wie du das Programm einsetzt.

## Installation

**Voraussetzungen:** macOS 13 oder neuer und ein API-Schlüssel von [Anthropic](https://console.anthropic.com) oder [OpenAI](https://platform.openai.com) (ein API-Konto mit Guthaben – ein Chat-Abo reicht nicht).

1. Lade `Dot-x.y.z.pkg` von der Releases-Seite herunter und öffne es.
   Das Paket ist nicht beglaubigt, darum kann macOS es blockieren: Rechtsklick → **Öffnen** oder *Systemeinstellungen → Datenschutz & Sicherheit → Trotzdem öffnen*.
2. Dot startet und erscheint in der Menüleiste.
3. Klicke auf den Punkt → **Einstellungen …** (⌘,), wähle deinen Anbieter, füge deinen Schlüssel ein und klicke auf *Speichern*.
4. Markiere eine Frage und drücke ⌃⌥⌘L. macOS fragt nach der Berechtigung **Bedienungshilfen** (nötig, um deine Markierung zu kopieren). Klicke auf *Systemeinstellungen öffnen* und schalte *Dot* unter *Datenschutz & Sicherheit → Bedienungshilfen* ein.
   Steht *Dot* noch nicht in der Liste, drücke das Kürzel einmal mit markiertem Text oder füge Dot mit dem **+** hinzu (`/Applications/Dot.app`). Beende Dot danach einmal und öffne es neu.
   Nach einem Update oder einer Neuinstallation kann macOS eine Berechtigung noch als eingeschaltet zeigen, obwohl sie für die neue Kopie von Dot nicht mehr wirkt. Dot erkennt das beim ersten Start und löscht den veralteten Eintrag. Auch *Aktivieren …* im Einstellungsfenster löscht ihn. Erlaube Dot danach noch einmal.

## Einstellungen (Klick auf den Punkt → Einstellungen …)

Es öffnet sich ein Fenster mit:

| Einstellung | Wirkung |
|---|---|
| KI-Anbieter | Claude oder OpenAI wählen |
| Modell | ein Modell aus der Liste wählen oder einen beliebigen Modellnamen deines Anbieters eintippen; leer = Standard des Anbieters |
| API-Schlüssel | Schlüssel für den aktiven Anbieter einfügen und auf *Speichern* klicken (zeigt an, ob ein Schlüssel gespeichert ist) |
| Tastenkürzel | *Ändern …* neben *Frage beantworten* (⌃⌥⌘L), *Bildschirm-Ausschnitt* (⌃⌥⌘S) und *Pause an/aus* (⌃⌥⌘P): neue Tastenkombination drücken |
| Berechtigungen | *Bedienungshilfen* und *Bildschirmaufnahme* mit grünem (erteilt) oder rotem (fehlt) Punkt; *Aktivieren …* öffnet die passende Systemeinstellung, *Dot neu starten* übernimmt eine neue Berechtigung |
| Beim Anmelden starten | Dot startet, wenn du dich anmeldest |
| Caps-Lock-LED blinken lassen | optional: zeigt die Antwort zusätzlich als Blinken (A = 1×, B = 2× …) |
| Konfigurationsdatei im Texteditor öffnen | für Fortgeschrittene, siehe unten |

Im Hauptmenü gibt es außerdem **Pausiert** (solange es angehakt ist, werden keine Anfragen gesendet) und **Beenden**.

## Konfiguration

`~/Library/Application Support/Dot/config.json` (Vorlage: [`config.example.json`](config.example.json)):

| Schlüssel | Bedeutung |
|---|---|
| `provider` | `"anthropic"` (Claude) oder `"openai"` |
| `anthropic_key`, `anthropic_model` | Claude-Schlüssel (`sk-ant-…`) und Modell |
| `api_key`, `model` | OpenAI-Schlüssel (`sk-…`) und Modell |
| `led` | `true` lässt die Caps-Lock-LED blinken (A = 1×, B = 2× …); Standard `false` (auch im Einstellungsfenster) |

Normalerweise musst du diese Datei nicht bearbeiten, nutze das Einstellungsfenster. Der Schlüssel bleibt auf deinem Mac (Dateirechte 600) und wird nur an die API des Anbieters gesendet.

## Aus dem Quellcode bauen

```bash
./scripts/build.sh        # → build/Dot.app (universal)
./scripts/make-pkg.sh     # → build/Dot-<Version>.pkg (Installer)
VERSION=1.2.0 ./scripts/make-pkg.sh
```

Benötigt die Xcode Command Line Tools (`xcode-select --install`).

```
Sources/Dot/Dot.swift        Menüleisten-App (Statuspunkt, Kürzel, Menü, Einstellungen)
Sources/CLI/dot-answer.swift Helfer: liest Zwischenablage oder Bild, fragt die KI, schreibt den Status
Tools/makeicon.swift         erzeugt das App-Symbol
Tools/makebanner.swift       erzeugt docs/banner.png
scripts/                     Build- und Installer-Skripte
```

Dot spricht über eine kleine Statusdatei in `~/Library/Application Support/Dot/` mit seinem Helfer.

## Deinstallation

Beende Dot über das Menü und lösche dann `/Applications/Dot.app` und `~/Library/Application Support/Dot`.

## Lizenz

MIT – siehe [LICENSE](LICENSE). Gemacht von [sasa](https://bysasa.dev).
