import SwiftUI
import Testing
@testable import DwarfshellMac

/// The drawing of a project turns under the hand, and what moves in it goes on.
@MainActor @Suite struct IsoTurnTests {
    @Test func theFrontFollowsTheHandAndTheMiddleStays() {
        #expect(Iso.turn(pull: 0, width: 400) == 0)
        let rest = Iso(k: 1), right = Iso(k: 1, turn: Iso.turn(pull: 60, width: 300))
        #expect(right.point((150, 150, 0)).x > rest.point((150, 150, 0)).x)
        #expect(abs(right.point((75, 75, 0)).x - rest.point((75, 75, 0)).x) < 0.001)
        #expect(rest.flat(220, 64, with: (118, 62, 46)) == rest.flat(220, 64))
        // More than half a turn comes back the short way.
        #expect((0..<40).allSatisfy { abs(Iso.turn(pull: Double($0) * 50, width: 300)) <= .pi })
    }

    /// It stays as it is left, so at every angle each name must have its room.
    @Test func everyNameFindsRoomOffTheOthers() {
        for step in 0..<72 {
            let iso = Iso(k: 1.05, turn: Double(step) * .pi / 36), page = CGRect(x: 4, y: 4, width: 307, height: 207)
            let taken = [CGRect(x: 260, y: 0, width: 54, height: 36), CGRect(x: 0, y: 196, width: 64, height: 18), CGRect(x: 0, y: 8, width: 24, height: 18)]
            let sizes = [(68, 15), (56, 28), (96, 28), (88, 65), (108, 36)], spots: [Spot] = [(25, 24, 10), (46, 112, 18), (140, 142, 0), (118, 62, 46), (128, 132, 8)]
            let names = sizes.indices.map { IsoNames<Int>.Name(id: $0, size: CGSize(width: sizes[$0].0, height: sizes[$0].1), title: Double(sizes[$0].0), part: iso.point(spots[$0])) }
            let all = IsoNames<Int>(page: page, taken: taken, ground: iso.rim((0, 0, -6), (150, 150, 0)), blocks: []).places(for: names)
            #expect(all.count == names.count)
            let frames = Array(all.values.map(\.frame)) + taken
            for i in frames.indices.dropLast() { for j in (i + 1)..<frames.count { #expect(!frames[i].intersects(frames[j])) } }
        }
    }

    @Test func aPullGoesOnFromWhereTheLastOneEnded() {
        let first = Iso.turn(pull: 60, width: 300)
        #expect(abs(Iso.turn(from: first, pull: 30, width: 300) - Iso.turn(pull: 90, width: 300)) < 0.0001)
    }

    @Test func theSidesInSightFollowTheTurn() {
        // From behind, the near corner is the one that was at the back.
        let behind = Iso(k: 1, turn: .pi), near = behind.point((10, 10, 0))
        #expect(behind.sides((10, 10, 0), (30, 40, 20)).dropLast().allSatisfy { abs($0.boundingRect.maxY - near.y) < 0.001 })
        for step in 0..<72 {
            let iso = Iso(k: 1, turn: Double(step) * .pi / 36), s = iso.sides((10, 10, 0), (30, 40, 20))
            #expect(s[0].boundingRect.midX <= s[1].boundingRect.midX + 0.001)
            #expect(iso.shades.left <= iso.shades.right)
            // The edge is as large as the sides together.
            let rim = iso.rim((10, 10, 0), (30, 40, 20)).boundingRect, all = iso.outline((10, 10, 0), (30, 40, 20)).boundingRect
            #expect(abs(rim.width - all.width) < 0.001 && abs(rim.height - all.height) < 0.001)
        }
    }

    /// The parts of both kinds of project, as `IsolationDrawing` places them.
    @Test(arguments: [false, true]) func nothingIsDrawnOverWhatStandsInFrontOfIt(light: Bool) {
        let boxes: [Iso.Box] = light
            ? [((10, 12, 0), (40, 36, 10)), ((16, 96, 0), (36, 120, 10)), ((110, 34, 0), (126, 48, 22)), ((52, 62, 0), (130, 132, 12))]
            : [((10, 12, 0), (40, 36, 10)), ((30, 50, 0), (140, 142, 8)), ((36, 100, 8), (56, 124, 18)), ((108, 54, 8), (128, 70, 46)), ((62, 74, 8), (128, 132, 36)), ((36, 128, 8), (52, 140, 18))]
        for step in 0..<360 {
            let iso = Iso(k: 1, turn: Double(step) * .pi / 180), order = iso.backToFront(boxes.indices.map { ($0, boxes[$0]) })
            #expect(Set(order) == Set(boxes.indices))
            for (i, one) in order.enumerated() { for other in order[(i + 1)...] { #expect(!iso.mayCover(boxes[one], boxes[other])) } }
        }
    }

    @Test func aLineGoesOnWhenItsPathTurns() throws {
        let color = Color.Resolved(red: 1, green: 0, blue: 0), view = PulseView()
        func dash(_ turn: Double) -> Pulse { Pulse(path: Iso(k: 1, turn: turn).rim((10, 12, 0), (40, 36, 10)), color: color, kind: .dash(runs: true)) }
        view.show([dash(0)])
        let first = try #require(view.layer?.sublayers?.first as? CAShapeLayer), path = first.path
        view.show([dash(0.1)])
        #expect(view.layer?.sublayers?.count == 1 && view.layer?.sublayers?.first === first)
        #expect(first.path != path && first.animationKeys()?.isEmpty == false)
        view.show([])
        #expect(view.layer?.sublayers?.isEmpty != false)
    }
}
