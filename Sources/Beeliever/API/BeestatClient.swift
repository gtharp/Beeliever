import Foundation

struct APICall: Sendable {
    let resource: String
    let method: String
    var arguments: [String: JSON] = [:]
    let alias: String
}

enum BeestatError: LocalizedError {
    case missingKey
    case emptyResponse
    case api(code: Int?, message: String)
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .missingKey: return "Add your beestat API key in Settings."
        case .emptyResponse: return "beestat returned nothing. Usually this means the API key is wrong."
        case .api(let code, let message):
            return code.map { "\(message) (\($0))" } ?? message
        case .http(let status): return "beestat returned HTTP \(status)."
        }
    }
}

/// Talks to the beestat API (hosted at app.beestat.io/api/ or a self-hosted
/// copy). Every request is a POST of JSON:
/// `{ api_key, resource, method, arguments: "<json>" }` or
/// `{ api_key, batch: "[{resource, method, arguments, alias}, ...]" }`.
struct BeestatClient: Sendable {
    var baseURL: URL
    var apiKey: String
    var transport: Transport = { try await BeestatClient.session.data(for: $0) }

    /// Sends one request. Tests swap this for a fake server.
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// The backend caps batch size; stay well under it.
    static let maxBatch = 8

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.httpMaximumConnectionsPerHost = 6
        config.urlCache = nil
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        config.httpAdditionalHeaders = ["User-Agent": "Beeliever-macOS/\(version)"]
        return URLSession(configuration: config)
    }()

    func call(_ call: APICall) async throws -> JSON {
        let body: [String: Any] = [
            "api_key": apiKey,
            "resource": call.resource,
            "method": call.method,
            "arguments": try Self.jsonString(JSON.object(call.arguments).foundationObject)
        ]
        return try await send(body)
    }

    /// Runs calls in chunks concurrently and returns results keyed by alias.
    func batch(_ calls: [APICall]) async throws -> [String: JSON] {
        guard !calls.isEmpty else { return [:] }
        if calls.count <= Self.maxBatch {
            return try await sendChunk(calls)
        }
        var chunks: [[APICall]] = []
        var index = 0
        while index < calls.count {
            chunks.append(Array(calls[index..<min(index + Self.maxBatch, calls.count)]))
            index += Self.maxBatch
        }
        return try await withThrowingTaskGroup(of: [String: JSON].self) { group in
            for chunk in chunks {
                group.addTask { try await self.sendChunk(chunk) }
            }
            var results: [String: JSON] = Dictionary(minimumCapacity: calls.count)
            for try await part in group {
                for (k, v) in part { results[k] = v }
            }
            return results
        }
    }

    private func sendChunk(_ chunk: [APICall]) async throws -> [String: JSON] {
        if chunk.count == 1 {
            return [chunk[0].alias: try await call(chunk[0])]
        }
        let items: [[String: Any]] = try chunk.map {
            [
                "resource": $0.resource,
                "method": $0.method,
                "arguments": try Self.jsonString(JSON.object($0.arguments).foundationObject),
                "alias": $0.alias
            ]
        }
        let data = try await send(["api_key": apiKey, "batch": try Self.jsonString(items)])
        return data.object
    }

    private func send(_ body: [String: Any]) async throws -> JSON {
        guard !apiKey.trimmingCharacters(in: .whitespaces).isEmpty else { throw BeestatError.missingKey }
        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await transport(request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw BeestatError.http(http.statusCode)
        }
        guard !data.isEmpty else { throw BeestatError.emptyResponse }
        let json = try JSON.parse(data: data)
        if json["success"].bool == true {
            return json["data"]
        }
        throw BeestatError.api(
            code: json["data"]["error_code"].int,
            message: json["data"]["error_message"].string ?? "Unknown beestat error"
        )
    }

    private static func jsonString(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value)
        return String(decoding: data, as: UTF8.self)
    }
}
