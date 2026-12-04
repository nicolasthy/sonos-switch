import Foundation
import Testing
@testable import SpotifyKit

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    private var now = epoch

    var fetches: Int { lock.withLock { value } }
    var date: Date { lock.withLock { now } }

    func bump() { lock.withLock { value += 1 } }
    func advance(_ seconds: TimeInterval) { lock.withLock { now = now.addingTimeInterval(seconds) } }
}

private func makeCache(_ counter: Counter) -> DeviceCache {
    DeviceCache(
        fetch: {
            counter.bump()
            return [SpotifyDevice(id: "d\(counter.fetches)", name: "Mac", type: "Computer")]
        },
        clock: { counter.date }
    )
}

@Test func firstReadFetchesAndSecondWithinMaxAgeDoesNot() async throws {
    let counter = Counter()
    let cache = makeCache(counter)
    let first = try await cache.cachedOrFresh(maxAge: 30)
    counter.advance(10)
    let second = try await cache.cachedOrFresh(maxAge: 30)
    #expect(first == second)
    #expect(counter.fetches == 1)
}

@Test func entryOlderThanMaxAgeRefetches() async throws {
    let counter = Counter()
    let cache = makeCache(counter)
    _ = try await cache.cachedOrFresh(maxAge: 30)
    counter.advance(30.5)
    let refreshed = try await cache.cachedOrFresh(maxAge: 30)
    #expect(refreshed.first?.id == "d2")
    #expect(counter.fetches == 2)
}

@Test func entryExactlyAtMaxAgeIsStillFresh() async throws {
    let counter = Counter()
    let cache = makeCache(counter)
    _ = try await cache.cachedOrFresh(maxAge: 30)
    counter.advance(30)
    _ = try await cache.cachedOrFresh(maxAge: 30)
    #expect(counter.fetches == 1)
}

@Test func zeroMaxAgeAlwaysRefetchesAfterTimePasses() async throws {
    let counter = Counter()
    let cache = makeCache(counter)
    _ = try await cache.cachedOrFresh(maxAge: 0)
    counter.advance(0.1)
    _ = try await cache.cachedOrFresh(maxAge: 0)
    #expect(counter.fetches == 2)
}

@Test func invalidateForcesRefetch() async throws {
    let counter = Counter()
    let cache = makeCache(counter)
    _ = try await cache.cachedOrFresh(maxAge: 30)
    await cache.invalidate()
    _ = try await cache.cachedOrFresh(maxAge: 30)
    #expect(counter.fetches == 2)
}

@Test func failedFetchDoesNotPoisonCache() async throws {
    let counter = Counter()
    let cache = DeviceCache(
        fetch: {
            counter.bump()
            if counter.fetches == 1 { throw SpotifyError.apiFailed(status: 500) }
            return []
        },
        clock: { counter.date }
    )
    await #expect(throws: SpotifyError.apiFailed(status: 500)) { try await cache.cachedOrFresh(maxAge: 30) }
    #expect(try await cache.cachedOrFresh(maxAge: 30).isEmpty)
    #expect(counter.fetches == 2)
}
