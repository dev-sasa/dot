// dot-answer – Hilfsprogramm von Dot. Liest eine Frage (Zwischenablage oder Bild), fragt die KI,
// schreibt Status + Verlauf und lässt optional die Caps-Lock-LED blinken (A=1x, B=2x ...).
//
// Aufruf:  dot-answer                  (liest die Zwischenablage)
//          dot-answer B                (direkt ein Buchstabe)
//          dot-answer --image foto.png (Frage als Bild, z. B. Bildschirm-Ausschnitt)
import Cocoa
import CryptoKit
import IOKit
import IOKit.hid

/// Sprache folgt der Mac-Systemsprache: Deutsch, sonst Englisch
func tr(_ de: String, _ en: String) -> String {
    (Locale.preferredLanguages.first ?? "en").hasPrefix("de") ? de : en
}

let onTime: useconds_t = 350_000
let offTime: useconds_t = 300_000

func openHID() -> io_connect_t? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
    guard service != 0 else { return nil }
    var conn: io_connect_t = 0
    let r = IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &conn)
    IOObjectRelease(service)
    return r == KERN_SUCCESS ? conn : nil
}

func setCaps(_ conn: io_connect_t, _ on: Bool) {
    IOHIDSetModifierLockState(conn, Int32(kIOHIDCapsLockState), on)
}

func getCaps(_ conn: io_connect_t) -> Bool {
    var state = false
    IOHIDGetModifierLockState(conn, Int32(kIOHIDCapsLockState), &state)
    return state
}

/// Findet den Antwortbuchstaben im Text.
func extractLetter(_ text: String) -> Character? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return nil }
    let patterns = [
        // "Antwort: B", "Answer: C", "Richtig ist D", "Lösung: A"
        #"(?i)(?:antwort|answer|lösung|loesung|richtig(?:e antwort)?(?: ist)?|correct(?: answer)?(?: is)?)\W{0,6}\(?([A-Za-z])\b"#,
        // Zeile beginnt mit "B)" "B." "B:" oder "**B**"
        #"(?m)^\W{0,4}([A-Za-z])[\)\.\:]"#,
        #"(?m)^\W{0,4}([A-Z])\W{0,4}$"#,
    ]
    for p in patterns {
        if let re = try? NSRegularExpression(pattern: p),
           let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range(at: 1), in: t) {
            return Character(t[r].uppercased())
        }
    }
    if t.count == 1, let c = t.first, c.isLetter { return Character(c.uppercased()) }
    return nil
}


// ---- Status für das Menüleisten-Symbol -----------------------------------------------
func writeStatus(_ state: String, _ message: String, letter: String = "") {
    let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Dot")
    let obj: [String: Any] = ["state": state, "message": message, "letter": letter,
                              "time": Date().timeIntervalSince1970]
    if let data = try? JSONSerialization.data(withJSONObject: obj) {
        try? data.write(to: dir.appendingPathComponent("status.json"))
    }
}


// ---- Verlauf (letzte 10 Fragen; erkennt auch doppelte Fragen) -------------------------
let supportDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Dot")
func normalized(_ q: String) -> String {
    q.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}
func sha256Hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

struct HistoryEntry { var key: String; var q: String; var answer: String; var conf: String; var time: Double }
let historyURL = supportDir.appendingPathComponent("history.json")

func history() -> [HistoryEntry] {
    guard let d = try? Data(contentsOf: historyURL),
          let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }
    return arr.compactMap { j in
        guard let k = j["key"] as? String, let q = j["q"] as? String, let a = j["answer"] as? String else { return nil }
        return HistoryEntry(key: k, q: q, answer: a, conf: (j["conf"] as? String) ?? "high", time: (j["time"] as? Double) ?? 0)
    }
}
func addHistory(key: String, q: String, answer: String, conf: String) {
    var h = history().filter { $0.key != key }
    h.insert(HistoryEntry(key: key, q: String(q.prefix(1500)), answer: answer, conf: conf, time: Date().timeIntervalSince1970), at: 0)
    let arr = h.prefix(10).map { ["key": $0.key, "q": $0.q, "answer": $0.answer, "conf": $0.conf, "time": $0.time] as [String: Any] }
    if let d = try? JSONSerialization.data(withJSONObject: arr) { try? d.write(to: historyURL) }
}

