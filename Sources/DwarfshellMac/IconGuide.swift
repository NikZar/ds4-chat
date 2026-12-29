import DwarfshellCore
import SwiftUI

struct IconGuideButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("What the Icon Says") { openWindow(id: IconGuide.window) } }
}

/// The same drawing as in the Dock, moving as it does there.
struct LiveIcon: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    let state: IconState

    var body: some View {
        let pose = IconPose(state), rests = still || !pose.moves
        TimelineView(.animation(minimumInterval: 1 / 12, paused: rests)) { t in
            Canvas { c, size in
                c.withCGContext {
                    IconArt.draw(rests ? pose.still : pose, time: rests ? 0 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600),
                                 dark: scheme == .dark, size: size.width, in: $0)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// What the icon says, and where its colours come from.
struct IconGuide: View {
    static let window = "icon-guide"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What the Icon Says").font(.largeTitle.bold())
                    Text("The fire tells you about the engine. The monolith speaks to you.").font(.title3).foregroundStyle(.secondary)
                }
                section("The fire", "The inner one lights up when the model is in memory, the outer one when it is writing.") {
                    StateRow(.init(fire: .off), "Off", "The model is not in memory, or could not start. This is also the icon when the app is closed.")
                    StateRow(.init(fire: .loading), "Loading", "The model is being loaded into memory. The inner fire warms from red to orange and stays there until it is ready.")
                    StateRow(.init(fire: .ready), "Ready", "The model is in memory, waiting for a message. Everything is still.")
                    StateRow(.init(fire: .inference), "Inference", "The model is reading, reasoning or answering. The outer fire, blue, lights up too.")
                    StateRow(.init(fire: .command), "Command", "The agent is working in the project, but the model is not writing. Only the inner fire moves.")
                }
                section("The monolith", "It lights up, with its reflection on the ground, only when there is something for you.") {
                    StateRow(.init(fire: .ready, light: .unread), "Finished", "There is a reply you have not read yet. The green light stays on until you open that chat, marked with a green dot in the sidebar.")
                    StateRow(.init(fire: .ready, light: .waiting), "Waiting for you", "The agent has stopped until you answer its question. The orange light breathes slowly for two minutes, then stays on. It takes priority over the green.")
                    StateRow(.init(fire: .inference, light: .unread), "Together", "The fire and the monolith are independent: here one chat has finished while the model works on another.")
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("The dwarf star").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text("The engine is called Dwarf Star. The icon is inspired by **white dwarfs**: what remains of a star like the Sun when it has run out of fuel. They have about the mass of the Sun in about the volume of the Earth. They no longer burn anything: they shine with the heat that is left, and cool down over billions of years.")
                    Text("As they cool they change color, because the color of a hot body depends on its temperature. The icon uses this scale as a thermometer.")
                    TemperatureScale()
                    Text("The sequence, in reverse").font(.headline).padding(.top, 6).accessibilityAddTraits(.isHeader)
                    Text("A white dwarf is born extremely hot and slowly fades. The icon follows the same path backwards when the engine lights up, and in the right direction when it cools down.")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Where the icon takes liberties").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    freedom("An isolated white dwarf does not heat up", "It can only cool down. The engine, instead, lights up again whenever it is needed.")
                    freedom("The red is colder than in reality", "The coldest white dwarfs we know, at around 3,000 degrees, are orange. The red is there to show the start of loading.")
                    freedom("No black dwarf exists yet", "It is a prediction: it would take at least a million billion years, and the universe is about 14 billion years old.")
                    freedom("The green and the orange light are not astronomy", "No star looks green to us. They are signals for you, which is why they are on the monolith and not in the fire.")
                    freedom("Stars have no flames", "The flames and the monolith come from the ds4 logo, redrawn from scratch.")
                }
                HStack(spacing: 14) {
                    Text("Learn more:").foregroundStyle(.secondary)
                    Link("White dwarfs", destination: URL(string: "https://en.wikipedia.org/wiki/White_dwarf")!)
                    Link("Black dwarfs", destination: URL(string: "https://en.wikipedia.org/wiki/Black_dwarf")!)
                    Link("Colors of the stars", destination: URL(string: "https://en.wikipedia.org/wiki/Stellar_classification")!)
                }
                .font(.callout)
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity)
            .textSelection(.enabled)
        }
        .frame(minWidth: 480, minHeight: 420)
    }

    private func section(_ title: LocalizedStringResource, _ text: LocalizedStringResource, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(text).foregroundStyle(.secondary)
            }
            rows()
        }
    }

    private func freedom(_ title: LocalizedStringResource, _ text: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

private struct StateRow: View {
    let state: IconState, name: LocalizedStringResource, text: LocalizedStringResource
    init(_ state: IconState, _ name: LocalizedStringResource, _ text: LocalizedStringResource) { self.state = state; self.name = name; self.text = text }

    var body: some View {
        HStack(spacing: 16) {
            LiveIcon(state: state).frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline)
                Text(text).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Surface temperatures of white dwarfs, next to the icon's use of them.
private struct TemperatureScale: View {
    @Environment(\.colorScheme) private var scheme
    private struct Step: Identifiable {
        let id: Int
        let heat: LocalizedStringResource
        let color: Color
        let star: LocalizedStringResource, icon: LocalizedStringResource
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    private let steps = [
        Step(id: 0, heat: "Over 30,000 °C", color: rgb(0x33, 0x9C, 0xFF), star: "Young white dwarf, blue-white. The hottest exceed 150,000 degrees.", icon: "Inference. The blue is deeper than in reality."),
        Step(id: 1, heat: "About 10,000 °C", color: rgb(0xDD, 0xF3, 0xFF), star: "White, as the name says.", icon: "The inner fire during inference."),
        Step(id: 2, heat: "About 6,000 °C", color: rgb(0xFF, 0xE0, 0x8F), star: "Warm white, close to the temperature of the Sun.", icon: "Ready"),
        Step(id: 3, heat: "About 4,000 °C", color: rgb(0xFF, 0x8A, 0x3D), star: "Orange: ancient, among the coldest observed.", icon: "Loading"),
        Step(id: 4, heat: "Cold", color: rgb(0x16, 0x16, 0x16), star: "Black dwarf: it no longer gives off visible light. Only a theory for now.", icon: "Off"),
    ]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 12) {
            GridRow {
                Color.clear.frame(width: 22, height: 1)
                Text("Surface"); Text("The star"); Text("The icon")
            }
            .font(.callout).foregroundStyle(.secondary)
            ForEach(steps) { s in
                GridRow {
                    Circle().fill(s.color).overlay { Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 1) }.frame(width: 22, height: 22)
                    Text(s.heat).fontWeight(.medium).monospacedDigit().fixedSize()
                    Text(s.star).fixedSize(horizontal: false, vertical: true)
                    Text(s.icon).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .background(Color(white: scheme == .dark ? 0.17 : 0.95), in: .rect(cornerRadius: 12))
    }
}
