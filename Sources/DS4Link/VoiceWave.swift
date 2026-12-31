import SwiftUI

/// The voice as it goes by: a bar for each moment, a dot for silence. New ones
/// enter from the right.
public struct VoiceWave: View {
    /// How many moments are worth keeping.
    public static let most = 200
    private static let step = 7.0, thin = 2.5
    private let levels: [Double]
    /// From 0 to 1, the latest at the end.
    public init(_ levels: [Double]) { self.levels = levels }

    public var body: some View {
        Canvas { c, size in
            for i in 0..<Int(size.width / Self.step) {
                let level = i < levels.count ? levels[levels.count - 1 - i] : 0
                // The noise of a quiet room stays a dot.
                let height = Self.thin + (size.height - Self.thin) * max(0, (level - 0.2) / 0.8)
                let bar = CGRect(x: size.width - Double(i) * Self.step - Self.thin, y: (size.height - height) / 2, width: Self.thin, height: height)
                c.fill(Path(roundedRect: bar, cornerRadius: Self.thin / 2), with: .style(.secondary))
            }
        }
        .frame(height: 20)
        .accessibilityElement().accessibilityLabel("Listening…")
    }
}
