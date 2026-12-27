import Foundation

/// A made-up trackpad for trying the app. The interface always says so.
public enum DemoKind: String, CaseIterable, Sendable {
    case force, alone, none

    public func scene(at t: Float) -> (contacts: [Contact], grams: Float, centre: SIMD2<Float>?) {
        let shake = sin(t * 37) * 0.3
        if self != .force {
            guard t >= 1 else { return ([], 0, nil) }
            let at = SIMD2<Float>(0.62, 0.42)
            var settle = 1 - exp(-(t - 1) * 5) * cos((t - 1) * 14)
            if self == .alone { settle *= exp(-max(t - 1.4, 0) * 4) }
            let grams = max(152 * settle + shake, 0)
            return ([Contact(id: 1, x: at.x, y: at.y, grams: grams)], grams, at)
        }
        guard (1.5..<7).contains(t) else { return ([], 0, nil) }
        let finger = SIMD2<Float>(0.11, 0.76), at = SIMD2<Float>(0.55, 0.45)
        let press = t < 6 ? 34 + sin(t * 5) * 1.6 + shake : 0
        let landed = 116 * (1 - exp(-(t - 3.5) * 6) * cos((t - 3.5) * 13))
        let object = t < 3.5 ? 0 : landed * exp(-max(t - 6, 0) * 5)
        let total = press + object
        var contacts: [Contact] = []
        if t < 6 { contacts.append(Contact(id: 1, x: finger.x, y: finger.y, grams: press)) }
        if t >= 3.5 { contacts.append(Contact(id: 2, x: at.x, y: at.y, grams: object)) }
        return (contacts, total, (press * finger + object * at) / max(total, 0.01))
    }
}
