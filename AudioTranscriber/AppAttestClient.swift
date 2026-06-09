import CryptoKit
import DeviceCheck
import Foundation

enum AppAttestClientError: LocalizedError {
    case unsupported
    case invalidChallenge
    case invalidResponse
    case registrationFailed
    case assertionFailed

    var errorDescription: String? {
        switch self {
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

actor AppAttestClient {
    static let shared = AppAttestClient()

    private let baseURL = URL(string: "https://transcriber-gamma.vercel.app/api")!
    private let keyIDStorageKey = "appAttestKeyID"
    private let service = DCAppAttestService.shared
    private let session: URLSession
    private var registrationTask: Task<String, Error>?

    init(session: URLSession = .shared) {
        self.session = session
    }

    func authenticatedBody(for body: [String: Any]) async throws -> (data: Data, headers: [String: String]) {
        #if DEBUG
        let payload = try Self.canonicalJSONData(from: body)
        let debugAppSecret = "transcriber-app-2026"
        return (payload, ["Authorization": "Bearer \(debugAppSecret)"])
        #else
        let signedRequest = try await signedBody(for: body)
        return (signedRequest.data, ["X-App-Attest": signedRequest.authentication])
        #endif
    }

    func signedBody(for body: [String: Any]) async throws -> (data: Data, authentication: String) {
        guard service.isSupported else {
            throw AppAttestClientError.unsupported
        }

        var signedBody = body
        let challenge = try await requestChallenge()
        signedBody["challenge"] = challenge

        let keyID = try await registeredKeyID()
        let payload = try Self.canonicalJSONData(from: signedBody)
        let assertion = try await makeAssertion(keyID: keyID, payload: payload)
        let authentication = try Self.authenticationHeader(keyID: keyID, assertion: assertion)
        return (payload, authentication)
    }

    private func registeredKeyID() async throws -> String {
        if let existing = UserDefaults.standard.string(forKey: keyIDStorageKey), !existing.isEmpty {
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
            UserDefaults.standard.removeObject(forKey: keyIDStorageKey)
            throw AppAttestClientError.registrationFailed
        }

        UserDefaults.standard.set(keyID, forKey: keyIDStorageKey)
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
            UserDefaults.standard.removeObject(forKey: keyIDStorageKey)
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
