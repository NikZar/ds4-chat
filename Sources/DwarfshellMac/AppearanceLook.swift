import AppKit
import DwarfshellCore

extension Appearance {
    /// What macOS calls it. Nil follows the Mac.
    var native: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
