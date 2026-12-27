import XCTest
@testable import TareCore

private let spot = SIMD2<Float>(0.1, 0.75)
private let middle = SIMD2<Float>(0.52, 0.45)

/// A trackpad that behaves like the real recording: without a finger, the weight leaks away.
private final class Pad {
    var g = Guide()
    var t = 0.0
    var out: Float = 0
    var was: Float = 0

    @discardableResult
    func run(_ secs: Double, finger: (Float) -> Float?, object: (Float) -> Float, seen: Bool) -> Pad {
        for i in 0..<Int((secs * 100).rounded()) {
            let s = Float(i) / 100
            let f = finger(s)
            var o = max(object(s), 0)
            if o > 0 { o += sin(Float(i) * 0.83) * 1.5 }
            let load = (f.map { $0 + sin(Float(i) * 0.31) * 1.5 } ?? 0) + o
            if f == nil && o == 0 {
                out = 0
            } else {
                out += load - was
                if f == nil { out *= exp(-0.01 / 0.2) }
            }
            was = load
            let share = o > 0 && seen ? out * o / max(load, 0.01) : 0
            var c: [Contact] = []
            if f != nil { c.append(Contact(id: 1, x: spot.x, y: spot.y, grams: out - share)) }
            if o > 0 && seen { c.append(Contact(id: 2, x: middle.x, y: middle.y, grams: share)) }
            g.update(t: t, plate: out, contacts: c)
            t += 0.01
        }
        return self
    }
    @discardableResult func empty(_ s: Double) -> Pad { run(s, finger: { _ in nil }, object: { _ in 0 }, seen: false) }
    @discardableResult func ready(_ s: Double = 0.4, _ f: Float = 40, seen: Bool = true) -> Pad { run(s, finger: { _ in f }, object: { _ in 0 }, seen: seen) }
    @discardableResult func place(_ grams: Float, _ s: Double = 1.3, finger: Float = 40, seen: Bool = true) -> Pad { run(s, finger: { _ in finger }, object: put(grams), seen: seen) }
    func holds(_ grams: Float) -> Bool { g.steady && abs(g.grams - grams) < 4 }

    /// The finger returns next to a cancelled object, and its push is shared by both contacts.
    func shared(_ secs: Double, _ push: (Float) -> Float) {
        for i in 0..<Int(secs * 100) {
            let p = push(Float(i))
            g.update(t: t, plate: p, contacts: [Contact(id: 1, x: spot.x, y: spot.y, grams: p * 0.65), Contact(id: 2, x: middle.x, y: middle.y, grams: p * 0.35)])
            t += 0.01
        }
    }
}

/// A hand sets the object down, leaning on it for a moment.
private func put(_ grams: Float) -> (Float) -> Float {
    { s in grams * min(s * 6, 1) + (s < 0.35 ? 60 * abs(sin(s * 9)) : 0) }
}

