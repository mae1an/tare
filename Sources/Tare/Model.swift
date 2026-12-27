import AppKit
import Combine
import UniformTypeIdentifiers
import TareCore
import QuartzCore

struct Options {
    var demo: DemoKind?
    var shot: String?
    var shotAt = 3.0
    var size: CGSize?
    /// `--tour 1` or `--tour 2` opens the onboarding on that screen.
    var tour: Int?
    /// `--dark 1`. Every option takes a value, or AppKit reads the next one as a file to open.
    var dark = false
    var keys: [(t: Double, key: String)] = []

    init(_ args: [String]) {
        func after(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        }
        demo = after("--demo").flatMap(DemoKind.init)
        shot = after("--shot")
        dark = after("--dark") != nil
        tour = after("--tour").flatMap(Int.init)
        shotAt = after("--at").flatMap(Double.init) ?? 3
        if let s = after("--size")?.split(separator: "x").compactMap({ Double($0) }), s.count == 2 { size = CGSize(width: s[0], height: s[1]) }
        keys = after("--keys")?.split(separator: ",").compactMap {
            let p = $0.split(separator: ":")
            return p.count == 2 ? Double(p[0]).map { t in (t, String(p[1])) } : nil
        } ?? []
    }
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()
    static let traceSeconds = 12.0

    // Shown
    @Published private(set) var step: Guide.Step = .asleep
    @Published private(set) var grams: Float = 0
    @Published private(set) var info = PadInfo()
    @Published private(set) var choices: [PadChoice] = []
    @Published private(set) var pickedPad: Int?
    @Published private(set) var touching = false
    @Published private(set) var awake = false
    @Published private(set) var pointerLocked = false
    @Published private(set) var demo: DemoKind?
    @Published private(set) var list: [Weighing] = []
    @Published private(set) var notice: String?
    @Published var calibrating = false
    @Published var showList = true { didSet { defaults.set(showList, forKey: "showReceipt") } }
    @Published var showInfo = false
    @Published var askClear = false
    @Published var touring = false

    // Settings
    @Published private(set) var unit: WeightUnit
    @Published private(set) var factor: Float
    @Published var sound: Bool { didSet { defaults.set(sound, forKey: "sound") } }
    @Published var autoLock: Bool { didSet { defaults.set(autoLock, forKey: "autoLock") } }
    @Published var onTop: Bool { didSet { defaults.set(onTop, forKey: "onTop"); applyLevel() } }

    // Read on every frame by the drawings, without going through SwiftUI.
    /// What the dial shows: it follows the weight like a spring.
    private(set) var dial: Double = 0
    private var dialSpeed = 0.0
    private var tourChecked = false
    private var lastTick = 0.0
    private(set) var contacts: [Contact] = []
    private(set) var load: SIMD2<Float>?
    private(set) var trace: [(t: Double, g: Float)] = []
    let options = Options(Array(CommandLine.arguments.dropFirst()))

    private let defaults = UserDefaults.standard
    private let store = Store()
    private var guide: Guide
    private var log: SessionLog?
    private var realList: [Weighing] = []
    private var timer: Timer?
    private let started = CACurrentMediaTime()
    private var demoStart = 0.0
    private var lastFrame = -Double.infinity
    private var lastBusy = 0.0
    private var kept = 0
    private var manualLock = false
    private var autoLocked = false
    private var freed = false
    private var noticeTask: Task<Void, Never>?
    private var script: [(t: Double, key: String)] = []

    private init() {
        defaults.register(defaults: ["sound": true, "autoLock": true, "factor": 1.0, "showReceipt": true])
        let f = Float(defaults.double(forKey: "factor"))
        let start = Calibration.isValid(f) ? f : 1
        factor = start
        unit = defaults.string(forKey: "unit").flatMap(WeightUnit.init) ?? .gram
        sound = defaults.bool(forKey: "sound")
        autoLock = defaults.bool(forKey: "autoLock")
        onTop = defaults.bool(forKey: "onTop")
        guide = Guide(factor: start)
        showList = defaults.bool(forKey: "showReceipt")
        realList = store.loadList()
        list = realList
        script = options.keys
        if let d = options.demo { setDemo(d) } else { log = SessionLog(folder: store.folder); Sensor.shared.start() }
        schedule(1 / 60)
    }