// ---- Bild-Eingabe --------------------------------------------------------------------
struct ImageInput { let data: Data; let mime: String }
func loadImage(_ path: String) -> ImageInput? {
    guard var data = try? Data(contentsOf: URL(fileURLWithPath: path)), !data.isEmpty else { return nil }
    var mime = "image/png"
    // Sehr große Bilder als JPEG verkleinern (API-Limit pro Bild ~5 MB)
    if data.count > 3_500_000, let rep = NSBitmapImageRep(data: data),
       let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) { data = jpg; mime = "image/jpeg" }
    return ImageInput(data: data, mime: mime)
}

// ---- Eingabe: Argument, Bild oder Zwischenablage ---------------------------------------
var imagePath: String? = nil
if let i = CommandLine.arguments.firstIndex(of: "--image"), i + 1 < CommandLine.arguments.count {
    imagePath = CommandLine.arguments[i + 1]
}
let directArgs = imagePath == nil && CommandLine.arguments.count > 1   // z. B. "B"
let raw: String = imagePath != nil ? "" : (directArgs
    ? CommandLine.arguments[1...].joined(separator: " ")
    : (NSPasteboard.general.string(forType: .string) ?? ""))

// ---- KI-Anfrage --------------------------------------------------------------------------
// Konfiguration: ~/Library/Application Support/Dot/config.json
struct Config: Decodable {
    var provider: String?        // "anthropic" (Claude) oder "openai"
    var api_key: String?         // OpenAI-Schlüssel (sk-...)
    var model: String?           // OpenAI-Modell
    var anthropic_key: String?   // Anthropic-Schlüssel (sk-ant-...)
    var anthropic_model: String?
    var useClaude: Bool { (provider ?? "openai").lowercased() == "anthropic" }
}

func loadConfig() -> Config? {
    let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Dot/config.json")
    guard let data = try? Data(contentsOf: url),
          let cfg = try? JSONDecoder().decode(Config.self, from: data) else { return nil }
    if cfg.useClaude { return (cfg.anthropic_key ?? "").hasPrefix("sk-ant-") ? cfg : nil }
    return (cfg.api_key ?? "").hasPrefix("sk-") ? cfg : nil
}

let systemPrompt = """
Du bekommst eine Frage, als Text oder als Bild. Es kann eine Multiple-Choice-Frage mit beliebig vielen Antwortoptionen sein oder eine Frage ohne Optionen.

Bei Optionen: Es kann eine oder mehrere richtige Antworten geben (zum Beispiel steht "zwei richtige Antworten" in der Frage). Haben die Optionen keine Buchstaben, nummeriere sie in der Reihenfolge, in der sie stehen, als A, B, C, D, ... Als Antwort gibst du die Buchstaben aller richtigen Optionen an, alphabetisch sortiert und durch Kommas getrennt (zum Beispiel: B, C).
Ohne Optionen (Freitext- oder Zahleneingabe): Gib nur die Antwort selbst an, so kurz wie möglich und exakt im verlangten Format (bei Zahlen nur die Zahl, ohne Tausenderpunkt, ohne Einheit, außer die Frage verlangt es).

Antworte in genau zwei Zeilen und sonst nichts:
ANSWER: <die Antwort wie oben beschrieben>
CONFIDENCE: <high, medium oder low>

CONFIDENCE ist low, wenn du raten musst oder die Frage unklar, unvollständig oder mehrdeutig ist (zum Beispiel ein schlecht lesbares Bild), medium, wenn du dir nicht ganz sicher bist, sonst high.
"""

