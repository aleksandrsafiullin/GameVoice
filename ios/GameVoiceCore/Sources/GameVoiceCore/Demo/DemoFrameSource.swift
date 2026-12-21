import Foundation

// MARK: - Demo frame source
// Feeds bundled test PNGs through the OCR pipeline so the app works in Simulator
// and in CI without a real camera.

public struct DemoFrame {
    public let imageName: String
    public let imageData: Data
    public let expectedText: String   // For test assertions

    public init(imageName: String, imageData: Data, expectedText: String = "") {
        self.imageName = imageName
        self.imageData = imageData
        self.expectedText = expectedText
    }
}

public protocol FrameSourceProtocol {
    var isDemo: Bool { get }
    /// Called by OCR pipeline to request the next frame.
    /// Returns nil when demo playback has finished.
    func nextFrame() -> Data?
    func reset()
}

public final class DemoFrameSource: FrameSourceProtocol {
    public let isDemo = true
    private let frames: [DemoFrame]
    private var index: Int = 0
    private var repeatFrames: Bool

    public init(frames: [DemoFrame], repeatFrames: Bool = true) {
        self.frames = frames
        self.repeatFrames = repeatFrames
    }

    public func nextFrame() -> Data? {
        guard !frames.isEmpty else { return nil }
        let frame = frames[index % frames.count]
        index += 1
        if !repeatFrames && index >= frames.count { return nil }
        return frame.imageData
    }

    public func reset() { index = 0 }

    public var currentExpectedText: String {
        guard !frames.isEmpty else { return "" }
        return frames[(index - 1) % frames.count].expectedText
    }

    /// Convenience: load demo frames from a bundle directory.
    public static func fromBundle(
        _ bundle: Bundle,
        fileNames: [(name: String, expected: String)]
    ) -> DemoFrameSource {
        let loaded = fileNames.compactMap { entry -> DemoFrame? in
            guard let url = bundle.url(forResource: entry.name, withExtension: nil),
                  let data = try? Data(contentsOf: url) else {
                return nil
            }
            return DemoFrame(imageName: entry.name, imageData: data, expectedText: entry.expected)
        }
        return DemoFrameSource(frames: loaded)
    }
}