    var feels: Bool { info.force == .yes }
    var steady: Bool { if feels, case .done = step { true } else { false } }
    var sensed: Float { guide.sensed }
    var folder: URL { store.folder }

    // MARK: Heartbeat

    private func schedule(_ interval: Double) {
        guard timer?.timeInterval != interval else { return }
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { Model.shared.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        while let k = script.first, now - started >= k.t {
            script.removeFirst()
            perform(k.key)
        }

        var frames: [Frame]
        if let demo {
            let s = demo.scene(at: Float(now - demoStart))
            frames = [Frame(t: now, grams: demo == .none ? 0 : s.grams, contacts: s.contacts, centre: s.centre, detail: "")]
        } else {
            let d = Sensor.shared.drain()
            frames = d.frames
            if info != d.info { info = d.info }
            if choices != d.choices { choices = d.choices }
        }

        if frames.isEmpty {
            // An empty trackpad sends nothing: after half a second it is asleep.
            if now - lastFrame > 0.5 {
                contacts = []
                if feels { guide.update(t: now, plate: 0, contacts: []) }
            }
        } else {
            var lines: [(Frame, Guide.Step, Float)] = []
            for f in frames {
                contacts = f.contacts
                if feels {
                    guide.update(t: f.t, plate: f.grams, contacts: f.contacts)
                    locate(f)
                }
                if log != nil { lines.append((f, guide.step, guide.grams)) }
            }
            log?.write(lines, since: started)
            lastFrame = now
        }

        if guide.kept != kept {
            kept = guide.kept
            record(guide.grams)
        }
        let g = feels ? guide.grams : 0
        if grams != g { grams = g }
        if step != guide.step { step = guide.step }
        if touching != !contacts.isEmpty { touching = !contacts.isEmpty }

        trace.append((now, g))
        while let f = trace.first, now - f.t > Self.traceSeconds { trace.removeFirst() }

        let step4 = min(max(now - lastTick, 0.001), 0.05) / 4
        lastTick = now
        for _ in 0..<4 {
            dialSpeed += ((Double(g) - dial) * 170 - dialSpeed * 15) * step4
            dial += dialSpeed * step4
        }

        // First launch, on a trackpad that can weigh. Never while taking test pictures.
        if window != nil, !tourChecked, feels {
            tourChecked = true
            touring = options.tour != nil || (demo == nil && options.shot == nil && !defaults.bool(forKey: "toured"))
        }

        // Smooth while something happens, nearly idle otherwise.
        if touching || step == .weighing { lastBusy = now }
        let busy = now - lastBusy < Self.traceSeconds || abs(dialSpeed) > 0.05 || !script.isEmpty || demo != nil && now - demoStart < 20
        if awake != busy { awake = busy }
        schedule(busy ? 1 / 60 : 1 / 20)

        holdPointer()
    }

    private func locate(_ f: Frame) {
        switch guide.step {
        case .weighing, .done:
            if let c = f.centre, let finger = f.contacts.first(where: \.isNearEdge),
               let at = guide.objectAt(centre: c, finger: SIMD2(finger.x, finger.y)) {
                load = load.map { $0 + (at - $0) * 0.25 } ?? at
            }
        default: load = nil
        }
    }

    // MARK: Weights

    private func record(_ grams: Float) {
        list.insert(Weighing(grams: grams), at: 0)
        persist()
        if sound { Chime.play(grams: grams) }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "Weight kept: \(unit.format(grams)) \(unit.name)",
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func persist() {
        guard demo == nil else { return }
        realList = list
        do { try store.save(list) } catch { say("The receipt could not be saved. It will last until you quit.") }
    }

    func rename(_ id: UUID, _ name: String) {
        guard let i = list.firstIndex(where: { $0.id == id }), list[i].name != name else { return }
        list[i].name = name
        persist()
    }

    func remove(_ id: UUID) {
        list.removeAll { $0.id == id }
        persist()
    }

    func clearList() {
        list = []
        persist()
    }

    func copyWeight() {
        guard steady else { return say("No weight to copy yet.") }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(unit.format(grams)) \(unit.symbol)", forType: .string)
        say("Copied \(unit.format(grams)) \(unit.symbol)")
    }

    func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Tare receipt.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        freePointer()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // The byte order mark makes Excel read accents correctly.
            try Data(("\u{FEFF}" + CSVExport.text(list)).utf8).write(to: url, options: .atomic)
            say("Receipt exported.")
        } catch {
            say("Export failed: \(error.localizedDescription)")
        }
    }

