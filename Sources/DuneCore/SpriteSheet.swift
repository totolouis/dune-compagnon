import Foundation

/// Mirror of Resources/cat.json, written by SpriteForge.
public struct SpriteSheet: Codable {
    public struct Animation: Codable {
        public var name: String
        public var start: Int
        public var count: Int
        public var fps: Double
        public var loop: Bool
        /// Ground covered during one cycle, in sprite pixels (0 = stays in place).
        public var stride: Double

        /// Speed at which the paws do not slide, in sprite pixels per second.
        public var speed: Double { stride * fps / Double(count) }
        public var duration: Double { Double(count) / fps }

        public func frame(at time: Double) -> Int {
            let i = Int(max(0, time) * fps)
            return start + (loop ? i % count : min(i, count - 1))
        }
    }

    public var cellWidth: Int
    public var cellHeight: Int
    public var columns: Int
    public var originX: Int
    public var groundY: Int
    /// Size of a sprite pixel in the units the cat was modelled in; distances in the app use those units.
    public var unitsPerPixel: Double
    public var animations: [Animation]

    public func animation(_ name: String) -> Animation {
        guard let a = animations.first(where: { $0.name == name }) else {
            preconditionFailure("sprite sheet has no animation '\(name)'")
        }
        return a
    }
}
