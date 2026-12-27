import Foundation

/// Turns what the trackpad reports into one weight that stays put.
/// Ported from `guide.rs` in grampad (Ravi Paribrajak, MIT licence).
///
/// - The trackpad only keeps a weight while a finger presses on it.
/// - It shares the force between the things it sees. When it sees the object too, the finger's
///   share is taken away, and pressing harder or softer changes nothing.
/// - An object it cannot see (plastic, glass) is added to the finger's share. The finger then has
///   to hold still, and what is added is the object.
public struct Guide {
    public enum Step: Equatable, Sendable {
        /// Nothing touches the trackpad.
        case asleep
        /// A finger is on a marked spot. Waiting for the object.
        case ready
        /// The object is down and its weight shows live.
        case weighing
        /// The result, in sensor grams. Stays after everything is lifted.
        case done(Float)
        /// Something is on the pad with no helping finger, so no weight can be trusted.
        case alone
        /// The object was there before the finger, so the pad has already cancelled it.
        case again
        /// The finger left before the weight had held still.
        case lost
    }

    public static let edge: Float = 0.2
    static let object: Float = 8
    static let press: Float = 2
    static let still = 0.5
    static let stillUnseen = 0.75
    static let quick = 0.3

    typealias Sample = (t: Double, g: Float)

    public private(set) var step: Step = .asleep
    /// Goes up with every result that is kept.
    public private(set) var kept = 0
    public var factor: Float

    private var result: Float?
    private var level: [Sample] = []
    private var base: Float?
    private var load: [Sample] = []
    private var live: Float = 0
    private var zero: Float = 0
    private var raw: Float = 0
    private var settled: Float = 0
    private var changed: Double?
    private var light: Double?
    private var touched = -Double.infinity
    private var helped = -Double.infinity
    private var pressed = -Double.infinity
    private var seen = -Double.infinity
    private var lone: Double?
    /// Where that lone contact was; a finger moving the pointer is not an object.
    private var loneAt = SIMD2<Float>(0, 0)
    private var idle: Double?
    private var rising: Double?
    private var spot: Double?
    private var lostAt = -Double.infinity
    private var emptied = true
    private var stale = false
    private var helper = false
    private var noticed = false
    private var finger: Float = 0

    public init(factor: Float = 1) {
        self.factor = Calibration.isValid(factor) ? factor : 1
    }

    // MARK: Reading

    /// The weight to show, in calibrated grams.
    public var grams: Float {
        switch step {
        case .weighing: live * factor
        case .done(let g): g * factor
        default: 0
        }
    }

    public var steady: Bool { if case .done = step { true } else { false } }

    /// The last result, in raw sensor grams.
    public var sensed: Float { if case .done(let g) = step { g } else { 0 } }

    /// Where the object sits: the balance point with the finger taken out.
    public func objectAt(centre: SIMD2<Float>, finger at: SIMD2<Float>) -> SIMD2<Float>? {
        let object: Float
        switch step {
        case .weighing: object = live
        case .done: object = settled
        default: object = 0
        }
        guard object >= Self.object else { return nil }
        let k = max(finger / object, 0)
        return (centre + k * (centre - at)).clamped(lowerBound: .init(repeating: 0.05), upperBound: .init(repeating: 0.95))
    }

    // MARK: Actions

    /// Whatever is on the pad now counts as zero, like a bowl before it is filled.
    public mutating func tare() {
        zero = max(raw, 0)
        result = nil
        load.removeAll()
        settled = 0
        changed = nil
        light = nil
        step = .asleep
    }

    public mutating func calibrate(known: Float) throws {
        factor = try Calibration.factor(sensed: sensed, known: known)
    }

    // MARK: Weighing

    static func wobble(_ grams: Float) -> Float { max(6, grams * 0.07) }

    /// The middle value and the spread, ignoring stray readings.
    static func spread(_ values: [Float]) -> (middle: Float, wide: Float)? {
        guard values.count >= 8 else { return nil }
        let v = values.sorted()
        let cut = v.count / 20
        return (v[v.count / 2], v[v.count - 1 - cut] - v[cut])
    }

