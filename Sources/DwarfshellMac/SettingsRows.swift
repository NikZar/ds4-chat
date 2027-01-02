import SwiftUI

// What all the pages of the settings are made of. One kind of row: a title, one line under it that says what it does, one
// command on the right. An icon on the left only says a state. What is wrong with a setting is said inside its row. A
// setting holds at once: only what needs a restart waits, in the bar at the bottom, which is there only then.

extension EnvironmentValues {
    /// The steps are rows of the settings, and not the large ones of the first steps.
    @Entry var isSettingsRow = false
}

extension View {
    /// As wide as it reads well, in the middle of the card.
    func settingsForm() -> some View {
        formStyle(.grouped).scrollContentBackground(.hidden).frame(maxWidth: SettingsLayout.width).frame(maxWidth: .infinity)
            .environment(\.isSettingsRow, true)
    }

    /// At the bottom of the page, in reach wherever the page is scrolled.
    func settingsBar<Bar: View>(isShown: Bool, @ViewBuilder _ bar: @escaping () -> Bar) -> some View { modifier(BarAtTheBottom(isShown: isShown, bar: bar)) }
}

enum SettingsLayout {
    static let width = 680.0
    /// Between the edge of the form and its groups.
    static let margin = 20.0
}

private struct BarAtTheBottom<Bar: View>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    let isShown: Bool
    @ViewBuilder let bar: () -> Bar

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { if isShown { bar().transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity)) } }
            .animation(still ? nil : .snappy(duration: 0.25), value: isShown)
    }
}

/// What waits for a restart, and what can be done about it.
struct PendingBar<Actions: View>: View {
    let text: LocalizedStringResource
    var isWorking = false
    @ViewBuilder let actions: Actions

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        HStack(spacing: 8) {
            if isWorking { ProgressView().controlSize(.small) }
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            actions.fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.iconModel.opacity(0.14), in: shape)
        // The page scrolls under it.
        .background { shape.fill(Color(nsColor: .textBackgroundColor)).shadow(color: .black.opacity(0.14), radius: 5, y: 1) }
        .overlay { shape.strokeBorder(Color.iconModel.opacity(0.35), lineWidth: 0.5) }
        .frame(maxWidth: SettingsLayout.width - 2 * SettingsLayout.margin)
        .padding(.horizontal, SettingsLayout.margin).padding(.top, 6).padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .onAppear { AccessibilityNotification.Announcement(String(localized: text)).post() }
    }
}

/// The line under a title, for the rows that are not made by the system.
struct RowDetail: View {
    let text: Text
    init(_ text: Text) { self.text = text }
    init(_ text: LocalizedStringResource) { self.text = Text(text) }
    var body: some View { text.font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

/// Something to know about the setting of this row. The mark has the colour and not the words, which at this size would be hard to read.
struct RowWarning: View {
    let text: Text
    init(_ text: LocalizedStringResource) { self.text = Text(text) }
    init(verbatim text: String) { self.text = Text(verbatim: text) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(jelly: .warning, size: 12).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }.accessibilityLabel("Needs attention")
            text.font(.subheadline).foregroundStyle(.primary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 1)
    }
}

/// Under a group, for what is true of all of it. As far in as the title above.
struct GroupNote: View {
    let text: Text
    init(_ text: LocalizedStringResource) { self.text = Text(text) }
    init(_ text: Text) { self.text = text }
    var body: some View {
        RowDetail(text).multilineTextAlignment(.leading).padding(.leading, 10).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What a page is about, at its top: the state of the app, its version.
struct PageSummary<Mark: View, Detail: View, Action: View>: View {
    let title: Text
    @ViewBuilder let mark: Mark
    @ViewBuilder let detail: Detail
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 14) {
            mark.frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) { title.font(.title3.bold()); detail }
            Spacer(minLength: 8)
            action
        }
        .padding(.vertical, 4)
    }
}
