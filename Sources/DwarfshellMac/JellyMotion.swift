import DS4Link
import SwiftUI

/// The label of a button: its icon moves when the pointer arrives.
struct MovingLabel: View {
    let title: String
    let jelly: Jelly
    var plain = false
    var size = 16.0
    @State private var plays = 0
    @State private var isOver = false

    var body: some View {
        Label { Text(verbatim: title) } icon: { MovingIcon(jelly: jelly, plain: plain, size: size, plays: plays, isOver: isOver) }
            .contentShape(.rect)
            .onHover { isOver = $0; if $0 { plays += 1 } }
    }
}

/// Moves once if what it stands for has just happened, not when an old chat opens.
struct ArrivingIcon: View {
    let jelly: Jelly
    let since: Date?
    @State private var plays = 0

    var body: some View {
        MovingIcon(jelly: jelly, plays: plays)
            .onAppear { if let since, abs(since.timeIntervalSinceNow) < 3 { plays += 1 } }
    }
}