    // MARK: Actions

    func tare() { if feels { guide.tare(); load = nil } }

    func next() {
        guide.tare()
        load = nil
    }

    func setUnit(_ u: WeightUnit) {
        unit = u
        if demo == nil { defaults.set(u.rawValue, forKey: "unit") }
    }

    func startCalibration() {
        guard feels else { return }
        freePointer()
        calibrating = true
    }

    func calibrate(known: Float?) throws {
        try guide.calibrate(known: known ?? 0)
        factor = guide.factor
        if demo == nil { defaults.set(Double(factor), forKey: "factor") }
        // The newest line is the object that just served as the reference.
        if !list.isEmpty { list[0].grams = guide.grams; persist() }
        calibrating = false
        say("Calibrated. This is remembered for next time.")
    }

    func resetCalibration() {
        guide.factor = 1
        factor = 1
        if demo == nil { defaults.set(1.0, forKey: "factor") }
        calibrating = false
        say("Calibration cleared.")
    }

    func setDemo(_ kind: DemoKind?) {
        if demo == nil, kind != nil {
            realList = list
            Sensor.shared.stop()
        } else if demo != nil, kind == nil {
            Sensor.shared.start()
            if log == nil { log = SessionLog(folder: store.folder) }
        }
        demo = kind
        demoStart = CACurrentMediaTime()
        factor = kind == nil ? { let f = Float(defaults.double(forKey: "factor")); return Calibration.isValid(f) ? f : 1 }() : 1
        guide = Guide(factor: factor)
        kept = 0
        load = nil
        contacts = []
        trace = []
        list = kind == nil ? realList : []
        info = kind == nil ? PadInfo() : PadInfo(force: kind == DemoKind.none ? .no : .yes, facts: ["Simulated trackpad. These numbers are not real."])
    }

    func pick(pad: Int?) {
        pickedPad = pad
        guide = Guide(factor: factor)
        kept = 0
        load = nil
        Sensor.shared.choose(pad)
    }

    func say(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { notice = nil } }
    }

    func toggleFullScreen() { window?.toggleFullScreen(nil) }

    weak var window: NSWindow? { didSet { applyLevel(); if demo != nil { demoStart = CACurrentMediaTime() } } }
    private func applyLevel() { window?.level = onTop ? .floating : .normal }

    /// Single-key shortcuts. True when the key did something.
    @discardableResult
    func perform(_ key: String) -> Bool {
        switch key.lowercased() {
        case " ", "space": tare()
        case "u": setUnit(unit.next)
        case "c": startCalibration()
        case "l": togglePointer()
        case "r": next()
        case "f": toggleFullScreen()
        case "h": showList.toggle()
        case "i": showInfo.toggle()
        case "esc": freePointer()
        default: return false
        }
        return true
    }

    /// The onboarding is over, finished or skipped.
    func endTour() {
        touring = false
        if options.tour == nil { defaults.set(true, forKey: "toured") }
    }

    // MARK: Pointer

    func togglePointer() {
        manualLock.toggle()
        if !manualLock { freed = true }
        holdPointer()
    }

    func freePointer() {
        manualLock = false
        freed = true
        holdPointer()
    }

    /// The pointer is held when asked, or by itself during a weighing.
    private func holdPointer() {
        let weighing = feels && demo == nil && step == .weighing
        if !weighing && !touching { freed = false }
        autoLocked = autoLock && weighing && !freed
        let front = NSApp?.isActive == true && window?.isKeyWindow == true
        if !front { manualLock = false }
        let hold = front && (manualLock || autoLocked)
        guard hold != pointerLocked else { return }
        pointerLocked = hold
        CGAssociateMouseAndMouseCursorPosition(hold ? 0 : 1)
        if hold { NSCursor.hide() } else { NSCursor.unhide() }
    }
}
