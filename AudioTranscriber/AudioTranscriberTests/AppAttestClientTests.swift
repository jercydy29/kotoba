import CryptoKit
import Foundation
import XCTest
@testable import AudioTranscriber

private final class TestAttestService: AppAttestServicing {
    var isSupported = true
    private let lock = NSLock()
    private var keys = 0
    var generatedKeys: Int { lock.withLock { keys } }
    func generateKey() async throws -> String {
        lock.withLock { keys += 1; return "fresh-\(keys)" }
    }
    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data { Data("attestation".utf8) }
    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data { clientDataHash }
}

private final class AttestTestState {
    let lock = NSLock()
    var challenges = 0
    var requests: [URLRequest] = []
    var statuses: [Int] = []
    var unknownKey = true
    var active = 0
    var peakActive = 0
    var delay: TimeInterval = 0
    var didStart: (() -> Void)?

    func response(for request: URLRequest) -> (Int, Data, TimeInterval) {
        lock.withLock {
            if request.url!.path.hasSuffix("app-attest-challenge") {
                challenges += 1
                return (200, Data("{\"challenge\":\"challenge-\(challenges)\"}".utf8), 0)
            }
            if request.url!.path.hasSuffix("app-attest-register") { return (200, Data("{}".utf8), 0) }
            requests.append(request)
            active += 1
            peakActive = max(peakActive, active)
            didStart?()
            let status = statuses.isEmpty ? 200 : statuses.removeFirst()
            let detail = unknownKey ? "unknown_app_attest_key" : "invalid_app_attest"
            return (status, Data("{\"detail\":\"\(detail)\",\"error\":\"test rejection\"}".utf8), delay)
        }
    }
    func finished(_ request: URLRequest) {
        if request.url!.path.hasSuffix("translate") { lock.withLock { active -= 1 } }
    }
}

private final class AttestTestProtocol: URLProtocol {
    static var state = AttestTestState()
    private let lock = NSLock()
    private var stopped = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let state = Self.state
        let (status, data, delay) = state.response(for: request)
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            state.finished(request)
            guard !lock.withLock({ stopped }) else { return }
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() { lock.withLock { stopped = true } }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)
    func now() -> Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current += seconds } }
}

