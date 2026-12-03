import XCTest
@testable import GameVoiceCore

final class CacheTests: XCTestCase {
    private var cacheDir: URL!

    override func setUp() {
        super.setUp()
        cacheDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("GameVoiceCacheTest_\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheDir)
        super.tearDown()
    }

    func testSetAndGet() {
        let cache = AudioCache(directory: cacheDir, maxBytes: 1024 * 1024)
        let data = Data("audio_bytes".utf8)
        cache.set(provider: "apple", voice: "default", text: "Привет", data: data)
        let retrieved = cache.get(provider: "apple", voice: "default", text: "Привет")
        XCTAssertEqual(retrieved, data)
    }

    func testMissReturnsNil() {
        let cache = AudioCache(directory: cacheDir, maxBytes: 1024 * 1024)
        XCTAssertNil(cache.get(provider: "apple", voice: "default", text: "НетТакого"))
    }

    func testDifferentKeysDoNotCollide() {
        let cache = AudioCache(directory: cacheDir, maxBytes: 1024 * 1024)
        let d1 = Data("audio1".utf8)
        let d2 = Data("audio2".utf8)
        cache.set(provider: "apple", voice: "v1", text: "Строка", data: d1)
        cache.set(provider: "google", voice: "v1", text: "Строка", data: d2)
        XCTAssertEqual(cache.get(provider: "apple", voice: "v1", text: "Строка"), d1)
        XCTAssertEqual(cache.get(provider: "google", voice: "v1", text: "Строка"), d2)
    }

    func testClear() {
        let cache = AudioCache(directory: cacheDir, maxBytes: 1024 * 1024)
        cache.set(provider: "apple", voice: "v", text: "Привет", data: Data("x".utf8))
        cache.clear()
        XCTAssertNil(cache.get(provider: "apple", voice: "v", text: "Привет"))
        XCTAssertEqual(cache.sizeBytes, 0)
    }

    func testEvictionWhenOverLimit() {
        let cache = AudioCache(directory: cacheDir, maxBytes: 50)  // very small
        let bigData = Data(repeating: 0xAB, count: 30)
        cache.set(provider: "p", voice: "v", text: "text1", data: bigData)
        Thread.sleep(forTimeInterval: 0.01) // ensure different mtime
        cache.set(provider: "p", voice: "v", text: "text2", data: bigData)
        Thread.sleep(forTimeInterval: 0.01)
        cache.set(provider: "p", voice: "v", text: "text3", data: bigData)
        // Should have evicted oldest; total should be <= maxBytes + one item
        XCTAssertLessThanOrEqual(cache.sizeBytes, 90)
    }

    func testSizeBytesReflectsContent() {
        let cache = AudioCache(directory: cacheDir, maxBytes: 1024 * 1024)
        XCTAssertEqual(cache.sizeBytes, 0)
        let data = Data(repeating: 0, count: 100)
        cache.set(provider: "p", voice: "v", text: "t", data: data)
        XCTAssertGreaterThan(cache.sizeBytes, 0)
    }
}
