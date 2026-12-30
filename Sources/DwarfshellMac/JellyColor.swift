import Foundation

/// Shared with the iPhone app, like JellyIcons.swift.
extension Jelly {
    /// "jelly:" and the name of an icon.
    static func named(_ setting: String?) -> Jelly? { allCases.first { "jelly:\($0)" == setting } }

    /// The one of most of it, which the user can change.
    var mainColor: String? {
        switch self {
        case .graduationCap: "977AFF"
        case .lightbulb, .trophy: "FFC544"
        case .rocket: "339CFF"
        case .sprout: "22CA91"
        // Elsewhere, the first.
        default: rawValue.firstMatch(of: #/#(?!FFFFFF)([0-9A-F]{6})/#).map { String($0.1) }
        }
    }

    /// Of another drawing of the same icon, if there is one.
    func drawing(color: String?, of other: String? = nil) -> String {
        let drawing = other ?? rawValue
        guard let color, let mainColor else { return drawing }
        return drawing.replacing("#\(mainColor)", with: "#\(color)")
    }
}
