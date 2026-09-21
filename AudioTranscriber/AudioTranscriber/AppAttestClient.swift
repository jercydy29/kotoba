import CryptoKit
import DeviceCheck
import Foundation
import StoreKit

enum AppAttestClientError: LocalizedError {
    case unsupported
    case invalidChallenge
    case invalidResponse
    case registrationFailed
    case assertionFailed
    case serverRejected(String)

    var errorDescription: String? {
        switch self {
        case .serverRejected(let message):
            return message
        case .unsupported:
            return "Device verification is not available on this device."
        case .invalidChallenge:
            return "Could not start device verification."
        case .invalidResponse:
            return "Device verification returned an invalid response."
        case .registrationFailed:
            return "Could not register this device for secure requests."
        case .assertionFailed:
            return "Could not verify this request."
        }
    }
}

protocol AppAttestServicing {
    var isSupported: Bool { get }
    func generateKey() async throws -> String
    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data
    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data
}

extension DCAppAttestService: AppAttestServicing {}

actor AppAttestClient {
    static let shared = AppAttestClient()

    private let baseURL: URL
    private let keyIDStorageKey = "appAttestKeyID"
    private let service: AppAttestServicing
    private let session: URLSession
    private let defaults: UserDefaults
    private let useDebugAuthentication: Bool
    private let subscriptionProvider: @Sendable () async -> String?
    private var registrationTask: Task<String, Error>?
    private var requestInFlight = false
    private var waitingRequests: [(UUID, CheckedContinuation<Void, Error>)] = []

    init(
        session: URLSession = .shared,
        service: AppAttestServicing = DCAppAttestService.shared,
        defaults: UserDefaults = .standard,
        baseURL: URL = URL(string: "https://transcriber-gamma.vercel.app/api")!,
        useDebugAuthentication: Bool? = nil,
        subscriptionProvider: @escaping @Sendable () async -> String? = { await AppAttestClient.currentSubscription() }
    ) {
        self.session = session
        self.service = service
        self.defaults = defaults
        self.baseURL = baseURL
        self.subscriptionProvider = subscriptionProvider
        #if DEBUG
        self.useDebugAuthentication = useDebugAuthentication ?? true
        #else
        self.useDebugAuthentication = false
        #endif
    }

    // Serialize signing through response headers. Actor isolation alone allows
    // reentrancy at await points and can send App Attest counters out of order.
    private func acquireRequest() async throws {
        try Task.checkCancellation()
        if !requestInFlight {
            requestInFlight = true
            return
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waitingRequests.append((id, continuation))
            }
        } onCancel: {
            Task { await self.cancelWaitingRequest(id) }
        }
    }

    private func cancelWaitingRequest(_ id: UUID) {
        guard let index = waitingRequests.firstIndex(where: { $0.0 == id }) else { return }
        waitingRequests.remove(at: index).1.resume(throwing: CancellationError())
    }

    private func releaseRequest() {
        if waitingRequests.isEmpty {
            requestInFlight = false
        } else {
            waitingRequests.removeFirst().1.resume()
        }
    }

    func data(for request: URLRequest, body: Data) async throws -> (Data, URLResponse) {
        let body = try Self.bodyWithRequestID(body)
        try await acquireRequest()
        defer { releaseRequest() }
        for attempt in 0...1 {
            try Task.checkCancellation()
            let (authenticated, keyID) = try await authenticate(request, body: body)
            let result = try await session.data(for: authenticated)
            if attempt == 0, isUnknownKey(data: result.0, response: result.1), let keyID {
                invalidateKey(keyID)
                continue
            }
            return result
        }
        throw AppAttestClientError.assertionFailed
    }

    func bytes(for request: URLRequest, body: Data) async throws -> (URLSession.AsyncBytes, URLResponse) {
        let body = try Self.bodyWithRequestID(body)
        try await acquireRequest()
        defer { releaseRequest() }
        for attempt in 0...1 {
            try Task.checkCancellation()
            let (authenticated, keyID) = try await authenticate(request, body: body)
            let result = try await session.bytes(for: authenticated)
            guard (result.1 as? HTTPURLResponse)?.statusCode == 401 else { return result }
            var errorData = Data()
            for try await byte in result.0 {
                errorData.append(byte)
                if errorData.count >= 16_384 { break }
            }
            if attempt == 0, isUnknownKey(data: errorData, response: result.1), let keyID {
                invalidateKey(keyID)
                continue
            }
            let json = try? JSONSerialization.jsonObject(with: errorData) as? [String: Any]
            throw AppAttestClientError.serverRejected(json?["error"] as? String ?? "Device verification failed. Please try again.")
        }
        throw AppAttestClientError.assertionFailed
    }

    private func isUnknownKey(data: Data, response: URLResponse) -> Bool {
        guard (response as? HTTPURLResponse)?.statusCode == 401,
              let error = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return error["detail"] as? String == "unknown_app_attest_key"
    }

    private func invalidateKey(_ keyID: String) {
        if defaults.string(forKey: keyIDStorageKey) == keyID {
            defaults.removeObject(forKey: keyIDStorageKey)
        }
    }

    private func authenticate(_ original: URLRequest, body: Data) async throws -> (URLRequest, String?) {
        var request = original
        #if DEBUG
        if useDebugAuthentication {
            request.httpBody = body
            request.setValue("Bearer transcriber-app-2026", forHTTPHeaderField: "Authorization")
            return (request, nil)
        }
        #endif
        guard service.isSupported else { throw AppAttestClientError.unsupported }
        guard var object = try JSONSerialization.jsonObject(with: body) as? [String: Any],
              request.httpMethod == "POST", let path = request.url?.path else {
            throw AppAttestClientError.invalidResponse
        }
        if let proof = await subscriptionProvider() { object["subscriptionTransaction"] = proof }
        let keyID = try await registeredKeyID()
        object["challenge"] = try await requestChallenge()
        let payload = try Self.signedPayload(path: path, body: object)
        try Task.checkCancellation()
        let assertion = try await makeAssertion(keyID: keyID, payload: payload)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["signedPayload": String(decoding: payload, as: UTF8.self)])
        request.setValue(try Self.authenticationHeader(keyID: keyID, assertion: assertion), forHTTPHeaderField: "X-App-Attest")
        request.setValue("2", forHTTPHeaderField: "X-App-Attest-Version")
        return (request, keyID)
    }

    nonisolated static func currentSubscription() async -> String? {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               ["kotoba.pro.monthly", "kotoba.pro.yearly"].contains(transaction.productID),
               transaction.revocationDate == nil, !transaction.isUpgraded {
                return result.jwsRepresentation
            }
        }
        return nil
    }

    private static func bodyWithRequestID(_ data: Data) throws -> Data {
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppAttestClientError.invalidResponse
        }
        if object["requestId"] == nil { object["requestId"] = UUID().uuidString }
        return try canonicalJSONData(from: object)
    }

    static func signedPayload(path: String, body: [String: Any]) throws -> Data {
        // Send the exact bytes that were hashed; the server never reserializes them.
        try canonicalJSONData(from: ["method": "POST", "path": path, "body": body])
    }

    private func registeredKeyID() async throws -> String {
        if let existing = defaults.string(forKey: keyIDStorageKey), !existing.isEmpty {
            return existing
        }

        if let registrationTask {
            return try await registrationTask.value
        }

        let task = Task { try await registerKey() }
        registrationTask = task
        defer { registrationTask = nil }
        return try await task.value
    }

    private func registerKey() async throws -> String {
        let challenge = try await requestChallenge()
        let keyID = try await service.generateKey()
        let challengeHash = Self.sha256Data(Data(challenge.utf8))
        let attestation = try await service.attestKey(keyID, clientDataHash: challengeHash)

        let body: [String: Any] = [
            "keyId": keyID,
            "challenge": challenge,
            "attestation": attestation.base64EncodedString()
        ]
        let payload = try Self.canonicalJSONData(from: body)
        var request = URLRequest(url: baseURL.appendingPathComponent("app-attest-register"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = payload
        request.timeoutInterval = 15

        let (_, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppAttestClientError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            defaults.removeObject(forKey: keyIDStorageKey)
            throw AppAttestClientError.registrationFailed
        }

        defaults.set(keyID, forKey: keyIDStorageKey)
        return keyID
    }

    private func requestChallenge() async throws -> String {
        var request = URLRequest(url: baseURL.appendingPathComponent("app-attest-challenge"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 10

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw AppAttestClientError.invalidChallenge
        }
        guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let challenge = payload["challenge"] as? String,
              !challenge.isEmpty else {
            throw AppAttestClientError.invalidChallenge
        }
        return challenge
    }

    private func makeAssertion(keyID: String, payload: Data) async throws -> Data {
        let payloadHash = Self.sha256Data(payload)
        do {
            return try await service.generateAssertion(keyID, clientDataHash: payloadHash)
        } catch {
            if (error as? DCError)?.code == .invalidKey { invalidateKey(keyID) }
            if error is CancellationError { throw error }
            throw AppAttestClientError.assertionFailed
        }
    }

    private static func authenticationHeader(keyID: String, assertion: Data) throws -> String {
        let payload: [String: Any] = [
            "keyId": keyID,
            "assertion": assertion.base64EncodedString()
        ]
        let data = try canonicalJSONData(from: payload)
        return data.base64EncodedString()
    }

    private static func canonicalJSONData(from object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private static func sha256Data(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }
}
