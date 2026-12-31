// Dot – Statuspunkt in der Menüleiste (grau = bereit, grün = ok, rot = Fehler, gelb = doppelt, lila = Caps Lock)
import Cocoa
import Carbon.HIToolbox
import ServiceManagement

/// Sprache folgt der Mac-Systemsprache: Deutsch, sonst Englisch
func tr(_ de: String, _ en: String) -> String {
    (Locale.preferredLanguages.first ?? "en").hasPrefix("de") ? de : en
}

let dir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Dot")
let statusURL = dir.appendingPathComponent("status.json")

func dot(_ color: NSColor) -> NSImage {
    // kleiner, blasser Punkt (unauffällig)
    let img = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in
        color.withAlphaComponent(0.55).setFill()
        NSBezierPath(ovalIn: r.insetBy(dx: 2.5, dy: 2.5)).fill()
        return true
    }
    img.isTemplate = false
    return img
}

/// Ladeanzeige: kleiner, drehender Bogen (im selben Symbol statt eines zweiten)
/// Pause: nur ein hohler grauer Ring
func ring() -> NSImage {
    let img = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in
        let p = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2)); p.lineWidth = 1.5
        NSColor.systemGray.withAlphaComponent(0.8).setStroke(); p.stroke()
        return true
    }
    img.isTemplate = false
    return img
}