/// Zerlegt die zweizeilige KI-Antwort. Fehlt das Format, gilt der ganze Text als Antwort (Sicherheit: high).
func parseReply(_ text: String) -> (answer: String, confidence: String) {
    var answer: String?, conf = "high"
    for line in text.split(whereSeparator: \.isNewline) {
        let l = line.trimmingCharacters(in: .whitespaces)
        let lower = l.lowercased()
        if lower.hasPrefix("answer:") { answer = String(l.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
        else if lower.hasPrefix("confidence:") {
            let v = String(l.dropFirst(11)).trimmingCharacters(in: .whitespaces).lowercased()
            conf = ["low", "medium"].contains(where: { v.hasPrefix($0) }) ? (v.hasPrefix("low") ? "low" : "medium") : "high"
        }
    }
    return (answer ?? text, conf)
}

func send(_ req: URLRequest, extract: @escaping ([String: Any]) -> String?) -> String? {
    var result: String?
    let sem = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: req) { data, _, err in
        defer { sem.signal() }
        if let err = err { fputs("API-Fehler: \(err.localizedDescription)\n", stderr); return }
        guard let data = data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let e = json["error"] as? [String: Any] {
            fputs("API-Fehler: \(e["message"] ?? "unbekannt")\n", stderr); return
        }
        result = extract(json)
    }.resume()
    sem.wait()
    return result
}

let imagePromptText = "Das Bild zeigt eine Frage, gegebenenfalls mit Antwortoptionen. Beantworte sie."

func askOpenAI(text: String, image: ImageInput?, cfg: Config) -> String? {
    var req = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
    req.httpMethod = "POST"; req.timeoutInterval = 90
    req.setValue("Bearer \(cfg.api_key ?? "")", forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    var body: [String: Any] = ["model": cfg.model ?? "gpt-6.3-astra", "instructions": systemPrompt]
    if let image {
        body["input"] = [["role": "user", "content": [
            ["type": "input_text", "text": imagePromptText],
            ["type": "input_image", "image_url": "data:\(image.mime);base64,\(image.data.base64EncodedString())"],
        ]]]
    } else { body["input"] = text }
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)
    return send(req) { json in
        var out: String?
        for item in (json["output"] as? [[String: Any]]) ?? [] {
            for c in (item["content"] as? [[String: Any]]) ?? [] {
                if let t = c["text"] as? String { out = (out ?? "") + t }
            }
        }
        return out
    }
}

func askClaude(text: String, image: ImageInput?, cfg: Config) -> String? {
    var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
    req.httpMethod = "POST"; req.timeoutInterval = 90
    req.setValue(cfg.anthropic_key ?? "", forHTTPHeaderField: "x-api-key")
    req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
    req.setValue("application/json", forHTTPHeaderField: "content-type")
    let content: Any = image.map { img in
        [["type": "image", "source": ["type": "base64", "media_type": img.mime, "data": img.data.base64EncodedString()]],
         ["type": "text", "text": imagePromptText]] as [[String: Any]]
    } ?? text
    req.httpBody = try? JSONSerialization.data(withJSONObject: [
        "model": cfg.anthropic_model ?? "claude-sonnet-5-6", "max_tokens": 4096,
        "system": systemPrompt,
        "messages": [["role": "user", "content": content]],
    ] as [String: Any])
    return send(req) { json in
        var out: String?
        for c in (json["content"] as? [[String: Any]]) ?? [] {
            if let t = c["text"] as? String { out = (out ?? "") + t }
        }
        return out
    }
}

// Kurzer Text mit Buchstaben = schon die Antwort. Sonst: Frage (Text oder Bild) -> KI.
var input = raw
var apiFailed = false
var confidence = "high"
let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
let looksLikeAnswer = trimmed.count <= 20 && extractLetter(trimmed) != nil

var imageInput: ImageInput? = nil
if let path = imagePath {
    imageInput = loadImage(path)
    if imageInput == nil {
        fputs("Bild konnte nicht gelesen werden.\n", stderr)
        writeStatus("error", tr("Bild konnte nicht gelesen werden", "Could not read the image"))
        exit(1)
    }
}
let isQuestion = !directArgs && (imageInput != nil || (!looksLikeAnswer && !trimmed.isEmpty))
let questionKey = imageInput.map { "img:" + sha256Hex($0.data) } ?? normalized(trimmed)
let questionText = imageInput != nil ? tr("[Bildschirm-Ausschnitt]", "[Screen selection]") : trimmed

func confLabel(_ c: String) -> String { c == "low" ? tr("niedrig", "low") : tr("mittel", "medium") }

if isQuestion {
    // Gleiche Frage schon im Verlauf (letzte 10)? Dann nicht nochmal senden.
    if let hit = history().first(where: { $0.key == questionKey }) {
        let shown = hit.answer + (hit.conf == "high" ? "" : "?")
        print("Doppelte Frage – nicht erneut gesendet. Letzte Antwort: \(shown)")
        writeStatus("duplicate", tr("Gleiche Frage nochmal – nicht erneut gesendet. Letzte Antwort: ", "Same question again – not sent. Last answer: ") + shown, letter: shown)
        exit(0)
    }
    if let cfg = loadConfig() {
        let reply = cfg.useClaude ? askClaude(text: trimmed, image: imageInput, cfg: cfg)
                                  : askOpenAI(text: trimmed, image: imageInput, cfg: cfg)
        if let reply {
            let p = parseReply(reply); input = p.answer; confidence = p.confidence
        } else {
            fputs("Keine Antwort von der KI erhalten (Schlüssel/Guthaben/Modell prüfen).\n", stderr)
            apiFailed = true
            writeStatus("error", tr("KI hat nicht geantwortet (Schlüssel/Guthaben prüfen)", "AI did not respond (check key/credit)"))
        }
    } else {
        fputs("Kein gültiger API-Schlüssel in config.json.\n", stderr)
        apiFailed = true
        writeStatus("error", tr("Kein gültiger API-Schlüssel in config.json", "No valid API key in config.json"))
    }
}

/// Ergebnis melden: grün (sicher) oder orange mit "?" (unsicher) und im Verlauf merken
func report(_ shown: String) {
    if confidence != "high" {
        writeStatus("uncertain", tr("Unsicher (\(confLabel(confidence))) – bitte prüfen. Letzte Antwort: ", "Not sure (\(confLabel(confidence))) – please double-check. Last answer: ") + shown, letter: shown + "?")
    } else {
        writeStatus("ok", tr("Letzte Antwort: ", "Last answer: ") + shown, letter: shown)
    }
    if isQuestion { addHistory(key: questionKey, q: questionText, answer: shown, conf: confidence) }
}

/// Alle Antwortbuchstaben im Text (A=1 ... Z=26), sortiert und ohne Doppelte.
func extractLetters(_ text: String) -> [Int] {
    var found = Set<Int>()
    if let re = try? NSRegularExpression(pattern: #"(?<![A-Za-zÄÖÜäöüß])[A-Z](?![A-Za-zÄÖÜäöüß])"#) {
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let r = Range(m.range, in: text), let a = text[r].unicodeScalars.first?.value { found.insert(Int(a) - 64) }
        }
    }
    if found.isEmpty, let l = extractLetter(text), let a = l.asciiValue { found.insert(Int(a) - 64) }
    return found.filter { (1...26).contains($0) }.sorted()
}