final class GuideTests: XCTestCase {
    func testRealRecordedApple() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "apple-session", withExtension: "csv", subdirectory: "Fixtures"))
        var g = Guide()
        var steps: [(Double, Guide.Step)] = [], results: [(Double, Float)] = []
        var last = -Double.infinity, count = 0
        func note(_ t: Double) {
            if g.kept != count { count = g.kept; results.append((t, g.sensed)) }
            if steps.last?.1 != g.step { steps.append((t, g.step)) }
        }
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n").dropFirst(2) {
            let f = line.split(separator: ",", maxSplits: 7, omittingEmptySubsequences: false)
            let t = try XCTUnwrap(Double(f[0])), plate = try XCTUnwrap(Float(f[4]))
            if last > 0, t - last > 0.5 {
                for q in [last + 0.5, last + 0.9] { g.update(t: min(q, t - 0.001), plate: 0, contacts: []); note(q) }
            }
            last = t
            let contacts = f[7].split(separator: " ").compactMap { c -> Contact? in
                let p = c.split(separator: ":"), xy = p[2].split(separator: "/")
                guard (1...6).contains(Int(p[1])!) else { return nil }
                return Contact(id: Int32(p[0])!, x: Float(xy[0])!, y: Float(xy[1])!, grams: Float(p[3])!)
            }
            g.update(t: t, plate: plate, contacts: contacts)
            note(t)
        }
        XCTAssertEqual(results.count, 1, "\(results)")
        XCTAssertTrue((49.5..<50.5).contains(results[0].0), "\(results)")
        XCTAssertTrue((112...124).contains(results[0].1), "\(results)")
        let next = try XCTUnwrap(steps.first { $0.0 > results[0].0 })
        XCTAssertTrue(next.0 > 61 && next.1 == .ready)
        XCTAssertTrue(steps.contains { (38..<39).contains($0.0) && $0.1 == .again })
        XCTAssertEqual(steps.filter { $0.1 == .lost }.count, 6)
    }

    func testFruitAloneNeverGivesANumber() {
        let p = Pad()
        p.run(3, finger: { _ in nil }, object: put(116), seen: true)
        XCTAssertEqual(p.g.step, .alone)
        XCTAssertEqual(p.g.grams, 0)
        p.empty(1)
        XCTAssertEqual(p.g.step, .asleep)
        XCTAssertEqual(p.g.kept, 0)
    }

    func testMovingThePointerIsNotAnObject() {
        var g = Guide()
        for i in 0..<400 {
            let s = Float(i) / 100
            g.update(t: Double(s), plate: 20, contacts: [Contact(id: 1, x: 0.5 + 0.25 * sin(s * 3), y: 0.5, grams: 20)])
            XCTAssertNotEqual(g.step, .alone, "at \(s)")
        }
    }

    func testThreeApplesInARow() {
        let p = Pad()
        for round in 1...3 {
            p.ready(0.3).place(116)
            XCTAssertTrue(p.holds(116), "\(round) \(p.g.step)")
            p.run(1, finger: { _ in nil }, object: { _ in 116 }, seen: true)
            XCTAssertTrue(p.holds(116), "\(round) \(p.g.step)")
            p.run(0.6, finger: { _ in nil }, object: { _ in 170 }, seen: true).empty(2)
            XCTAssertTrue(p.holds(116), "\(round) \(p.g.step)")
            XCTAssertEqual(p.g.kept, round)
        }
    }

    func testFingerPressureDoesNotMatterForFruit() {
        let p = Pad()
        p.run(1, finger: { 70 + sin($0 * 9) * 12 }, object: { _ in 0 }, seen: true)
        p.run(1.5, finger: { 100 - 70 * min($0 * 2, 1) }, object: put(116), seen: true)
        XCTAssertTrue(p.holds(116), "\(p.g.step)")
        p.run(1.5, finger: { 30 + 50 * abs(sin($0 * 3)) }, object: { _ in 116 }, seen: true)
        XCTAssertTrue(p.holds(116))
        XCTAssertEqual(p.g.kept, 1)
    }

    func testPlasticUnderAStillFinger() {
        let p = Pad()
        p.ready(1, 35, seen: false)
        XCTAssertEqual(p.g.step, .ready)
        p.place(90, 2, finger: 35, seen: false)
        XCTAssertTrue(p.holds(90), "\(p.g.step)")
        p.empty(3)
        XCTAssertTrue(p.holds(90))
    }

    func testAFingerAloneIsNeverAWeight() {
        let p = Pad()
        p.run(8, finger: { 45 + sin($0 * 0.7) * 14 + sin($0 * 5) * 2 }, object: { _ in 0 }, seen: false)
        XCTAssertEqual(p.g.kept, 0)
        XCTAssertEqual(p.g.grams, 0)
        p.empty(1)
        XCTAssertEqual(p.g.step, .asleep)
    }

    func testTooQuick() {
        let p = Pad()
        p.ready(0.5, 30).place(116, 0.4, finger: 30)
        XCTAssertEqual(p.g.step, .weighing)
        XCTAssertGreaterThan(p.g.grams, 60)
        p.run(1.5, finger: { _ in nil }, object: { _ in 116 }, seen: true)
        XCTAssertEqual(p.g.step, .lost)
        XCTAssertEqual(p.g.grams, 0)
        p.empty(1).ready(0.4, 30).place(116, finger: 30)
        XCTAssertTrue(p.holds(116), "\(p.g.step)")
    }

    func testObjectThereBeforeTheFinger() {
        let p = Pad()
        p.run(2, finger: { _ in nil }, object: put(116), seen: true)
        p.shared(2.5) { 80 + sin($0 * 0.31) * 1.5 }
        XCTAssertEqual(p.g.step, .again)
        XCTAssertEqual(p.g.kept, 0)
        p.was = 80; p.out = 80
        p.ready(0.6, 80)
        XCTAssertEqual(p.g.step, .ready)
        p.place(116, finger: 80)
        XCTAssertTrue(p.holds(116), "\(p.g.step)")
    }

    func testResultStaysUntilTheNextObject() {
        let p = Pad()
        p.ready().place(116).run(0.5, finger: { _ in nil }, object: { _ in 116 }, seen: true).empty(5)
        XCTAssertTrue(p.holds(116))
        p.run(0.6, finger: { _ in nil }, object: { _ in 30 }, seen: true).empty(1)
        XCTAssertTrue(p.holds(116))
        p.run(2, finger: { _ in nil }, object: put(80), seen: true)
        XCTAssertEqual(p.g.step, .alone)
        p.empty(1)
        XCTAssertTrue(p.holds(116))
        p.ready(1)
        XCTAssertEqual(p.g.step, .ready)
        p.empty(1)
        XCTAssertTrue(p.holds(116))
        p.ready().place(80).empty(2)
        XCTAssertTrue(p.holds(80), "\(p.g.step)")
        XCTAssertEqual(p.g.kept, 2)
    }

    func testSwappingUnderTheSameFinger() {
        let p = Pad()
        p.ready().place(116).ready(1)
        XCTAssertTrue(p.holds(116))
        p.place(60)
        XCTAssertTrue(p.holds(60), "\(p.g.step)")
        XCTAssertEqual(p.g.kept, 2)
    }

    func testFingerComingBackChangesNothing() {
        let p = Pad()
        p.ready().place(116).run(1.5, finger: { _ in nil }, object: { _ in 116 }, seen: true)
        p.shared(2) { _ in 60 }
        XCTAssertTrue(p.holds(116), "\(p.g.step)")
        XCTAssertEqual(p.g.kept, 1)
    }

    func testTareABowl() {
        let p = Pad()
        p.ready().place(200)
        XCTAssertTrue(p.holds(200))
        p.g.tare()
        p.run(0.8, finger: { _ in 40 }, object: { _ in 200 }, seen: true)
        XCTAssertEqual(p.g.step, .ready)
        XCTAssertEqual(p.g.grams, 0)
        p.run(1.5, finger: { _ in 40 }, object: { 200 + 50 * min($0 * 4, 1) }, seen: true)
        XCTAssertTrue(p.holds(50), "\(p.g.step) \(p.g.grams)")
    }

    func testCalibrationAndLocation() throws {
        let p = Pad()
        XCTAssertThrowsError(try p.g.calibrate(known: 120))
        p.ready().place(116)
        let centre = (40 * spot + 116 * middle) / 156
        let at = try XCTUnwrap(p.g.objectAt(centre: centre, finger: spot))
        XCTAssertEqual(at.x, middle.x, accuracy: 0.04)
        XCTAssertEqual(at.y, middle.y, accuracy: 0.04)
        try p.g.calibrate(known: 120)
        XCTAssertEqual(p.g.grams, 120, accuracy: 0.1)
    }

    func testDemoWeighs() {
        var g = Guide()
        for i in 0..<900 {
            let s = DemoKind.force.scene(at: Float(i) / 100)
            g.update(t: Double(i) / 100, plate: s.grams, contacts: s.contacts)
        }
        XCTAssertEqual(g.kept, 1)
        XCTAssertEqual(g.grams, 116, accuracy: 2)
    }
}