/// Ladeanzeige: kleiner, drehender Bogen (im selben Symbol statt eines zweiten)
func spinner(angle: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in
        let path = NSBezierPath()
        path.appendArc(withCenter: NSPoint(x: r.midX, y: r.midY), radius: 3.2,
                       startAngle: angle, endAngle: angle + 270)
        path.lineWidth = 1.4
        path.lineCapStyle = .round
        NSColor.systemGray.withAlphaComponent(0.8).setStroke()
        path.stroke()
        return true
    }
    img.isTemplate = false
    return img
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let infoItem = NSMenuItem(title: tr("Bereit", "Ready"), action: nil, keyEquivalent: "")
    var lastTime: Double = 0
    var shownColor: NSColor = .systemGray
    var shownTitle = ""
    var hidden = false
    var loading = false
    var spinAngle: CGFloat = 0

    func applicationDidFinishLaunching(_ n: Notification) {
        // Nur eine Instanz
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != NSRunningApplication.current }) {
            NSApp.terminate(nil); return
        }
        installEditMenu()
        migrateOldData()
        ensureConfig()
        firstRunLoginItem()
        let menu = NSMenu()
        menu.addItem(infoItem)
        menu.addItem(.separator())
        pauseItem.target = self
        menu.addItem(pauseItem)
        menu.addItem(.separator())

        // ---- Untermenü "Einstellungen" ----
        hotkeyItem.target = self; pauseHotkeyItem.target = self
        let settings = NSMenu()
        settings.delegate = self
        settings.addItem(claudeItem)
        settings.addItem(openAIItem)
        settings.addItem(.separator())
        let cfgItem = NSMenuItem(title: tr("API-Schlüssel …", "API key …"), action: #selector(openConfig), keyEquivalent: "")
        cfgItem.target = self
        settings.addItem(cfgItem)
        let fileItem = NSMenuItem(title: tr("Konfigurationsdatei im Texteditor öffnen", "Open config file in TextEdit"), action: #selector(openConfigFile), keyEquivalent: "")
        fileItem.target = self
        settings.addItem(fileItem)
        settings.addItem(.separator())
        settings.addItem(hotkeyItem)
        settings.addItem(pauseHotkeyItem)
        settings.addItem(.separator())
        settings.addItem(loginItem)
        settings.addItem(ledItem)
        let settingsItem = NSMenuItem(title: tr("Einstellungen", "Settings"), action: nil, keyEquivalent: "")
        settingsItem.submenu = settings
        menu.addItem(settingsItem)

        let made = NSMenuItem(title: tr("Made by sasa", "Made by sasa"), action: #selector(openSite), keyEquivalent: "")
        made.target = self
        menu.addItem(.separator())
        menu.addItem(made)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("Beenden", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        item.button?.image = dot(.systemGray)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in self.refresh(); self.render() }
        registerHotKey()
        refresh()
        render()
    }

    /// Eine Menü-App hat keine Menüleiste: ohne ein verstecktes Bearbeiten-Menü
    /// funktionieren ⌘C / ⌘V / ⌘X / ⌘A in Textfeldern (z. B. beim Einfügen des API-Schlüssels) nicht.
    func installEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem); appItem.submenu = NSMenu()
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: tr("Bearbeiten", "Edit"))
        edit.addItem(withTitle: tr("Widerrufen", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: tr("Wiederholen", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: tr("Ausschneiden", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: tr("Kopieren", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: tr("Einsetzen", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: tr("Alles auswählen", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    // ---- Einrichtung ----------------------------------------------------------------
    /// Übernimmt Daten aus früheren Versionen (Ordner "Antwortlicht", alte Einstellungen).
    func migrateOldData() {
        let fm = FileManager.default
        let old = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Antwortlicht")
        if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: dir.path) { try? fm.moveItem(at: old, to: dir) }
        let d = UserDefaults.standard
        if d.object(forKey: "answerCode") == nil, let o = UserDefaults(suiteName: "local.antwortlicht.menu"),
           let c = o.object(forKey: "answerCode") as? Int, let m = o.object(forKey: "answerMods") as? Int {
            d.set(c, forKey: "answerCode"); d.set(m, forKey: "answerMods")
            if let l = o.string(forKey: "answerLabel") { d.set(l, forKey: "answerLabel") }
        }
    }

    /// Legt beim ersten Start eine Konfigurationsdatei mit Platzhaltern an.
    func ensureConfig() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cfg = dir.appendingPathComponent("config.json")
        guard !FileManager.default.fileExists(atPath: cfg.path) else { return }
        let text = """
        {
          "provider": "anthropic",
          "anthropic_key": "PASTE-YOUR-ANTHROPIC-KEY-HERE",
          "anthropic_model": "claude-sonnet-5-6",
          "api_key": "PASTE-YOUR-OPENAI-KEY-HERE",
          "model": "gpt-6.3-astra",
          "led": false
        }

        """
        try? text.write(to: cfg, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cfg.path)
    }

    // ---- Beim Anmelden starten -------------------------------------------------------
    let loginItem = NSMenuItem(title: "", action: #selector(toggleLogin), keyEquivalent: "")
    func firstRunLoginItem() {
        if !UserDefaults.standard.bool(forKey: "didFirstRun") {
            UserDefaults.standard.set(true, forKey: "didFirstRun")
            try? SMAppService.mainApp.register()
        }
        loginItem.title = tr("Beim Anmelden starten", "Start at login")
        loginItem.target = self; claudeItem.target = self; openAIItem.target = self; ledItem.target = self
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
    @objc func toggleLogin() {
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        else { try? SMAppService.mainApp.register() }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
    // ---- Anbieter / LED in config.json ------------------------------------------------
    let claudeItem = NSMenuItem(title: "Claude (Anthropic)", action: #selector(useClaude), keyEquivalent: "")
    let openAIItem = NSMenuItem(title: "OpenAI (ChatGPT)", action: #selector(useOpenAI), keyEquivalent: "")
    let ledItem = NSMenuItem(title: "", action: #selector(toggleLED), keyEquivalent: "")

    func readConfig() -> [String: Any] {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("config.json")),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return j
    }
    func writeConfig(_ c: [String: Any]) {
        let url = dir.appendingPathComponent("config.json")
        if let d = try? JSONSerialization.data(withJSONObject: c, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: url)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
    @objc func useClaude() { var c = readConfig(); c["provider"] = "anthropic"; writeConfig(c) }
    @objc func useOpenAI() { var c = readConfig(); c["provider"] = "openai"; writeConfig(c) }
    @objc func toggleLED() { var c = readConfig(); c["led"] = !((c["led"] as? Bool) ?? false); writeConfig(c) }

    /// Haken im Untermenü aktualisieren, bevor es aufgeht
    func menuNeedsUpdate(_ menu: NSMenu) {
        let c = readConfig()
        let claude = ((c["provider"] as? String) ?? "openai").lowercased() == "anthropic"
        claudeItem.state = claude ? .on : .off
        openAIItem.state = claude ? .off : .on
        claudeItem.title = tr("Anbieter: Claude (Anthropic)", "Provider: Claude (Anthropic)")
        openAIItem.title = tr("Anbieter: OpenAI (ChatGPT)", "Provider: OpenAI (ChatGPT)")
        ledItem.title = tr("Caps-Lock-LED blinken lassen", "Blink the Caps Lock LED")
        ledItem.state = ((c["led"] as? Bool) ?? false) ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    /// Fenster zum Einfügen des API-Schlüssels (für den aktuell gewählten Anbieter)
    @objc func openConfig() {
        let c = readConfig()
        let claude = ((c["provider"] as? String) ?? "openai").lowercased() == "anthropic"
        let name = claude ? "Claude (Anthropic)" : "OpenAI"
        let keyName = claude ? "anthropic_key" : "api_key"
        let prefix = claude ? "sk-ant-" : "sk-"
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = tr("API-Schlüssel für \(name)", "API key for \(name)")
        alert.informativeText = tr("Füge deinen Schlüssel ein (beginnt mit \(prefix)). Er wird nur auf diesem Mac gespeichert.",
                                   "Paste your key (starts with \(prefix)). It is stored only on this Mac.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = prefix + "…"
        alert.accessoryView = field
        alert.addButton(withTitle: tr("Speichern", "Save"))
        alert.addButton(withTitle: tr("Abbrechen", "Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix(prefix) else {
            let bad = NSAlert()
            bad.messageText = tr("Das sieht nicht wie ein Schlüssel aus", "That doesn't look like a key")
            bad.informativeText = tr("Er muss mit \(prefix) beginnen. Nichts wurde gespeichert.", "It must start with \(prefix). Nothing was saved.")
            bad.runModal(); return
        }
        var cfg = readConfig(); cfg[keyName] = key; writeConfig(cfg)
    }

    /// Konfigurationsdatei im Texteditor öffnen (für Fortgeschrittene)
    @objc func openConfigFile() {
        let url = dir.appendingPathComponent("config.json")
        if let te = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: te, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // ---- Tastenkürzel (änderbar, werden gespeichert) ---------------------------------
    // id 1 = Frage beantworten, id 2 = Pause an/aus
    struct HK { let id: UInt32; let name: String; let defCode: Int; let defMods: Int; let defLabel: String }
    let hkAnswer = HK(id: 1, name: "answer", defCode: kVK_ANSI_L, defMods: controlKey | optionKey | cmdKey, defLabel: "⌃⌥⌘L")
    let hkPause  = HK(id: 2, name: "pause",  defCode: kVK_ANSI_P, defMods: controlKey | optionKey | cmdKey, defLabel: "⌃⌥⌘P")
    var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    let hotkeyItem = NSMenuItem(title: "", action: #selector(changeAnswerHotKey), keyEquivalent: "")
    let pauseHotkeyItem = NSMenuItem(title: "", action: #selector(changePauseHotKey), keyEquivalent: "")
    let pauseItem = NSMenuItem(title: tr("Pausiert (keine Anfragen senden)", "Paused (don't send requests)"), action: #selector(togglePause), keyEquivalent: "")
    var paused = UserDefaults.standard.bool(forKey: "paused")

    func code(_ h: HK) -> UInt32 { UInt32(UserDefaults.standard.object(forKey: h.name + "Code") as? Int ?? h.defCode) }
    func mods(_ h: HK) -> UInt32 { UInt32(UserDefaults.standard.object(forKey: h.name + "Mods") as? Int ?? h.defMods) }
    func label(_ h: HK) -> String { UserDefaults.standard.string(forKey: h.name + "Label") ?? h.defLabel }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ud in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let app = Unmanaged<App>.fromOpaque(ud!).takeUnretainedValue()
            if hk.id == 2 { app.togglePause() } else { app.runAnswer() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        apply(hkAnswer); apply(hkPause)
        pauseItem.target = self; pauseItem.state = paused ? .on : .off
    }

    func apply(_ h: HK) {
        if let r = hotKeyRefs[h.id] { UnregisterEventHotKey(r); hotKeyRefs[h.id] = nil }
        var ref: EventHotKeyRef?
        RegisterEventHotKey(code(h), mods(h), EventHotKeyID(signature: OSType(0x414E5457), id: h.id),
                            GetApplicationEventTarget(), 0, &ref)
        if let ref { hotKeyRefs[h.id] = ref }
        hotkeyItem.title = tr("Frage beantworten: ", "Answer question: ") + "\(label(hkAnswer))" + tr(" – ändern …", " – change …")
        pauseHotkeyItem.title = tr("Pause an/aus: ", "Pause on/off: ") + "\(label(hkPause))" + tr(" – ändern …", " – change …")
    }

    @objc func openSite() {
        if let url = URL(string: "https://bysasa.dev") { NSWorkspace.shared.open(url) }
    }

    @objc func togglePause() {
        paused.toggle()
        UserDefaults.standard.set(paused, forKey: "paused")
        pauseItem.state = paused ? .on : .off
        render()
    }

    @objc func changeAnswerHotKey() { capture(hkAnswer, title: tr("Neues Kürzel zum Beantworten", "New shortcut for answering")) }
    @objc func changePauseHotKey()  { capture(hkPause,  title: tr("Neues Kürzel für Pause", "New shortcut for pause")) }

    func capture(_ h: HK, title: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = tr("Drücke jetzt die gewünschte Tastenkombination (mit mindestens einer Taste aus ⌃ ⌥ ⌘ ⇧). Esc bricht ab.", "Press the shortcut you want now (with at least one of ⌃ ⌥ ⌘ ⇧). Esc cancels.")
        alert.addButton(withTitle: tr("Abbrechen", "Cancel"))
        var monitor: Any?
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self = self else { return e }
            if e.keyCode == UInt16(kVK_Escape) { NSApp.stopModal(withCode: .cancel); return nil }
            let f = e.modifierFlags.intersection([.control, .option, .command, .shift])
            guard !f.isEmpty else { NSSound.beep(); return nil }
            var mods = 0
            var label = ""
            if f.contains(.control) { mods |= controlKey; label += "⌃" }
            if f.contains(.option)  { mods |= optionKey;  label += "⌥" }
            if f.contains(.shift)   { mods |= shiftKey;   label += "⇧" }
            if f.contains(.command) { mods |= cmdKey;     label += "⌘" }
            label += (e.charactersIgnoringModifiers ?? "?").uppercased()
            let d = UserDefaults.standard
            d.set(Int(e.keyCode), forKey: h.name + "Code"); d.set(mods, forKey: h.name + "Mods"); d.set(label, forKey: h.name + "Label")
            self.apply(h)
            NSApp.stopModal(withCode: .OK)
            return nil
        }
        alert.runModal()
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    /// Kopiert die aktuelle Markierung per ⌘C (braucht die Bedienungshilfen-Berechtigung).
    /// Gibt den alten Zwischenablage-Text zurück, damit er danach wiederhergestellt wird.
    func copySelection(then done: @escaping (String?) -> Void) {
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        guard trusted else { done(nil); return }   // ohne Berechtigung: vorhandene Zwischenablage nutzen
        let pb = NSPasteboard.general
        let old = pb.string(forType: .string)
        let before = pb.changeCount
        // kurz warten, bis ⌃⌥⌘ losgelassen sind
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let src = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: down)
                e?.flags = .maskCommand
                e?.post(tap: .cgSessionEventTap)
            }
            // auf die neue Markierung in der Zwischenablage warten (max. ~1 s)
            var tries = 0
            func poll() {
                if pb.changeCount != before || tries >= 10 { done(old); return }
                tries += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { poll() }
            }
            poll()
        }
    }

    func runAnswer() {
        guard !loading, !paused else { NSSound.beep(); return }   // Pause: keine Anfrage senden
        loading = true
        copySelection { old in
            let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/dot-answer")
            let exe = FileManager.default.isExecutableFile(atPath: bundled.path) ? bundled : dir.appendingPathComponent("dot-answer")
            let p = Process()
            p.executableURL = exe
            FileManager.default.createFile(atPath: dir.appendingPathComponent("log.txt").path, contents: nil)
            let log = try? FileHandle(forWritingTo: dir.appendingPathComponent("log.txt"))
            p.standardOutput = log; p.standardError = log
            p.terminationHandler = { _ in DispatchQueue.main.async {
                // Ursprüngliche Zwischenablage zurückgeben
                if let old = old { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(old, forType: .string) }
                self.loading = false; self.lastTime = 0; self.refresh(); self.render()
            } }
            do { try p.run() } catch { self.loading = false }
        }
    }

    /// Caps Lock an  -> nur ein lila Kreis, ohne Antwort. Caps Lock aus -> letzte Antwort / Status.
    func render() {
        let capsOn = NSEvent.modifierFlags.contains(.capsLock)
        if loading && !capsOn {
            spinAngle -= 40
            item.button?.image = spinner(angle: spinAngle)
            item.button?.attributedTitle = NSAttributedString(string: "")
        } else if paused && !capsOn {
            item.button?.image = ring()
            item.button?.attributedTitle = NSAttributedString(string: "")
        } else if capsOn {
            item.button?.image = dot(.systemPurple)
            item.button?.attributedTitle = NSAttributedString(string: "")
        } else {
            item.button?.image = dot(shownColor)
            // kleine, blasse Schrift
            item.button?.attributedTitle = NSAttributedString(string: shownTitle, attributes: [
                .font: NSFont.systemFont(ofSize: 9),
                .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(0.6)])
        }
    }

    func refresh() {
        guard let data = try? Data(contentsOf: statusURL),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let t = j["time"] as? Double, t != lastTime else { return }
        lastTime = t
        let state = j["state"] as? String ?? ""
        let msg = j["message"] as? String ?? ""
        let letter = j["letter"] as? String ?? ""
        let f = DateFormatter(); f.timeStyle = .medium
        let when = f.string(from: Date(timeIntervalSince1970: t))
        if state == "duplicate" {
            shownColor = .systemYellow
            shownTitle = letter.isEmpty ? "" : " " + (letter.count > 24 ? String(letter.prefix(24)) + "…" : letter)
            infoItem.title = tr("Doppelte Frage", "Duplicate question") + " (\(when)): \(msg)"
        } else if state == "error" {
            shownColor = .systemRed
            shownTitle = ""
            infoItem.title = tr("Fehler", "Error") + " (\(when)): \(msg)"
        } else {
            shownColor = .systemGreen
            shownTitle = letter.isEmpty ? "" : " " + (letter.count > 24 ? String(letter.prefix(24)) + "…" : letter)
            infoItem.title = "\(msg) (\(when))"
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = App()
app.delegate = delegate
app.run()