var groups: [Int] = [1]
if !apiFailed, isQuestion {
    // Freitext-Antwort (z. B. Zahl) statt Buchstaben: direkt anzeigen
    let a = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let lettersOnly = a.range(of: #"^[A-Z]([\s,;&/]+(und|and)?\s*[A-Z])*\.?$"#, options: .regularExpression) != nil
    if !a.isEmpty, !lettersOnly {
        print("Freitext-Antwort: \(a) (Sicherheit: \(confidence))")
        report(a)
        exit(0)
    }
}
if !apiFailed {
    // Direkter Text ("Antwort: B") -> einzelner Buchstabe; KI-Antwort ("B, C") -> mehrere möglich
    let letters = isQuestion ? extractLetters(input)
                : (extractLetter(input).flatMap { $0.asciiValue }.map { [Int($0) - 64] } ?? [])
    guard !letters.isEmpty else {
        fputs("Kein Antwortbuchstabe gefunden.\n", stderr)
        writeStatus("error", tr("Kein Antwortbuchstabe gefunden", "No answer letter found"))
        exit(1)
    }
    groups = letters
    let names = letters.map { String(UnicodeScalar(UInt8($0 + 64))) }.joined(separator: ", ")
    print("Antwort \(names) (Sicherheit: \(confidence)) → \(letters.map { "\($0)x" }.joined(separator: ", ")) blinken")
    report(names)
} else {
    print("Fehler → LED 5 Sekunden durchgehend an")
}
// LED nur, wenn in config.json "led": true steht (Standard: aus, Anzeige nur in der Menüleiste)
let ledEnabled: Bool = {
    let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Dot/config.json")
    guard let d = try? Data(contentsOf: url),
          let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
    return (j["led"] as? Bool) ?? false
}()
if !ledEnabled { exit(apiFailed ? 4 : 0) }
// Bei Fehler: ein einziges langes Leuchten (5 s) statt Blinken
let onDur: useconds_t = apiFailed ? 5_000_000 : onTime
let groupGap: useconds_t = 1_500_000

// LED direkt ansteuern (ohne Caps Lock umzuschalten)
let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                                    kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard] as CFDictionary)
IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
let devices = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []

