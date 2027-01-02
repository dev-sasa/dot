// Dot – Statuspunkt in der Menüleiste (grau = bereit, grün = ok, orange = unsicher, rot = Fehler, gelb = doppelt, lila = Caps Lock)
import Cocoa
import Carbon.HIToolbox
import ServiceManagement
import CryptoKit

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

extension App: NSComboBoxDelegate {
    func controlTextDidEndEditing(_ obj: Notification) { if (obj.object as? NSComboBox) === modelBox { modelChanged() } }
    func comboBoxSelectionDidChange(_ n: Notification) {
        // Auswahl aus der Liste: Wert erst nach dem Umschalten der Auswahl lesen
        DispatchQueue.main.async { self.modelChanged() }
    }
}

/// Abgerundete Karte für das Einstellungsfenster (passt sich Hell/Dunkel an)
final class CardView: NSView {
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = 10; layer?.borderWidth = 1
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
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
        healStalePermissions()
        installEditMenu()
        migrateOldData()
        ensureConfig()
        firstRunLoginItem()
        let menu = NSMenu()
        menu.addItem(infoItem)
        menu.addItem(.separator())
        pauseItem.target = self
        menu.addItem(pauseItem)
        historyMenu.delegate = self
        let historyItem = NSMenuItem(title: tr("Verlauf", "History"), action: nil, keyEquivalent: "")
        historyItem.submenu = historyMenu
        menu.addItem(historyItem)
        menu.addItem(.separator())