    public mutating func update(t: Double, plate: Float, contacts: [Contact]) {
        guard plate.isFinite else { return }
        let onSpot = contacts.contains { $0.isNearEdge }
        let press = contacts.filter(\.isNearEdge).reduce(Float(0)) { $0 + max($1.grams, 0) }
        let sees = contacts.contains { !$0.isNearEdge }
        if !contacts.isEmpty { touched = t }
        if onSpot { helped = t }
        if onSpot && press >= Self.press { pressed = t }
        if sees { seen = t }

        // Contacts flicker for a frame or two; that is not something being lifted.
        if t - touched >= 0.35 {
            finish(t)
            forgetFinger()
            helper = false
            emptied = true
            stale = false
            lone = nil
            if step == .ready || step == .alone || step == .again { step = rest }
            return
        }
        if t - helped >= 0.12 {
            // No finger on a spot: the pad is already letting go of what it felt.
            finish(t)
            forgetFinger()
            if step == .ready { step = rest }
            if sees && !helper {
                let first = contacts.first { !$0.isNearEdge }.map { SIMD2($0.x, $0.y) } ?? loneAt
                let gap = first - loneAt
                if lone == nil || (gap * gap).sum() > 0.03 * 0.03 {
                    lone = t
                    loneAt = first
                    if step == .alone { step = rest }
                }
                let since = lone ?? t
                // A hand reaching for the last object also touches the pad for a moment.
                if t - since > (result != nil ? 1.2 : 0.4) { step = .alone }
            }
            return
        }
        guard onSpot else { return }
        helper = true
        lone = nil
        let spotSince = spot ?? t
        spot = spotSince
        let rested = t - spotSince
        if sees && rested < 0.25 {
            stale = true
        } else if t - seen > 0.3 {
            stale = false
        }
        if stale {
            if !steady {
                result = nil
                step = .again
            }
            return
        }
        // The object dropped out of one frame; its weight is in the finger's share.
        if !sees && t - seen < 0.15 { return }

        if sees {
            level.removeAll(keepingCapacity: true)
            finger = press
        } else {
            level.append((t, plate))
            while let f = level.first, t - f.t > 0.35 { level.removeFirst() }
            // Learn the finger's own force only while it is alone.
            if step != .weighing, settled == 0, t - level[0].t > 0.28,
               let s = Self.spread(level.map(\.g)), s.wide <= 4 {
                base = s.middle
            }
            finger = base ?? press
        }
        raw = sees ? plate - press : (base.map { plate - $0 } ?? 0)
        if raw < Self.object * 0.5 {
            zero = 0
        } else if raw < zero - 6 {
            zero = raw
        }
        let grams = raw - zero
        let pressing = t - pressed < 0.2

        if step == .weighing {
            if grams < Self.object {
                let since = light ?? t
                light = since
                if t - since > 0.2 { finish(t) }
                return
            }
            light = nil
            if press < Self.press {
                if !pressing { finish(t) }
                return
            }
            noticed = noticed || sees
            let dt = load.last.map { t - $0.t } ?? 0.011
            live += (grams - live) * Float(1 - exp(-dt / 0.07))
            load.append((t, grams))
            while let f = load.first, t - f.t > 3 { load.removeFirst() }
            let need = noticed ? Self.still : Self.stillUnseen
            if t - load[0].t >= need,
               let s = Self.spread(load.filter { $0.t >= t - need }.map(\.g)),
               s.wide <= Self.wobble(s.middle) {
                keep(s.middle)
            }
            return
        }
        if steady {
            if grams < Self.object {
                // The object has been taken away. The next to land is a new one.
                let since = light ?? t
                light = since
                if t - since > 0.2 { settled = 0 }
                changed = nil
                if emptied && !sees && rested > 0.3 { step = .ready }
            } else if pressing && abs(grams - settled) > max(8, settled * 0.25) {
                light = nil
                let since = changed ?? t
                changed = since
                if t - since > 0.25 { begin(t, grams, sees) }
            } else {
                light = nil
                changed = nil
            }
            return
        }
        if grams >= Self.object && press >= Self.press {
            // An unseen object looks like a finger pressing harder, so it has to last a moment.
            let since = rising ?? t
            if !sees { rising = since }
            if sees || t - since > 0.3 { begin(t, grams, sees) }
        } else if step == .lost && (t - lostAt < 1 || press < Self.press) {
            // Leave the reason up long enough to be read.
            rising = nil
        } else if sees && (step == .alone || step == .lost || step == .again) {
            rising = nil
            result = nil
            step = .again
        } else if sees && zero == 0 {
            rising = nil
            let since = idle ?? t
            idle = since
            if t - since > 1.5 {
                result = nil
                step = .again
            }
        } else {
            idle = nil
            rising = nil
            step = .ready
        }
    }

    private mutating func begin(_ t: Double, _ grams: Float, _ sees: Bool) {
        step = .weighing
        load = [(t, grams)]
        live = grams
        light = nil
        changed = nil
        idle = nil
        rising = nil
        noticed = sees
    }

    private mutating func keep(_ grams: Float) {
        kept += 1
        result = grams
        step = .done(grams)
        settled = grams
        emptied = false
        changed = nil
        light = nil
        load.removeAll()
    }

    /// The weighing ended because the finger or the object left.
    private mutating func finish(_ t: Double) {
        guard step == .weighing else { return }
        let lasted = (load.last?.t ?? 0) - (load.first?.t ?? 0)
        // The calmest short stretch, if there was one. Not for an unseen object.
        var best: (g: Float, ratio: Float)?
        if noticed, let end = load.last?.t {
            for i in load.indices {
                let start = load[i].t
                if end - start < Self.quick { break }
                let stretch = load[i...].prefix { $0.t <= start + Self.quick }.map(\.g)
                if let s = Self.spread(stretch), s.wide <= Self.wobble(s.middle),
                   best == nil || s.wide / s.middle < best!.ratio {
                    best = (s.middle, s.wide / s.middle)
                }
            }
        }
        load.removeAll()
        if let best {
            keep(best.g)
        } else if noticed && lasted >= 0.15 {
            result = nil
            lostAt = t
            step = .lost
        } else {
            step = rest
        }
    }

    private mutating func forgetFinger() {
        level.removeAll(keepingCapacity: true)
        base = nil
        zero = 0
        raw = 0
        settled = 0
        changed = nil
        light = nil
        idle = nil
        rising = nil
        spot = nil
    }

    private var rest: Step { result.map(Step.done) ?? .asleep }
}
