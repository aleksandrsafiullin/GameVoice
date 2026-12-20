import Foundation

// MARK: - Speech queue item

public struct SpeechItem: Equatable {
    public let id: UUID
    public let text: String
    public let normalized: String
    public let speaker: String?
    public let voiceAssignment: VoiceAssignment?
    public let enqueuedAt: Double
    /// Shared by successive OCR updates to the same subtitle block.
    public let subtitleID: UUID?

    /// `enqueuedAt` defaults to now; pass a value for deterministic testing.
    public init(
        text: String,
        normalized: String = "",
        speaker: String? = nil,
        voiceAssignment: VoiceAssignment? = nil,
        enqueuedAt: Double? = nil,
        subtitleID: UUID? = nil
    ) {
        self.id = UUID()
        self.text = text
        self.normalized = normalized.isEmpty ? normalizeForCompare(text) : normalized
        self.speaker = speaker
        self.voiceAssignment = voiceAssignment
        self.enqueuedAt = enqueuedAt ?? ProcessInfo.processInfo.systemUptime
        self.subtitleID = subtitleID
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

    private let speak: @Sendable (SpeechItem) async throws -> Void
    private let cancel: (@Sendable () -> Void)?

    private var queue: [SpeechItem] = []
    private let lock = NSLock()
    private var workerTask: Task<Void, Never>?
    private var activeSpeech: Task<Void, Error>?
    private var activeSubtitleID: UUID?
    private var isRunning = false

    // Stats counters (read on any thread under lock)
    public private(set) var spokenCount: Int = 0
    public private(set) var droppedCount: Int = 0
    public private(set) var errorCount: Int = 0

    public convenience init(
        dropPolicy: DropPolicy = .natural,
        maxQueueSize: Int = 2,
        maxAgeSec: Double = 3.0,
        synthesize: @escaping @Sendable (SpeechItem) async throws -> Data,
        play: @escaping @Sendable (SpeechItem, Data) async throws -> Void,
        cancel: (@Sendable () -> Void)? = nil,
        callbacks: SpeechQueueCallbacks = SpeechQueueCallbacks()
    ) {
        self.init(
            dropPolicy: dropPolicy, maxQueueSize: maxQueueSize, maxAgeSec: maxAgeSec,
            speak: { item in
                let data = try await synthesize(item)
                try Task.checkCancellation()
                try await play(item, data)
            }, cancel: cancel, callbacks: callbacks
        )
    }

    public init(
        dropPolicy: DropPolicy = .natural,
        maxQueueSize: Int = 2,
        maxAgeSec: Double = 3.0,
        speak: @escaping @Sendable (SpeechItem) async throws -> Void,
        cancel: (@Sendable () -> Void)? = nil,
        callbacks: SpeechQueueCallbacks = SpeechQueueCallbacks()
    ) {
        self.dropPolicy = dropPolicy
        self.maxQueueSize = maxQueueSize
        self.maxAgeSec = maxAgeSec
        self.speak = speak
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
        activeSubtitleID = nil
        let interrupted = activeSpeech
        lock.unlock()
        interrupted?.cancel()
        cancel?()
    }

    public func enqueue(_ item: SpeechItem) {
        lock.lock()
        switch dropPolicy {
        case .fast:
            let latestSubtitleID = queue.isEmpty ? activeSubtitleID : queue.last?.subtitleID
            if let subtitleID = item.subtitleID, subtitleID == latestSubtitleID {
                queue.append(item)
                lock.unlock()
                ensureWorkerRunning()
                return
            }
            let old = queue
            queue.removeAll()
            queue.append(item)
            droppedCount += old.count
            let interrupted = activeSpeech
            lock.unlock()
            interrupted?.cancel()
            cancel?()
            for dropped in old {
                callbacks.onDropped?(dropped, "fast-mode interrupt")
            }
        case .natural:
            dropStale()
            if belongsToActiveSubtitle(item) {
                let nextSubtitle = queue.firstIndex { !belongsToActiveSubtitle($0) } ?? queue.endIndex
                queue.insert(item, at: nextSubtitle)
                lock.unlock()
                ensureWorkerRunning()
                return
            }
            var dropped: [SpeechItem] = []
            while queue.count >= max(1, maxQueueSize), let index = queue.firstIndex(where: { queued in
                !belongsToActiveSubtitle(queued) && (item.subtitleID == nil || item.subtitleID != queued.subtitleID)
            }) {
                let d = queue.remove(at: index)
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
        activeSubtitleID = nil
        let interrupted = activeSpeech
        lock.unlock()
        interrupted?.cancel()
        cancel?()
        for dropped in old { callbacks.onDropped?(dropped, "cleared") }
    }

    /// Drop waiting subtitles. Natural mode keeps continuations of the active subtitle.
    public func dropPending(reason: String = "episode replaced") {
        lock.lock()
        let old: [SpeechItem]
        if dropPolicy == .natural, activeSubtitleID != nil {
            old = queue.filter { !belongsToActiveSubtitle($0) }
            queue.removeAll { !belongsToActiveSubtitle($0) }
        } else {
            old = queue
            queue.removeAll()
        }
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
        defer { lock.unlock() }
        guard workerTask == nil, isRunning else { return }
        workerTask = Task<Void, Never>.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await self.runWorker()
        }
    }

    private func runWorker() async {
        while let (item, task) = takeNext() {
            let result = await task.result
            finish(result, item: item, wasCancelled: task.isCancelled)
        }
    }

    private func takeNext() -> (SpeechItem, Task<Void, Error>)? {
        lock.lock()
        defer { lock.unlock() }
        dropStale()
        guard isRunning, !queue.isEmpty else {
            // Release ownership under the same lock as enqueue so no item is stranded.
            workerTask = nil
            activeSubtitleID = nil
            return nil
        }
        let item = queue.removeFirst()
        activeSubtitleID = item.subtitleID
        let task = Task { [speak, onSpeak = callbacks.onSpeak] in
            try Task.checkCancellation()
            onSpeak?(item)
            try await speak(item)
        }
        activeSpeech = task
        return (item, task)
    }

    private func finish(_ result: Result<Void, Error>, item: SpeechItem, wasCancelled: Bool) {
        lock.lock()
        activeSpeech = nil
        if wasCancelled {
            droppedCount += 1
        } else {
            switch result {
            case .success: spokenCount += 1
            case .failure(let error) where error is CancellationError: droppedCount += 1
            case .failure: errorCount += 1
            }
        }
        lock.unlock()
        if wasCancelled {
            callbacks.onDropped?(item, "interrupted")
            return
        }
        switch result {
        case .success: callbacks.onDone?(item)
        case .failure(let error) where error is CancellationError: callbacks.onDropped?(item, "interrupted")
        case .failure(let error): callbacks.onError?(item, error)
        }
    }

    // Must be called with lock held
    private func dropStale() {
        let cutoff = ProcessInfo.processInfo.systemUptime - maxAgeSec
        let before = queue.count
        queue.removeAll { $0.enqueuedAt < cutoff && !belongsToActiveSubtitle($0) }
        droppedCount += before - queue.count
    }

    // Must be called with lock held.
    private func belongsToActiveSubtitle(_ item: SpeechItem) -> Bool {
        item.subtitleID != nil && item.subtitleID == activeSubtitleID
    }
}
