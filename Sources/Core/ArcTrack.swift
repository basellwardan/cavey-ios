import Foundation

/// The curved "slide to order" track. Angles are degrees from straight up,
/// negative to the left. The arc's highest point is at (width / 2, top).
struct ArcTrack: Equatable, Sendable {
    static let sweep = 33.0
    var width: Double
    var top: Double

    var radius: Double { width * 0.604 }
    var center: (x: Double, y: Double) { (width / 2, top + radius) }

    func point(at angle: Double) -> (x: Double, y: Double) {
        let a = angle * .pi / 180
        return (center.x + radius * sin(a), center.y - radius * cos(a))
    }

    /// The nearest track angle to a finger position.
    func angle(x: Double, y: Double) -> Double {
        let dx = x - center.x
        let raw = atan2(dx, max(center.y - y, 1)) * 180 / .pi
        return min(Self.sweep, max(-Self.sweep, raw))
    }

    static func progress(_ angle: Double) -> Double { (angle + sweep) / (2 * sweep) }
}