final class ScaleTests: XCTestCase {
    func testFuse() {
        var f = Fuse()
        f.onContacts(42, touching: true)
        XCTAssertEqual(f.grams, 42)
        for _ in 0..<50 { f.onPlate(500); f.onContacts(100, touching: true) }
        XCTAssertFalse(f.trusted)
        XCTAssertEqual(f.grams, 100)
        f = Fuse()
        for (p, c) in [(50, 51), (90, 87), (1, 0)] as [(Float, Float)] {
            f.onPlate(p); f.onContacts(c, touching: true)
            XCTAssertEqual(f.grams, p)
        }
    }
    func testUnits() {
        XCTAssertEqual(WeightUnit.gram.format(-0.01), "0.0")
        XCTAssertEqual(WeightUnit.gram.format(-4), "-4.0")
        XCTAssertEqual(WeightUnit.ounce.format(28.35), "1.00")
        XCTAssertEqual(WeightUnit.tola.format(11.663804), "1.00")
        XCTAssertEqual(WeightUnit.carat.format(2), "10")
        XCTAssertEqual(WeightUnit.carat.next, .gram)
    }
    func testCalibration() {
        XCTAssertEqual(try Calibration.factor(sensed: 80, known: 100), 1.25)
        for (s, k) in [(0, 100), (80, 0), (80, Float.nan), (80, 90_000)] as [(Float, Float)] {
            XCTAssertThrowsError(try Calibration.factor(sensed: s, known: k))
        }
        XCTAssertEqual(Guide(factor: .nan).factor, 1)
        XCTAssertEqual(Guide(factor: -2).factor, 1)
        XCTAssertEqual(Calibration.parse(" 8,5"), 8.5)
    }
    func testCSV() {
        let csv = CSVExport.text([Weighing(grams: 8.5, name: "a \"b\""), Weighing(grams: 1, name: "=1+1")])
        XCTAssertTrue(csv.contains("\"a \"\"b\"\"\",8.5"))
        XCTAssertTrue(csv.contains("\"'=1+1\",1.0"))
    }
}
