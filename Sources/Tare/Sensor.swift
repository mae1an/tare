import Foundation
import TareCore
import QuartzCore

struct Frame {
    var t: Double
    var grams: Float
    var contacts: [Contact]
    var centre: SIMD2<Float>?
    /// The driver's own words about this frame, for the session log.
    var detail: String
}

struct PadInfo: Equatable {
    enum Force { case looking, yes, no, noPad }
    var force: Force = .looking
    var facts: [String] = []
    var aspect: Float = 1.6
}

struct PadChoice: Identifiable, Equatable {
    var id: Int
    var name: String
}

/// Apple's private multitouch driver, loaded at run time.
final class Sensor: @unchecked Sendable {
    static let shared = Sensor()

    private typealias Device = UnsafeMutableRawPointer
    private typealias TouchFn = @convention(c) (Device, UnsafeRawPointer?, Int32, Double, Int32) -> Void
    private typealias ForceFn = @convention(c) (Device, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias Ask = @convention(c) (Device) -> Bool

    // Field offsets in the driver's structures.
    private enum Touch { static let id = 16, state = 20, x = 32, y = 36, grams = 52, major = 60, size = 96 }
    private enum Plate { static let x = 16, y = 20, force = 32 }

    private let lock = NSLock()
    private var queue: [Frame] = []
    private var info = PadInfo()
    private var choices: [PadChoice] = []
    private var current: Device?
    private var fuse = Fuse()
    private var contacts: [Contact] = []
    private var centre: SIMD2<Float>?
    private var touchLog = ""
    private var lastTouch = 0.0

    private let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)
    private var devices: CFArray?
    private let work = DispatchQueue(label: "tare.sensor")
    private var watch: DispatchSourceTimer?
    private var wanted: Int?
    private var demo = false

    private func symbol<T>(_ name: String, _: T.Type) -> T? {
        guard let handle, let p = dlsym(handle, name) else { return nil }
        return unsafeBitCast(p, to: T.self)
    }

    // MARK: App side

    func drain() -> (frames: [Frame], info: PadInfo, choices: [PadChoice]) {
        lock.withLock {
            defer { queue.removeAll(keepingCapacity: true) }
            return (queue, info, choices)
        }
    }

    func start() {
        work.async { [self] in
            demo = false
            connect()
            let timer = DispatchSource.makeTimerSource(queue: work)
            timer.schedule(deadline: .now() + 2, repeating: 2)
            timer.setEventHandler { [weak self] in self?.check() }
            timer.resume()
            watch = timer
        }
    }

    func stop() {
        work.async { [self] in
            watch?.cancel()
            watch = nil
            disconnect()
        }
    }

    func choose(_ id: Int?) {
        work.async { [self] in
            wanted = id
            disconnect()
            connect()
        }
    }

    // MARK: Driver

    private func fail(_ fact: String) {
        lock.withLock { info = PadInfo(force: .noPad, facts: [fact]); choices = [] }
    }

