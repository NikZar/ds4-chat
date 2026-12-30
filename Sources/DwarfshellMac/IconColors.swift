import DS4Link
import SwiftUI

/// The colours of the app's icon, with the same meaning in the window.
/// The tones are those of `IconArt`.
extension Color {
    /// The lit monolith while the app needs an answer.
    static let iconWaiting = Color(red: 1, green: 0.66, blue: 0.4)
    /// The same, dark enough for white words on it.
    static let iconWaitingButton = Color(red: 0.76, green: 0.34, blue: 0.05)
    /// The warm fire, while a command runs.
    static let iconCommand = Color(red: 0.96, green: 0.76, blue: 0.3)
    /// The outer fire, while the model works.
    static let iconModel = Color(red: 0.2, green: 0.61, blue: 1)
    /// The same, dark enough for white words on it.
    static let iconModelButton = Color(red: 0.07, green: 0.45, blue: 0.84)
    /// The lit monolith when there is an answer to read.
    static let iconUnread = Color(red: 0.31, green: 0.77, blue: 0.57)
}

extension View {
    /// The box of a message above the field, as round as the field.
    func barCard(_ color: Color) -> some View {
        frame(maxWidth: .infinity, alignment: .leading).font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(color.opacity(0.12), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color.opacity(0.45)))
    }

    /// The box of something that happens in the chat.
    func noticeCard(_ color: Color, strong: Bool = false) -> some View {
        padding(14)
            .background(color.opacity(0.14), in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(strong ? 1 : 0.6), lineWidth: strong ? 1.5 : 1))
    }
}

/// One state of the system: what happens, and what can be done meanwhile.
struct StatusCard<Actions: View>: View {
    @Environment(\.isNarrow) private var isNarrow
    let title: String
    var detail: String?
    var jelly: Jelly?
    let color: Color
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            if let jelly { Image(jelly: jelly, size: 20) } else { ProgressView().controlSize(.small).frame(width: 20) }
            VStack(alignment: .leading, spacing: isNarrow ? 8 : 2) {
                Text(verbatim: title).fontWeight(.medium)
                if let detail { Text(verbatim: detail).foregroundStyle(.secondary) }
                if isNarrow { actions }
            }
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: isNarrow ? .contain : .combine)
            Spacer(minLength: 0)
            if !isNarrow { actions.fixedSize() }
        }
        .barCard(color)
    }
}

extension StatusCard where Actions == EmptyView {
    init(title: String, detail: String? = nil, jelly: Jelly? = nil, color: Color) {
        self.init(title: title, detail: detail, jelly: jelly, color: color) {}
    }
}
