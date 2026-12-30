import Foundation

/// Something that went wrong, in words made for the user: whoever catches it shows them as they are.
/// Every part of the app throws it, not only the chats.
public struct Problem: LocalizedError, Sendable {
    public var errorDescription: String?
    /// Words of the app, which are translated.
    public init(_ s: LocalizedStringResource) { errorDescription = String(localized: s) }
    /// Text that comes from elsewhere.
    @_disfavoredOverload
    public init(_ s: String) { errorDescription = s }
}
