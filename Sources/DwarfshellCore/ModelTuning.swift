import Foundation

/// What ds4 can change in how it runs a model: a direction to tone down or
/// accentuate ("directional steering"), and how hard the GPU works.
///
/// ds4 takes these options for any model without complaining, also where they do
/// nothing. So the app passes them only to a model that ds4 says it changes, and
/// tells the user when it does not. Nothing here is read by what asks for a yes
/// or sets a limit: it only changes how the model writes.
public struct ModelTuning: Codable, Sendable, Equatable {
    /// The file of directions, made for one model with the tools of ds4.
    public var steeringFile: String?
    /// Below zero tones the direction down, above accentuates it. Zero leaves the model as it is.
    public var steering = 0.0
    /// 100 is all of it. Less keeps the Mac cooler and the replies slower.
    public var power = 100

    public init() {}

    /// What a version of before did not save keeps its value.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        steeringFile = try c.decodeIfPresent(String.self, forKey: .steeringFile)
        steering = try c.decodeIfPresent(Double.self, forKey: .steering) ?? 0
        power = try c.decodeIfPresent(Int.self, forKey: .power) ?? 100
    }

    public static let steeringRange = -2.0...2.0, powerRange = 20...100
    public static let guide = URL(string: "https://github.com/antirez/ds4/blob/main/dir-steering/README.md")!

    /// One direction for each layer, as wide as the model: from the guide of ds4.
    public static let shapes: [String: (rows: Int, width: Int)] = [
        "deepseek-v4-flash": (43, 4096), "deepseek-v4.1-flash": (40, 5120), "glm-5.3-flash": (45, 4096), "qwen3.8-flash-next": (48, 2560),
    ]
    /// The others take the option and ignore it, or refuse to start.
    static let withPower: Set<String> = ["deepseek-v4-flash", "deepseek-v4-pro"]

    public enum Steering: Equatable, Sendable {
        /// Nothing chosen, or a strength of zero.
        case off
        /// Never loaded here: the app does not know yet which model the file is.
        case unknownModel
        case unsupported(model: String)
        case missingFile
        /// The file is for another model.
        case wrongFile(model: String)
        /// What ds4 gets: there a positive number takes the direction away.
        case ready(file: String, ffn: Double)
    }

    public enum Power: Equatable, Sendable { case full, unknownModel, unsupported(model: String), ready(Int) }

    /// `size` gives the bytes of a file, or nil when it cannot be read.
    public func steering(for model: String?, size: (String) -> Int? = Self.bytes) -> Steering {
        guard let file = steeringFile, !file.isEmpty, steering != 0 else { return .off }
        guard let model else { return .unknownModel }
        guard let shape = Self.shapes[model] else { return .unsupported(model: model) }
        guard let found = size(file) else { return .missingFile }
        guard found == shape.rows * shape.width * MemoryLayout<Float32>.size else { return .wrongFile(model: model) }
        let ffn = -min(max(steering, Self.steeringRange.lowerBound), Self.steeringRange.upperBound)
        return .ready(file: file, ffn: ffn)
    }

    public func power(for model: String?) -> Power {
        let p = min(max(power, Self.powerRange.lowerBound), Self.powerRange.upperBound)
        guard p < 100 else { return .full }
        guard let model else { return .unknownModel }
        return Self.withPower.contains(model) ? .ready(p) : .unsupported(model: model)
    }

    /// For ds4-server. Empty unless ds4 changes this model with them.
    public func arguments(for model: String?, size: (String) -> Int? = Self.bytes) -> [String] {
        var out: [String] = []
        if case .ready(let file, let ffn) = steering(for: model, size: size) {
            out += ["--dir-steering-file", file, "--dir-steering-ffn", String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), ffn)]
        }
        if case .ready(let p) = power(for: model) { out += ["--power", "\(p)"] }
        return out
    }

    /// What changes how the model writes, among the arguments: chats that go on after a change say so.
    public static func steeringMark(_ arguments: [String]) -> String {
        guard let i = arguments.firstIndex(of: "--dir-steering-file"), arguments.count > i + 3 else { return "" }
        return arguments[(i + 1)...(i + 3)].joined(separator: " ")
    }

    public static func bytes(_ path: String) -> Int? {
        (try? URL(filePath: path).resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap(\.self)
    }
}
