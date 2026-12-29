import XCTest
@testable import DuneCore

final class CatBrainTests: XCTestCase {
    static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let sheet = try! JSONDecoder().decode(SpriteSheet.self, from: Data(contentsOf: resources.appendingPathComponent("cat.json")))
    let bare = World(minX: 0, maxX: 1440, floor: 0)
    let docked = World(minX: 0, maxX: 1440, floor: 0, dock: .init(minX: 500, maxX: 940, y: 70))

    func cat(at x: CGFloat = 200, autonomous: Bool = false) -> CatBrain {
        var seed: UInt64 = 42
        let c = CatBrain(sheet: sheet, position: CGPoint(x: x, y: 0), scale: 1.5) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(1 << 31)
        }
        c.autonomous = autonomous
        return c
    }
    func run(_ c: CatBrain, _ seconds: Double, _ w: World, _ check: () -> Void = {}) {
        for _ in 0..<Int(seconds * 60) { c.update(1.0 / 60, world: w); check() }
    }

    func testEveryActionHasAnAnimation() {
        for a in CatAction.allCases {
            let c = cat(); c.pointer.x = 900
            c.perform(a, in: bare)
            XCTAssertTrue(sheet.animations.contains { $0.name == c.animationName }, a.rawValue)
        }
        for n in ["crouch", "rise", "apex", "fall", "land", "held"] { _ = sheet.animation(n) }
    }

    func testJumpsOnTheDockAndBackOff() {
        let c = cat()
        c.perform(.jump, in: docked); run(c, 2.5, docked)
        XCTAssertTrue(c.onDock); XCTAssertEqual(c.position.y, 70)
        c.perform(.jump, in: docked); run(c, 2.5, docked)
        XCTAssertFalse(c.onDock); XCTAssertEqual(c.position.y, 0)
        XCTAssertFalse((500...940).contains(c.position.x))
    }

    func testFallsWhenTheDockHides() {
        let c = cat()
        c.perform(.jump, in: docked); run(c, 2.5, docked)
        run(c, 1.5, bare)
        XCTAssertEqual(c.position.y, 0); XCTAssertFalse(c.onDock)
    }

    func testHopsOnADockThatAppearsUnderneath() {
        let c = cat(at: 700)
        run(c, 2, docked)
        XCTAssertTrue(c.onDock)
    }

    func testDropLandsOnTheDock() {
        let c = cat()
        c.grab(); c.drag(to: CGPoint(x: 700, y: 500)); XCTAssertEqual(c.animationName, "held")
        c.drop(); run(c, 2, docked)
        XCTAssertTrue(c.onDock)
    }

    func testComesToThePointer() {
        let c = cat(); c.pointer = CGPoint(x: 1000, y: 400)
        c.perform(.come, in: bare); run(c, 5, bare)
        XCTAssertEqual(c.position.x, 1000, accuracy: 8)
    }

    func testWakesUpWithAStretch() {
        let c = cat(); c.perform(.sleep, in: bare)
        var seen = Set<String>()
        run(c, 65, bare) { seen.insert(c.animationName) }
        XCTAssertTrue(seen.isSuperset(of: ["sleep", "stretch"]))
    }

    /// An hour of free roaming with the Dock coming and going.
    func testNeverLeavesTheScreen() {
        let c = cat(autonomous: true)
        var seen = Set<String>()
        for minute in 0..<60 {
            run(c, 60, minute % 3 == 0 ? bare : docked) {
                seen.insert(c.animationName)
                if !(0...1440).contains(c.position.x) || c.position.y < 0 { XCTFail("escaped to \(c.position)") }
            }
        }
        XCTAssertTrue(seen.isSuperset(of: ["walk", "run", "sleep", "look", "sit", "rise", "fall", "groom", "play"]), "\(seen)")
    }
}
