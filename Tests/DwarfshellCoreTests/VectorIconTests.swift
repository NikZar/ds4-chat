import AppKit
import DS4Link
import Testing
@testable import DwarfshellMac

/// The iPhone draws the icons on its own: they must look like those of the Mac.
@MainActor @Suite struct VectorIconTests {
    static let side = 96
    private func pixels(_ draw: (CGContext) -> Void) -> [UInt8] {
        let c = CGContext(data: nil, width: Self.side, height: Self.side, bitsPerComponent: 8, bytesPerRow: Self.side * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(c)
        return Array(UnsafeBufferPointer(start: c.data!.assumingMemoryBound(to: UInt8.self), count: Self.side * Self.side * 4))
    }

    /// The part of the image that is clearly different.
    private func difference(_ j: Jelly, plain: Bool) -> Double {
        let mac = pixels { c in
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            j.image(size: 128, plain: plain).draw(in: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
            NSGraphicsContext.current = nil
        }
        let phone = pixels { c in
            c.translateBy(x: 0, y: Double(Self.side)); c.scaleBy(x: 1, y: -1)
            VectorIcon.draw(j.rawValue, in: c, side: Double(Self.side), plain: plain)
        }
        #expect(phone.contains { $0 != 0 }, "empty: \(j)")
        return Double(zip(mac, phone).filter { abs(Int($0) - Int($1)) > 90 }.count) / Double(mac.count)
    }

    @Test func everyIconLooksLikeOnTheMac() {
        for j in Jelly.allCases {
            #expect(difference(j, plain: false) < 0.006, "\(j)")
        }
        for j in [Jelly.thread, .settings, .approval, .agent] { #expect(difference(j, plain: true) < 0.01, "plain \(j)") }
        // The names travel: each must be found again.
        for (j, _) in Jelly.forProjects { #expect(Jelly.named("jelly:\(j)") == j) }
        #expect(Jelly.named("palette") == nil && Jelly.named(nil) == nil)
    }
}
