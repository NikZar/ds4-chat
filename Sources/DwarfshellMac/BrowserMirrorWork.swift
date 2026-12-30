import CoreGraphics
import DwarfshellCore
import Observation

/// The page the agent's browser shows, as a picture taken again every two seconds.
@MainActor @Observable
final class BrowserMirrorWork {
    private(set) var picture: BrowserPicture?
    private(set) var image: CGImage?

    func watch(_ project: String, in workshop: Workshop) async {
        while !Task.isCancelled {
            take(await workshop.browserPicture(in: project))
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// The same picture again, or none because the browser is busy, changes nothing.
    func take(_ new: BrowserPicture?) {
        if let new, new != picture { image = new.image.cgImage; picture = new }
    }
}
