import Foundation

// MARK: - Speech queue item

public struct SpeechItem: Equatable {
    public let id: UUID
    public let text: String
    public let normalized: String
    public let speaker: String?
    public let voiceAssignment: VoiceAssignment?
    public let enqueuedAt: Double

    /// `enqueuedAt` defaults to now; pass a value for deterministic testing.
    public init(
        text: String,
        normalized: String = "",
        speaker: String? = nil,
        voiceAssignment: VoiceAssignment? = nil,
        enqueuedAt: Double? = nil
    ) {
        self.id = UUID()
        self.text = text
        self.normalized = normalized.isEmpty ? normalizeForCompare(text) : normalized
        self.speaker = speaker
        self.voiceAssignment = voiceAssignment
        self.enqueuedAt = enqueuedAt ?? ProcessInfo.processInfo.systemUptime
    }
}

// MARK: - Queue callbacks

public struct SpeechQueueCallbacks: Sendable {
    public var onSpeak: (@Sendable (SpeechItem) -> Void)?
    public var onDone: (@Sendable (SpeechItem) -> Void)?
    public var onDropped: (@Sendable (SpeechItem, String) -> Void)?
    public var onError: (@Sendable (SpeechItem, Error) -> Void)?

    public init() {}
}

// MARK: - Queue manager

/// Thread-safe speech queue.
/// New lines never wait behind stale ones (drop/skip policy).
/// In-flight synthesis for an obsolete line can be cancelled.
public final class SpeechQueueManager: @unchecked Sendable {
    public var dropPolicy: DropPolicy
    public var maxQueueSize: Int
    public var maxAgeSec: Double
    public var callbacks: SpeechQueueCallbacks

    private let synthesize: @Sendable (SpeechItem) async throws -> Data
    private let play: @Sendable (SpeechItem, Data) async throws -> Void
    private let cancel: (@Sendable () -> Void)?

    private var queue: [SpeechItem] = []
    private let lock = NSLock()
    private var workerTask: Task<Void, Never>?
    private var isRunning = false

    // Stats counters (read on any thread under lock)
    public private(set) var spokenCount: Int = 0
    public private(set) var droppedCount: Int = 0
    public private(set) var errorCount: Int = 0

    public init(
        dropPolicy: DropPolicy = .natural,
        maxQueueSize: Int = 2,
        maxAgeSec: Double = 3.0,
        synthesize: @escaping @Sendable (SpeechItem) async throws -> Data,
        play: @escaping @Sendable (SpeechItem, Data) async throws -> Void,
        cancel: (@Sendable () -> Void)? = nil,
        callbacks: SpeechQueueCallbacks = SpeechQueueCallbacks()
    ) {
        self.dropPolicy = dropPolicy
        self.maxQueueSize = maxQueueSize
        self.maxAgeSec = maxAgeSec
        self.synthesize = synthesize
        self.play = play
        self.cancel = cancel
        self.callbacks = callbacks
    }

    public func start() {
        lock.lock()
        isRunning = true
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        isRunning = false
        queue.removeAll()
        lock.unlock()
        cancel?()
        workerTask?.cancel()
        workerTask = nil
    }

    public func enqueue(_ item: SpeechItem) {
        lock.lock()
        switch dropPolicy {
        case .fast:
            let old = queue
            queue.removeAll()
            queue.append(item)
            droppedCount += old.count
            lock.unlock()
            cancel?()
            for dropped in old {
                callbacks.onDropped?(dropped, "fast-mode interrupt")
            }
        case .natural:
            dropStale()
            var dropped: [SpeechItem] = []
            while queue.count >= maxQueueSize {
                let d = queue.removeFirst()
                droppedCount += 1
                dropped.append(d)
            }
            queue.append(item)
            lock.unlock()
            for d in dropped { callbacks.onDropped?(d, "queue full") }
        }
        ensureWorkerRunning()
    }

    public func clearQueue() {
        lock.lock()
        let old = queue
        queue.removeAll()
        lock.unlock()
        cancel?()
        for dropped in old { callbacks.onDropped?(dropped, "cleared") }
    }

    /// Drop waiting items only. Does **not** cancel in-flight synth/playback
    /// (never cut the current utterance mid-word).
    public func dropPending(reason: String = "episode replaced") {
        lock.lock()
        let old = queue
        queue.removeAll()
        droppedCount += old.count
        lock.unlock()
        for dropped in old {
            callbacks.onDropped?(dropped, reason)
        }
    }

    public var queueDepth: Int {
        lock.lock()
        defer { lock.unlock() }
        return queue.count
    }

    // MARK: - Private

    private func ensureWorkerRunning() {
        lock.lock()
        let needNew = (workerTask == nil || workerTask!.isCancelled) && isRunning
        lock.unlock()
        guard needNew else { return }
        let task = Task<Void, Never>.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.runWorker()
        }
        lock.lock()
        workerTask = task
        lock.unlock()
    }

    private func runWorker() async {
        while true {
            lock.lock()
            guard isRunning else { lock.unlock(); break }
            dropStale()
            let item: SpeechItem? = queue.isEmpty ? nil : queue.removeFirst()
            lock.unlock()

            guard let item else { break }

            let age = ProcessInfo.processInfo.systemUptime - item.enqueuedAt
            if age > maxAgeSec {
                callbacks.onDropped?(item, "stale (\(String(format: "%.1f", age))s)")
                lock.lock(); droppedCount += 1; lock.unlock()
                continue
            }

            callbacks.onSpeak?(item)
            do {
                let audio = try await synthesize(item)
                lock.lock()
                let stillRunning = isRunning
                lock.unlock()
                guard stillRunning else { break }
                try await play(item, audio)
                callbacks.onDone?(item)
                lock.lock(); spokenCount += 1; lock.unlock()
            } catch {
                guard !(error is CancellationError) else { break }
                callbacks.onError?(item, error)
                lock.lock(); errorCount += 1; lock.unlock()
            }
        }
        lock.lock()
        workerTask = nil
        lock.unlock()
    }

    // Must be called with lock held
    private func dropStale() {
        let cutoff = ProcessInfo.processInfo.systemUptime - maxAgeSec
        let before = queue.count
        queue = queue.filter { $0.enqueuedAt >= cutoff }
        droppedCount += before - queue.count
    }
}