    private func connect() {
        guard let list = symbol("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self),
              let startDevice = symbol("MTDeviceStart", (@convention(c) (Device, Int32) -> Int32).self),
              let onTouch = symbol("MTRegisterContactFrameCallback", (@convention(c) (Device, TouchFn) -> Void).self)
        else { return fail("This version of macOS no longer lets apps read the trackpad.") }

        guard let found = list()?.takeRetainedValue(), CFArrayGetCount(found) > 0 else {
            return fail("No trackpad found. Connect a Magic Trackpad and it will show up here.")
        }
        devices = found
        let feels = symbol("MTDeviceSupportsForce", Ask.self)
        let builtIn = symbol("MTDeviceIsBuiltIn", Ask.self)
        let all: [(device: Device, force: Bool, inside: Bool)] = (0..<CFArrayGetCount(found)).compactMap {
            guard let p = CFArrayGetValueAtIndex(found, $0) else { return nil }
            let d = Device(mutating: p)
            return (d, feels?(d) ?? false, builtIn?(d) ?? false)
        }
        // The built-in trackpad first, then any other that feels force.
        let auto = all.firstIndex { $0.force && $0.inside } ?? all.firstIndex { $0.force } ?? 0
        let index = wanted.flatMap { all.indices.contains($0) ? $0 : nil } ?? auto
        let pick = all[index]

        lock.withLock {
            current = pick.device
            fuse = Fuse()
            contacts = []
            centre = nil
            choices = all.enumerated().map { i, d in
                PadChoice(id: i, name: (d.inside ? "Built-in trackpad" : "External trackpad \(i + 1)") + (d.force ? "" : " (no force sensor)"))
            }
        }

        onTouch(pick.device) { device, touches, n, _, _ in Sensor.shared.touched(device, touches, Int(n)) }
        var plate = false
        if pick.force, let onForce = symbol("MTRegisterForceCentroidCallback", (@convention(c) (Device, ForceFn) -> Bool).self) {
            plate = onForce(pick.device) { device, p, _ in Sensor.shared.pressed(device, p) }
        }
        _ = startDevice(pick.device, 0)

        var new = PadInfo(force: pick.force ? .yes : .no)
        var w: Int32 = 0, h: Int32 = 0
        if let size = symbol("MTDeviceGetSensorSurfaceDimensions", (@convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self),
           size(pick.device, &w, &h) == 0, w > 0, h > 0 {
            new.facts.append("Surface: \(w / 100) × \(h / 100) mm")
            new.aspect = min(max(Float(w) / Float(h), 1.2), 2)
        }
        if pick.force {
            new.facts.append("Force sensor: yes, in grams")
            new.facts.append("Click: made by a motor, the plate barely moves")
            new.facts.append(plate ? "Whole-plate force: available" : "Whole-plate force: no, using the sum of contacts")
        } else {
            new.facts.append("Force sensor: none. It sees touches, not their weight.")
        }
        lock.withLock { info = new }
    }

    private func disconnect() {
        let old = lock.withLock { () -> Device? in defer { current = nil }; return current }
        guard let old else { return }
        if let f = symbol("MTUnregisterContactFrameCallback", (@convention(c) (Device, TouchFn) -> Void).self) {
            f(old) { device, touches, n, _, _ in Sensor.shared.touched(device, touches, Int(n)) }
        }
        if let f = symbol("MTDeviceStop", (@convention(c) (Device) -> Void).self) { f(old) }
    }

    /// The driver stops across sleep, so bring it back. With no trackpad, look for one.
    private func check() {
        guard let device = lock.withLock({ current }) else { return connect() }
        if let running = symbol("MTDeviceIsRunning", Ask.self), !running(device),
           let startDevice = symbol("MTDeviceStart", (@convention(c) (Device, Int32) -> Int32).self) {
            _ = startDevice(device, 0)
        }
    }

    private func touched(_ device: Device, _ p: UnsafeRawPointer?, _ n: Int) {
        lock.withLock {
            guard device == current else { return }
            var sum: Float = 0, down = 0, weight: Float = 0, at = SIMD2<Float>(0, 0)
            contacts.removeAll(keepingCapacity: true)
            var log: [String] = []
            for i in 0..<max(p == nil ? 0 : n, 0) {
                let t = p! + i * Touch.size
                let id = t.load(fromByteOffset: Touch.id, as: Int32.self)
                let state = t.load(fromByteOffset: Touch.state, as: Int32.self)
                let x = t.load(fromByteOffset: Touch.x, as: Float.self)
                let y = 1 - t.load(fromByteOffset: Touch.y, as: Float.self)
                let grams = t.load(fromByteOffset: Touch.grams, as: Float.self)
                guard x.isFinite, y.isFinite, grams.isFinite else { continue }
                sum += grams
                log.append(String(format: "%d:%d:%.2f/%.2f:%.0f:%.1f", id, state, x, y, grams, t.load(fromByteOffset: Touch.major, as: Float.self)))
                // 3 = landing, 4 = touching. Fruit is often reported as hovering, so everything in
                // range counts, except 0 (not tracked) and 7 (gone).
                if state == 3 || state == 4 {
                    down += 1
                    weight += max(grams, 0.01)
                    at += SIMD2(x, y) * max(grams, 0.01)
                }
                if (1...6).contains(state) { contacts.append(Contact(id: id, x: x, y: y, grams: grams)) }
            }
            fuse.onContacts(sum, touching: down > 0)
            touchLog = log.joined(separator: " ")
            if !fuse.trusted { centre = down > 0 ? at / weight : nil }
            lastTouch = CACurrentMediaTime()
            push(lastTouch)
        }
    }

    private func pressed(_ device: Device, _ p: UnsafeRawPointer?) {
        guard let p else { return }
        let force = p.load(fromByteOffset: Plate.force, as: Float.self)
        let x = p.load(fromByteOffset: Plate.x, as: Float.self), y = p.load(fromByteOffset: Plate.y, as: Float.self)
        guard force.isFinite else { return }
        lock.withLock {
            guard device == current else { return }
            fuse.onPlate(force)
            guard fuse.trusted else { return }
            centre = force > 2 && x.isFinite && y.isFinite ? SIMD2(min(max(x, 0), 1), 1 - min(max(y, 0), 1)) : nil
            // Contact frames already carry this reading; add one only when they go quiet.
            let now = CACurrentMediaTime()
            if now - lastTouch > 0.03 { push(now) }
        }
    }

    /// Call with the lock held.
    private func push(_ t: Double) {
        if queue.count > 2000 { queue.removeFirst(1000) }
        let detail = String(format: "%.1f,%.1f,%@,", fuse.plate, fuse.contactGrams, fuse.trusted ? "true" : "false") + touchLog
        queue.append(Frame(t: t, grams: fuse.grams, contacts: contacts, centre: centre, detail: detail))
    }
}
