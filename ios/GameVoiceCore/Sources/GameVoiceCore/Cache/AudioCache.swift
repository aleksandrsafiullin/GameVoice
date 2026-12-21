import Foundation

// MARK: - Audio cache keyed by (provider, voice, text)

public final class AudioCache {
    private let directory: URL
    private let maxBytes: Int
    private let lock = NSLock()

    public init(directory: URL? = nil, maxBytes: Int = 100 * 1024 * 1024) {
        if let directory {
            self.directory = directory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            self.directory = caches.appendingPathComponent("GameVoiceAudioCache", isDirectory: true)
        }
        self.maxBytes = maxBytes
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    public func get(provider: String, voice: String, text: String) -> Data? {
        let key = cacheKey(provider: provider, voice: voice, text: text)
        let url = fileURL(for: key)
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: url) else { return nil }
        // Touch modification date for LRU
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    public func set(provider: String, voice: String, text: String, data: Data) {
        let key = cacheKey(provider: provider, voice: voice, text: text)
        let url = fileURL(for: key)
        lock.lock(); defer { lock.unlock() }
        try? data.write(to: url, options: .atomic)
        evictIfNeeded()
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        ) else { return }
        for item in items { try? FileManager.default.removeItem(at: item) }
    }

    public var sizeBytes: Int {
        lock.lock(); defer { lock.unlock() }
        return currentSize()
    }

    // MARK: - Private

    private func cacheKey(provider: String, voice: String, text: String) -> String {
        let combined = "\(provider)|\(voice)|\(text)"
        return djb2Hash(combined)
    }

    private func djb2Hash(_ string: String) -> String {
        // FNV-1a 64-bit — good enough for a local cache key
        var hash: UInt64 = 14695981039346656037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "%016llx", hash)
    }

    private func fileURL(for key: String) -> URL {
        directory.appendingPathComponent(key + ".aac")
    }

    private func currentSize() -> Int {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        return items.compactMap {
            (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        }.reduce(0, +)
    }

    private func evictIfNeeded() {
        guard currentSize() > maxBytes else { return }
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else { return }
        // Sort oldest first
        let sorted = items.compactMap { url -> (URL, Date)? in
            guard let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                  let date = attrs.contentModificationDate else { return nil }
            return (url, date)
        }.sorted { $0.1 < $1.1 }

        for (url, _) in sorted {
            guard currentSize() > maxBytes else { break }
            try? FileManager.default.removeItem(at: url)
        }
    }
}
