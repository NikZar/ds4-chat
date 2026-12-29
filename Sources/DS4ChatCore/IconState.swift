/// What the app's icon has to say. The fire tells about the engine, the
/// monolith speaks to the user.
public struct IconState: Equatable, Sendable {
    public enum Fire: Equatable, Sendable { case off, loading, ready, inference, command }
    public enum Light: Equatable, Sendable { case off, unread, waiting }
    public var fire: Fire
    public var light: Light

    public init(fire: Fire, light: Light = .off) { self.fire = fire; self.light = light }

    public init(server: ServerController.State, activity: ChatEngine.Activity, waiting: Bool, unread: Bool) {
        light = waiting ? .waiting : unread ? .unread : .off
        switch server {
        case .stopped, .stopping, .failed: fire = .off
        case .starting: fire = .loading
        case .ready:
            switch activity {
            case _ where waiting: fire = .ready
            case .idle, .confirming: fire = .ready
            case .reading, .thinking, .answering, .compacting: fire = .inference
            case .saving, .running, .restoring: fire = .command
            }
        }
    }
}