var leds: [(IOHIDDevice, IOHIDElement)] = []
for d in devices {
    let match = [kIOHIDElementUsagePageKey: kHIDPage_LEDs,
                 kIOHIDElementUsageKey: kHIDUsage_LED_CapsLock] as CFDictionary
    if let els = IOHIDDeviceCopyMatchingElements(d, match, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] {
        for e in els { leds.append((d, e)) }
    }
}

func setLED(_ on: Bool) -> Bool {
    var ok = false
    for (d, e) in leds {
        let v = IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, e, 0, on ? 1 : 0)
        if IOHIDDeviceSetValue(d, e, v) == kIOReturnSuccess { ok = true }
    }
    return ok
}

/// Wartet und lässt dabei die Run Loop laufen (nötig für den Event-Tap).
func pause(_ us: useconds_t) {
    CFRunLoopRunInMode(.defaultMode, Double(us) / 1_000_000, false)
}

/// Entfernt während des Blinkens das Caps-Lock-Flag aus Tastendrücken,
/// damit nichts großgeschrieben wird. Braucht die Bedienungshilfen-Berechtigung;
/// ohne sie wird trotzdem geblinkt.
func startNoCapsFilter() -> CFMachPort? {
    guard AXIsProcessTrusted() else {
        fputs("Hinweis: Ohne Bedienungshilfen-Berechtigung kann beim Blinken kurz Großschreibung aktiv sein.\n", stderr)
        return nil
    }
    let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
    let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
    guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                      options: .defaultTap, eventsOfInterest: mask,
                                      callback: { _, _, event, _ in
        var f = event.flags; f.remove(.maskAlphaShift); event.flags = f
        return Unmanaged.passUnretained(event)
    }, userInfo: nil) else { return nil }
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return tap
}

if leds.isEmpty {
    // Eingebaute Mac-Tastatur: Die LED hängt direkt am Caps-Lock-Status.
    // Caps Lock kurz umschalten, Großschreibung per Filter unterdrücken, danach zurücksetzen.
    guard let conn = openHID() else { fputs("Konnte Tastatur-Dienst nicht öffnen.\n", stderr); writeStatus("error", tr("Tastatur-Dienst nicht erreichbar", "Keyboard service unavailable")); exit(2) }
    let tap = startNoCapsFilter()
    let original = getCaps(conn)
    setCaps(conn, false); pause(600_000)
    for (gi, n) in groups.enumerated() {
        if gi > 0 { pause(groupGap) }
        for _ in 0..<n {
            setCaps(conn, true);  pause(onDur)
            setCaps(conn, false); pause(offTime)
        }
    }
    setCaps(conn, original)
    pause(100_000)
    if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
    IOServiceClose(conn)
    exit(0)
}
_ = setLED(false)
usleep(600_000)
var worked = false
for (gi, n) in groups.enumerated() {
    if gi > 0 { usleep(groupGap) }
    for _ in 0..<n {
        if setLED(true) { worked = true }
        usleep(onDur)
        _ = setLED(false)
        usleep(offTime)
    }
}
if !worked { fputs("LED ließ sich nicht setzen.\n", stderr); exit(3) }