        // ---- "Einstellungen" öffnet ein eigenes Fenster ----
        let settingsItem = NSMenuItem(title: tr("Einstellungen …", "Settings …"), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let made = NSMenuItem(title: tr("Made by sasa", "Made by sasa"), action: #selector(openSite), keyEquivalent: "")
        made.target = self
        menu.addItem(.separator())
        menu.addItem(made)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: tr("Beenden", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        item.button?.image = dot(.systemGray)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            self.refresh(); self.render()
            self.tick += 1
            if self.tick % 10 == 0, self.settingsWindow?.isVisible == true { self.refreshPermissionsUI() }   // Status live halten
        }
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

    // ---- Einstellungsfenster ------------------------------------------------------------------
    var settingsWindow: NSWindow?
    var tick = 0
    var refreshingUI = false
    let modelBox = NSComboBox()
    let claudeModels = ["claude-sonnet-5-6", "claude-opus-5-6", "claude-haiku-5-5", "claude-fable-5-2"]
    let openAIModels = ["gpt-6.3-astra"]
    let claudeDefault = "claude-sonnet-5-6", openAIDefault = "gpt-6.3-astra"
    let accMark = NSTextField(labelWithString: "●"), scrMark = NSTextField(labelWithString: "●")
    let accState = NSTextField(labelWithString: ""), scrState = NSTextField(labelWithString: "")
    let accBtn = NSButton(title: "", target: nil, action: nil), scrBtn = NSButton(title: "", target: nil, action: nil)
    let provPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let keyField = NSSecureTextField()
    let keyStatus = NSTextField(labelWithString: "")
    var scLabels: [UInt32: NSTextField] = [:]
    let loginCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let ledCheck = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    func lbl(_ t: String, bold: Bool = false) -> NSTextField {
        let f = NSTextField(labelWithString: t)
        if bold { f.font = .boldSystemFont(ofSize: 13) }
        return f
    }
    func flexSpacer() -> NSView {
        let v = NSView(); v.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal); return v
    }
    /// Zeile von links nach rechts. flex: hängt einen dehnbaren Rest an, damit alles links bleibt.
    func hrow(_ v: [NSView], flex: Bool = true) -> NSStackView {
        let r = NSStackView(views: flex ? v + [flexSpacer()] : v)
        r.orientation = .horizontal; r.spacing = 10; r.alignment = .centerY; r.distribution = .fill
        return r
    }

    @objc func openSettings() {
        if settingsWindow == nil { buildSettingsWindow() }
        refreshSettingsUI()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.makeFirstResponder(nil)   // kein Textfeld vorab im Fokus
    }

    func buildSettingsWindow() {
        provPopup.removeAllItems()
        provPopup.addItems(withTitles: ["Claude (Anthropic)", "OpenAI (ChatGPT)"])
        provPopup.target = self; provPopup.action = #selector(providerChanged)
        keyField.widthAnchor.constraint(equalToConstant: 190).isActive = true
        modelBox.widthAnchor.constraint(equalToConstant: 230).isActive = true
        modelBox.completes = true; modelBox.numberOfVisibleItems = 8
        modelBox.target = self; modelBox.action = #selector(modelChanged)
        modelBox.delegate = self
        let save = NSButton(title: tr("Speichern", "Save"), target: self, action: #selector(saveKey))
        keyStatus.font = .systemFont(ofSize: 11)
        accBtn.target = self; accBtn.action = #selector(openAccessibility)
        scrBtn.target = self; scrBtn.action = #selector(openScreenRecording)
        let restartBtn = NSButton(title: tr("Dot neu starten", "Restart Dot"), target: self, action: #selector(restartApp))
        loginCheck.title = tr("Beim Anmelden starten", "Start at login")
        loginCheck.target = self; loginCheck.action = #selector(toggleLogin)
        ledCheck.title = tr("Caps-Lock-LED blinken lassen", "Blink the Caps Lock LED")
        ledCheck.target = self; ledCheck.action = #selector(toggleLED)
        let cfgFile = NSButton(title: tr("Konfigurationsdatei im Texteditor öffnen", "Open config file in TextEdit"), target: self, action: #selector(openConfigFile))

        // --- kleine Bausteine ---
        func spacer() -> NSView { flexSpacer() }
        func name(_ t: String, _ w: CGFloat = 130) -> NSTextField {
            let f = lbl(t); f.widthAnchor.constraint(equalToConstant: w).isActive = true; return f
        }
        func sectionTitle(_ t: String) -> NSTextField {
            let f = lbl(t.uppercased()); f.font = .systemFont(ofSize: 11, weight: .semibold)
            f.textColor = .secondaryLabelColor; return f
        }
        func card(_ rows: [NSView]) -> NSView {
            let st = NSStackView(views: rows)
            st.orientation = .vertical; st.alignment = .width; st.spacing = 11
            st.edgeInsets = NSEdgeInsets(top: 13, left: 16, bottom: 13, right: 16)
            st.translatesAutoresizingMaskIntoConstraints = false
            let box = CardView()
            box.addSubview(st)
            NSLayoutConstraint.activate([
                st.topAnchor.constraint(equalTo: box.topAnchor), st.bottomAnchor.constraint(equalTo: box.bottomAnchor),
                st.leadingAnchor.constraint(equalTo: box.leadingAnchor), st.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                box.widthAnchor.constraint(equalToConstant: 472),
            ])
            return box
        }
        func shortcutRow(_ title: String, _ h: HK) -> NSView {
            let v = lbl(""); v.font = .systemFont(ofSize: 13, weight: .medium)
            scLabels[h.id] = v
            let b = NSButton(title: tr("Ändern …", "Change …"), target: self, action: #selector(changeShortcut(_:)))
            b.tag = Int(h.id)
            return hrow([name(title, 150), v, spacer(), b], flex: false)
        }
        func permRow(_ title: String, _ mark: NSTextField, _ state: NSTextField, _ btn: NSButton) -> NSView {
            state.widthAnchor.constraint(equalToConstant: 70).isActive = true
            return hrow([mark, name(title, 140), state, spacer(), btn], flex: false)
        }

        // --- Kopf mit Symbol, Name und Version ---
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.widthAnchor.constraint(equalToConstant: 52).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 52).isActive = true
        let title = lbl("Dot"); title.font = .systemFont(ofSize: 22, weight: .bold)
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        let sub = lbl(tr("Version ", "Version ") + ver + " · Made by sasa"); sub.textColor = .secondaryLabelColor
        let titles = NSStackView(views: [title, sub]); titles.orientation = .vertical; titles.alignment = .leading; titles.spacing = 1
        let header = hrow([icon, titles]); header.spacing = 14

        // --- Abschnitte ---
        let aiCard = card([
            hrow([name(tr("Anbieter", "Provider")), provPopup]),
            hrow([name(tr("Modell", "Model")), modelBox]),
            hrow([name(tr("API-Schlüssel", "API key")), keyField, save]),
            hrow([name(""), keyStatus]),
        ])
        let scCard = card([
            shortcutRow(tr("Frage beantworten", "Answer question"), hkAnswer),
            shortcutRow(tr("Bildschirm-Ausschnitt", "Screen selection"), hkShot),
            shortcutRow(tr("Pause an/aus", "Pause on/off"), hkPause),
        ])
        let hint = lbl(tr("Nach dem Erteilen einer Berechtigung nötig", "Needed after granting a permission"))
        hint.font = .systemFont(ofSize: 11); hint.textColor = .secondaryLabelColor
        let permCard = card([
            permRow(tr("Bedienungshilfen", "Accessibility"), accMark, accState, accBtn),
            permRow(tr("Bildschirmaufnahme", "Screen recording"), scrMark, scrState, scrBtn),
            hrow([hint, spacer(), restartBtn], flex: false),
        ])
        let generalCard = card([hrow([loginCheck]), hrow([ledCheck]), hrow([cfgFile])])

        let stack = NSStackView(views: [
            header,
            sectionTitle(tr("KI", "AI")), aiCard,
            sectionTitle(tr("Tastenkürzel", "Shortcuts")), scCard,
            sectionTitle(tr("Berechtigungen", "Permissions")), permCard,
            sectionTitle(tr("Allgemein", "General")), generalCard,
        ])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 24, right: 24)
        stack.setCustomSpacing(22, after: header)
        for c in [aiCard, scCard, permCard] { stack.setCustomSpacing(20, after: c) }

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 400),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = tr("Einstellungen", "Settings")
        w.isReleasedWhenClosed = false
        w.contentView = stack
        w.setContentSize(NSSize(width: 520, height: stack.fittingSize.height))
        w.center()
        settingsWindow = w
    }

    func refreshSettingsUI() {
        refreshingUI = true; defer { refreshingUI = false }
        let c = readConfig()
        let claude = ((c["provider"] as? String) ?? "openai").lowercased() == "anthropic"
        provPopup.selectItem(at: claude ? 0 : 1)
        let keyName = claude ? "anthropic_key" : "api_key"
        let prefix = claude ? "sk-ant-" : "sk-"
        keyField.placeholderString = prefix + "…"
        let modelKey = claude ? "anthropic_model" : "model"
        let defModel = claude ? claudeDefault : openAIDefault
        modelBox.removeAllItems()
        modelBox.addItems(withObjectValues: claude ? claudeModels : openAIModels)
        modelBox.placeholderString = defModel
        modelBox.stringValue = (c[modelKey] as? String) ?? defModel
        let valid = ((c[keyName] as? String) ?? "").hasPrefix(prefix)
        keyStatus.stringValue = valid ? tr("✓ Schlüssel gespeichert (zum Ersetzen neuen einfügen)", "✓ Key saved (paste a new one to replace it)")
                                      : tr("Noch kein Schlüssel gespeichert", "No key saved yet")
        keyStatus.textColor = valid ? .systemGreen : .systemOrange
        for h in [hkAnswer, hkShot, hkPause] { scLabels[h.id]?.stringValue = label(h) }
        loginCheck.state = SMAppService.mainApp.status == .enabled ? .on : .off
        ledCheck.state = ((c["led"] as? Bool) ?? false) ? .on : .off
        refreshPermissionsUI()
    }

    /// Zeigt grün/rot je Berechtigung; der Knopf öffnet die passende Systemeinstellung.
    func refreshPermissionsUI() {
        func set(_ mark: NSTextField, _ state: NSTextField, _ btn: NSButton, _ ok: Bool) {
            mark.textColor = ok ? .systemGreen : .systemRed
            state.stringValue = ok ? tr("erteilt", "granted") : tr("fehlt", "missing")
            state.textColor = ok ? .secondaryLabelColor : .systemRed
            btn.title = ok ? tr("Öffnen …", "Open …") : tr("Aktivieren …", "Enable …")
        }
        set(accMark, accState, accBtn, AXIsProcessTrusted())
        set(scrMark, scrState, scrBtn, CGPreflightScreenCaptureAccess())
    }

    /// Modell speichern (leer = Standard des Anbieters)
    @objc func modelChanged() {
        guard !refreshingUI else { return }
        let claude = provPopup.indexOfSelectedItem == 0
        let key = claude ? "anthropic_model" : "model"
        let v = modelBox.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var c = readConfig()
        if v.isEmpty { c.removeValue(forKey: key) } else { c[key] = v }
        writeConfig(c)
        refreshSettingsUI()
    }

    @objc func providerChanged() {
        var c = readConfig(); c["provider"] = provPopup.indexOfSelectedItem == 0 ? "anthropic" : "openai"; writeConfig(c)
        keyField.stringValue = ""; refreshSettingsUI()
    }

    @objc func saveKey() {
        let claude = provPopup.indexOfSelectedItem == 0
        let prefix = claude ? "sk-ant-" : "sk-"
        let key = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix(prefix) else {
            keyStatus.stringValue = tr("Das sieht nicht wie ein Schlüssel aus (beginnt mit \(prefix)). Nichts gespeichert.",
                                       "That doesn't look like a key (starts with \(prefix)). Nothing saved.")
            keyStatus.textColor = .systemRed
            return
        }
        var c = readConfig(); c[claude ? "anthropic_key" : "api_key"] = key; writeConfig(c)
        keyField.stringValue = ""; refreshSettingsUI()
    }

    @objc func changeShortcut(_ sender: NSButton) {
        switch sender.tag {
        case 1: changeAnswerHotKey()
        case 3: changeShotHotKey()
        default: changePauseHotKey()
        }
        refreshSettingsUI()
    }

    // ---- Berechtigungen (im Einstellungsfenster): Systemeinstellungen öffnen, neu starten ------
    func openSettingsPane(_ anchor: String) {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") { NSWorkspace.shared.open(u) }
    }
    // ---- Veraltete Berechtigungen reparieren -----------------------------------------------------
    // Dot ist ad hoc signiert: Mit jeder neuen oder neu installierten Programmdatei gilt eine alte
    // Freigabe nicht mehr, obwohl der Schalter in den Systemeinstellungen noch an ist. Dann sieht es
    // aus, als hätte Dot die Berechtigung, aber sie wirkt nicht. Lösung: den veralteten Eintrag löschen,
    // damit Dot sauber neu fragen kann.
    func resetPermission(_ service: String) {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", service, id]
        p.standardOutput = nil; p.standardError = nil
        try? p.run(); p.waitUntilExit()
    }

    /// Fingerabdruck der laufenden Programmdatei (ändert sich bei jeder neuen Version / Neuinstallation)
    func binaryFingerprint() -> String? {
        guard let url = Bundle.main.executableURL, let data = try? Data(contentsOf: url) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Beim ersten Start einer neuen Programmdatei: Fehlt die Berechtigung trotz eines Eintrags, löschen.
    func healStalePermissions() {
        guard let fp = binaryFingerprint() else { return }
        let d = UserDefaults.standard
        guard d.string(forKey: "binaryFingerprint") != fp else { return }   // gleiche Datei wie zuletzt: nichts tun
        if !AXIsProcessTrusted() { resetPermission("Accessibility") }
        if !CGPreflightScreenCaptureAccess() { resetPermission("ScreenCapture") }
        d.set(fp, forKey: "binaryFingerprint")
    }

    @objc func openAccessibility() {
        if !AXIsProcessTrusted() {
            resetPermission("Accessibility")   // veralteten Schalter entfernen, dann neu fragen
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
        openSettingsPane("Privacy_Accessibility")
    }
    @objc func openScreenRecording() {
        if !CGPreflightScreenCaptureAccess() {
            resetPermission("ScreenCapture")   // veralteten Schalter entfernen, dann neu fragen
            CGRequestScreenCaptureAccess()
        }
        openSettingsPane("Privacy_ScreenCapture")
    }
    @objc func restartApp() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    // ---- Verlauf (letzte 10 Fragen, geschrieben von dot-answer) -----------------------------
    let historyMenu = NSMenu()

    func loadHistory() -> [[String: Any]] {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent("history.json")),
              let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
        return arr
    }

    func rebuildHistory() {
        historyMenu.removeAllItems()
        let h = loadHistory()
        if h.isEmpty {
            let e = NSMenuItem(title: tr("Noch keine Fragen", "No questions yet"), action: nil, keyEquivalent: "")
            e.isEnabled = false; historyMenu.addItem(e); return
        }
        for (i, j) in h.enumerated() {
            let answer = (j["answer"] as? String) ?? ""
            let q = ((j["q"] as? String) ?? "").replacingOccurrences(of: "\n", with: " ")
            let uncertain = ((j["conf"] as? String) ?? "high") != "high"
            let shortQ = q.count > 44 ? String(q.prefix(44)) + "…" : q
            let shortA = answer.count > 20 ? String(answer.prefix(20)) + "…" : answer
            let mi = NSMenuItem(title: "\(shortA)\(uncertain ? "?" : "")  –  \(shortQ)", action: #selector(showHistoryEntry(_:)), keyEquivalent: "")
            mi.target = self; mi.tag = i
            mi.toolTip = q
            if uncertain { mi.image = dot(.systemOrange) }
            historyMenu.addItem(mi)
        }
    }

    @objc func showHistoryEntry(_ sender: NSMenuItem) {
        let h = loadHistory()
        guard sender.tag < h.count else { return }
        let j = h[sender.tag]
        let conf = (j["conf"] as? String) ?? "high"
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = tr("Antwort: ", "Answer: ") + ((j["answer"] as? String) ?? "") + (conf == "high" ? "" : " ?")
        var info = (j["q"] as? String) ?? ""
        if conf != "high" { info += "\n\n" + tr("Die KI war sich hier nicht sicher – bitte selbst prüfen.", "The AI was not sure here – please double-check.") }
        a.informativeText = info
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: tr("Frage kopieren", "Copy question"))
        if a.runModal() == .alertSecondButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString((j["q"] as? String) ?? "", forType: .string)
        }
    }

    /// Haken im Untermenü aktualisieren, bevor es aufgeht
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === historyMenu { rebuildHistory(); return }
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
    let hkShot   = HK(id: 3, name: "shot",   defCode: kVK_ANSI_S, defMods: controlKey | optionKey | cmdKey, defLabel: "⌃⌥⌘S")
    var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    let hotkeyItem = NSMenuItem(title: "", action: #selector(changeAnswerHotKey), keyEquivalent: "")
    let pauseHotkeyItem = NSMenuItem(title: "", action: #selector(changePauseHotKey), keyEquivalent: "")
    let shotHotkeyItem = NSMenuItem(title: "", action: #selector(changeShotHotKey), keyEquivalent: "")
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
            if hk.id == 2 { app.togglePause() } else if hk.id == 3 { app.runScreenshot() } else { app.runAnswer() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        apply(hkAnswer); apply(hkShot); apply(hkPause)
        pauseItem.target = self; pauseItem.state = paused ? .on : .off
    }

    func apply(_ h: HK) {
        if let r = hotKeyRefs[h.id] { UnregisterEventHotKey(r); hotKeyRefs[h.id] = nil }
        var ref: EventHotKeyRef?
        RegisterEventHotKey(code(h), mods(h), EventHotKeyID(signature: OSType(0x414E5457), id: h.id),
                            GetApplicationEventTarget(), 0, &ref)
        if let ref { hotKeyRefs[h.id] = ref }
        hotkeyItem.title = tr("Frage beantworten: ", "Answer question: ") + "\(label(hkAnswer))" + tr(" – ändern …", " – change …")
        shotHotkeyItem.title = tr("Bildschirm-Ausschnitt: ", "Screen selection: ") + "\(label(hkShot))" + tr(" – ändern …", " – change …")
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
    @objc func changeShotHotKey()   { capture(hkShot,   title: tr("Neues Kürzel für den Bildschirm-Ausschnitt", "New shortcut for screen selection")) }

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

    /// Startet dot-answer (mit Argumenten) und stellt danach Zwischenablage / Aufräumen wieder her.
    func startHelper(args: [String], restore old: String?, cleanup: (() -> Void)? = nil) {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/dot-answer")
        let exe = FileManager.default.isExecutableFile(atPath: bundled.path) ? bundled : dir.appendingPathComponent("dot-answer")
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        FileManager.default.createFile(atPath: dir.appendingPathComponent("log.txt").path, contents: nil)
        let log = try? FileHandle(forWritingTo: dir.appendingPathComponent("log.txt"))
        p.standardOutput = log; p.standardError = log
        p.terminationHandler = { _ in DispatchQueue.main.async {
            cleanup?()
            // Ursprüngliche Zwischenablage zurückgeben
            if let old = old { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(old, forType: .string) }
            self.loading = false; self.lastTime = 0; self.refresh(); self.render()
        } }
        do { try p.run() } catch { loading = false; cleanup?() }
    }

    func runAnswer() {
        guard !loading, !capturing, !paused else { NSSound.beep(); return }   // Pause: keine Anfrage senden
        loading = true
        copySelection { old in self.startHelper(args: [], restore: old) }
    }

    /// Bildschirm-Ausschnitt: Rahmen aufziehen (macOS-Auswahl), Bild an die KI schicken.
    /// Braucht die Bildschirmaufnahme-Berechtigung für Dot.
    var capturing = false
    func runScreenshot() {
        guard !loading, !capturing, !paused else { NSSound.beep(); return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = tr("Bildschirmaufnahme erlauben", "Allow screen recording")
            a.informativeText = tr("Für den Bildschirm-Ausschnitt braucht Dot die Berechtigung „Bildschirm- & Systemaudio-Aufnahme“. Erlaube Dot in den Systemeinstellungen, beende Dot danach über das Menü und öffne es neu.",
                                   "For screen selection Dot needs the “Screen & System Audio Recording” permission. Allow Dot in System Settings, then quit Dot from the menu and open it again.")
            a.addButton(withTitle: tr("Systemeinstellungen öffnen", "Open System Settings"))
            a.addButton(withTitle: tr("Abbrechen", "Cancel"))
            if a.runModal() == .alertFirstButtonReturn,
               let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) }
            return
        }
        capturing = true
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("dot-shot-\(UUID().uuidString).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", file.path]      // -i: Bereich wählen (Esc bricht ab), -x: ohne Ton
        p.terminationHandler = { _ in DispatchQueue.main.async {
            self.capturing = false
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
            guard size > 0 else { try? FileManager.default.removeItem(at: file); return }   // abgebrochen
            self.loading = true
            self.startHelper(args: ["--image", file.path], restore: nil) { try? FileManager.default.removeItem(at: file) }
        } }
        do { try p.run() } catch { capturing = false }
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
        } else if state == "uncertain" {
            shownColor = .systemOrange
            shownTitle = letter.isEmpty ? "" : " " + (letter.count > 24 ? String(letter.prefix(24)) + "…" : letter)
            infoItem.title = tr("Unsicher", "Not sure") + " (\(when)): \(msg)"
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