final class AppAttestClientTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var session: URLSession!
    private var service: TestAttestService!
    private var client: AppAttestClient!
    private var state: AttestTestState!

    override func setUp() {
        super.setUp()
        suite = "AppAttestClientTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.set("stale-key", forKey: "appAttestKeyID")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AttestTestProtocol.self]
        session = URLSession(configuration: config)
        service = TestAttestService()
        state = AttestTestState()
        AttestTestProtocol.state = state
        client = AppAttestClient(session: session, service: service, defaults: defaults,
                                baseURL: URL(string: "https://test.invalid/api")!, subscriptionProvider: { nil })
    }

    override func tearDown() {
        session.invalidateAndCancel()
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func request() -> URLRequest {
        var request = URLRequest(url: URL(string: "https://test.invalid/api/translate")!)
        request.httpMethod = "POST"
        return request
    }

    func testUnknownKeyRetriesOnceWithFreshChallengeAndExactSignedBytes() async throws {
        state.statuses = [401, 200]
        let body = try JSONSerialization.data(withJSONObject: ["text": "tea/coffee 雪\nline", "nested": ["a": "✓"]])
        let (_, response) = try await client.data(for: request(), body: body)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(service.generatedKeys, 1)
        XCTAssertEqual(state.requests.count, 2)
        XCTAssertEqual(defaults.string(forKey: "appAttestKeyID"), "fresh-1")
        var challenges: [String] = []
        for request in state.requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-App-Attest-Version"), "2")
            let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: try requestBody(request)) as? [String: String])
            let signed = try XCTUnwrap(envelope["signedPayload"]).data(using: .utf8)!
            let authentication = try XCTUnwrap(request.value(forHTTPHeaderField: "X-App-Attest")).data(using: .utf8)!
            let header = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(base64Encoded: authentication)!) as? [String: String])
            XCTAssertEqual(Data(base64Encoded: header["assertion"]!), Data(SHA256.hash(data: signed)))
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: signed) as? [String: Any])
            XCTAssertEqual(payload["path"] as? String, "/api/translate")
            XCTAssertEqual(payload["method"] as? String, "POST")
            let decoded = try XCTUnwrap(payload["body"] as? [String: Any])
            XCTAssertEqual(decoded["text"] as? String, "tea/coffee 雪\nline")
            challenges.append(try XCTUnwrap(decoded["challenge"] as? String))
        }
        XCTAssertNotEqual(challenges[0], challenges[1])
    }

    func testSubscriptionProofAndStableRequestIDAreInsideSignedPayload() async throws {
        client = AppAttestClient(session: session, service: service, defaults: defaults,
                                baseURL: URL(string: "https://test.invalid/api")!,
                                subscriptionProvider: { "verified-storekit-jws" })
        state.statuses = [401, 200]
        _ = try await client.data(for: request(), body: Data("{}".utf8))
        var requestIDs: [String] = []
        for request in state.requests {
            let outer = try XCTUnwrap(JSONSerialization.jsonObject(with: try requestBody(request)) as? [String: String])
            let signed = try XCTUnwrap(outer["signedPayload"]).data(using: .utf8)!
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: signed) as? [String: Any])
            let body = try XCTUnwrap(payload["body"] as? [String: Any])
            XCTAssertEqual(body["subscriptionTransaction"] as? String, "verified-storekit-jws")
            requestIDs.append(try XCTUnwrap(body["requestId"] as? String))
        }
        XCTAssertEqual(requestIDs[0], requestIDs[1])
    }

    func testStreamingRecoveryUsesFreshKeyAndReturnsResponseBytes() async throws {
        state.statuses = [401, 200]
        let (bytes, response) = try await client.bytes(for: request(), body: Data("{}".utf8))
        var received = Data()
        for try await byte in bytes { received.append(byte) }
        XCTAssertFalse(received.isEmpty)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(service.generatedKeys, 1)
        XCTAssertEqual(state.requests.count, 2)
    }

    func testOrdinaryAuthenticationFailureAndStorageFailureDoNotResetKey() async throws {
        for status in [401, 503] {
            state.statuses = [status]
            state.unknownKey = false
            let (_, response) = try await client.data(for: request(), body: Data("{}".utf8))
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, status)
            XCTAssertEqual(service.generatedKeys, 0)
            XCTAssertEqual(defaults.string(forKey: "appAttestKeyID"), "stale-key")
        }
    }

    func testUnknownKeyRecoveryIsBounded() async throws {
        state.statuses = [401, 401, 200]
        let (_, response) = try await client.data(for: request(), body: Data("{}".utf8))
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 401)
        XCTAssertEqual(state.requests.count, 2)
        XCTAssertEqual(service.generatedKeys, 1)
    }

    func testQueuedCancellationDoesNotSendOrBlockNextRequest() async throws {
        let started = expectation(description: "first request started")
        state.didStart = { started.fulfill() }
        state.delay = 0.15
        let client = self.client!
        let request = request()
        let first = Task { try await client.data(for: request, body: Data("{}".utf8)) }
        await fulfillment(of: [started], timeout: 2)
        state.lock.withLock { state.didStart = nil }
        let cancelled = Task { try await client.data(for: request, body: Data("{}".utf8)) }
        try await Task.sleep(nanoseconds: 10_000_000)
        cancelled.cancel()
        do { _ = try await cancelled.value; XCTFail("Expected cancellation") } catch is CancellationError {} catch { XCTFail("Unexpected: \(error)") }
        let next = Task { try await client.data(for: request, body: Data("{}".utf8)) }
        _ = try await first.value
        _ = try await next.value
        XCTAssertEqual(state.requests.count, 2)
        XCTAssertEqual(state.peakActive, 1)
    }

    func testNextRequestUsesTheChallengePrefetchedAfterThePreviousOne() async throws {
        state.unknownKey = false
        _ = try await client.data(for: request(), body: Data("{}".utf8))
        let fetchedBefore = try await challengeCountAfterPrefetch()
        _ = try await client.data(for: request(), body: Data("{}".utf8))
        let used = try challengeNumber(in: state.requests[1])
        XCTAssertLessThanOrEqual(used, fetchedBefore, "The second request fetched its challenge instead of using the prefetched one")
        XCTAssertNotEqual(used, try challengeNumber(in: state.requests[0]))
    }

    func testPrefetchedChallengeOlderThanFourMinutesIsReplaced() async throws {
        let clock = TestClock()
        client = AppAttestClient(session: session, service: service, defaults: defaults,
                                baseURL: URL(string: "https://test.invalid/api")!,
                                subscriptionProvider: { nil }, now: { clock.now() })
        state.unknownKey = false
        _ = try await client.data(for: request(), body: Data("{}".utf8))
        let fetchedBefore = try await challengeCountAfterPrefetch()
        clock.advance(4 * 60 + 1)
        _ = try await client.data(for: request(), body: Data("{}".utf8))
        XCTAssertGreaterThan(try challengeNumber(in: state.requests[1]), fetchedBefore)
    }

    /// Waits for the background prefetch that follows a request, then returns how many challenges exist.
    private func challengeCountAfterPrefetch() async throws -> Int {
        for _ in 0..<200 {
            let count = state.lock.withLock { state.challenges }
            if count >= 2 { return count }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("No challenge was prefetched")
        return 0
    }

    private func challengeNumber(in request: URLRequest) throws -> Int {
        let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: try requestBody(request)) as? [String: String])
        let signed = try XCTUnwrap(envelope["signedPayload"]).data(using: .utf8)!
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: signed) as? [String: Any])
        let challenge = try XCTUnwrap((payload["body"] as? [String: Any])?["challenge"] as? String)
        return try XCTUnwrap(Int(challenge.replacingOccurrences(of: "challenge-", with: "")))
    }

    private func requestBody(_ request: URLRequest) throws -> Data {
        if let data = request.httpBody { return data }
        let stream = try XCTUnwrap(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
