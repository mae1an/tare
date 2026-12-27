import Foundation

public enum WeightUnit: String, CaseIterable, Codable, Sendable {
    case gram, ounce, tola, carat

    public var next: WeightUnit {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
    public var symbol: String {
        switch self {
        case .gram: "g"
        case .ounce: "oz"
        case .tola: "tola"
        case .carat: "ct"
        }
    }
    public var name: String {
        switch self {
        case .gram: "Grams"
        case .ounce: "Ounces"
        case .tola: "Tolas"
        case .carat: "Carats"
        }
    }
    var gramsPerUnit: Double {
        switch self {
        case .gram: 1
        case .ounce: 28.349_523
        case .tola: 11.663_804
        case .carat: 0.2
        }
    }
    var places: Int {
        switch self {
        case .gram: 1
        case .ounce, .tola: 2
        case .carat: 0
        }
    }
    public func value(_ grams: Float) -> Double { Double(grams) / gramsPerUnit }

    /// Never written as "-0.0".
    public func format(_ grams: Float) -> String {
        var s = String(format: "%.\(places)f", value(grams))
        if s.hasPrefix("-"), !s.contains(where: { ("1"..."9").contains($0) }) { s.removeFirst() }
        return s
    }
}

public enum CalibrationError: Error, Equatable {
    case needsWeight, nothingWeighed, tooFar

    public var message: String {
        switch self {
        case .needsWeight: "Type the real weight in grams first."
        case .nothingWeighed: "Nothing has been weighed yet. Weigh the object first, then calibrate."
        case .tooFar: "That is too far from what the trackpad feels. Check the weight you typed."
        }
    }
}

public enum Calibration {
    public static func isValid(_ f: Float) -> Bool { f.isFinite && f > 0 }

    /// The factor that makes `sensed` sensor grams read as `known` grams.
    public static func factor(sensed: Float, known: Float) throws -> Float {
        guard known.isFinite, known > 0 else { throw CalibrationError.needsWeight }
        guard sensed >= 5 else { throw CalibrationError.nothingWeighed }
        let f = known / sensed
        guard (0.1...20).contains(f) else { throw CalibrationError.tooFar }
        return f
    }

    /// Reads a number typed with a point or a comma.
    public static func parse(_ text: String) -> Float? {
        Float(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }
}

/// A coin at its official mint weight: a reference most people have in a pocket.
public struct Coin: Hashable, Identifiable, Sendable {
    public let name: String
    public let grams: Float
    public var id: String { name }

    public static let all = [
        Coin(name: "€2", grams: 8.5),
        Coin(name: "€1", grams: 7.5),
        Coin(name: "US quarter", grams: 5.67),
        Coin(name: "US nickel", grams: 5),
    ]
}

/// A finished weight, in calibrated grams.
public struct Weighing: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var date: Date
    public var grams: Float
    public var name: String

    public init(id: UUID = UUID(), date: Date = Date(), grams: Float, name: String = "") {
        self.id = id; self.date = date; self.grams = grams; self.name = name
    }
}

public enum CSVExport {
    public static func text(_ list: [Weighing]) -> String {
        let iso = ISO8601DateFormatter()
        let rows = list.map { w -> String in
            // A name starting with = + - @ would be read as a formula by a spreadsheet.
            let risky = w.name.first.map { "=+-@".contains($0) } ?? false
            let name = (risky ? "'" : "") + w.name.replacingOccurrences(of: "\"", with: "\"\"")
            return "\(iso.string(from: w.date)),\"\(name)\",\(WeightUnit.gram.format(w.grams))"
        }
        return (["date,name,grams"] + rows).joined(separator: "\n") + "\n"
    }
}

extension WeightUnit {
    /// How much one full turn of the dial is worth, in this unit.
    public var dialTurn: Double {
        switch self {
        case .gram: 200
        case .ounce: 10
        case .tola: 20
        case .carat: 1000
        }
    }
}
