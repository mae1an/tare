import Foundation

/// One contact on the trackpad. x runs from 0 (left) to 1, y from 0 (screen side) to 1.
public struct Contact: Equatable, Sendable {
    public var id: Int32
    public var x: Float
    public var y: Float
    /// This contact's share of the force, in grams.
    public var grams: Float

    public init(id: Int32, x: Float, y: Float, grams: Float) {
        self.id = id; self.x = x; self.y = y; self.grams = grams
    }

    /// Near the left or right edge: the helping finger, not the object.
    public var isNearEdge: Bool { x < Guide.edge || x > 1 - Guide.edge }
}

/// Picks between the driver's two readings: the force on the whole plate (more complete, but
/// undocumented) and the sum of the contacts. The plate is dropped if the two disagree.
public struct Fuse: Sendable {
    public private(set) var contactGrams: Float = 0
    public private(set) var plate: Float = 0
    private var touching = false
    private var plateSeen = false
    private var agree = 0
    private var disagree = 0

    public init() {}

    public var trusted: Bool { plateSeen && (disagree < 12 || agree > disagree) }

    public mutating func onContacts(_ grams: Float, touching: Bool) {
        contactGrams = grams
        self.touching = touching
        // Light touches are mostly noise, so they are left out of the comparison.
        guard plateSeen, touching, grams > 25 else { return }
        if abs(plate - grams) <= max(grams * 0.25, 10) {
            agree = min(agree + 1, 600)
        } else {
            disagree = min(disagree + 1, 600)
        }
    }

    public mutating func onPlate(_ force: Float) {
        plate = force
        plateSeen = true
    }

    public var grams: Float {
        if trusted { return plate }
        return touching ? max(contactGrams, 0) : 0
    }
}
