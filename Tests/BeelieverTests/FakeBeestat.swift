import Foundation
@testable import Beeliever

/// An in-memory beestat. Like the real one, it rejects a whole batch if any
/// call names a thermostat or sensor the API key doesn't own.
actor FakeBeestat {
    private let accounts = ["keyA": [501, 502], "keyB": [601]]
    private(set) var calls: [String] = []
    private(set) var requestCount = 0
    private var held = false
    /// False just after midnight: yesterday is short and today has no row yet.
    private var yesterdaySettled = true

    func setYesterdaySettled(_ value: Bool) { yesterdaySettled = value }
    func clearCalls() { calls = [] }
    /// Holds responses until `release()`, to keep a refresh running.
    func hold() { held = true; requestCount = 0 }
    func release() { held = false }

    func waitForRequest() async throws {
        for _ in 0..<1000 where requestCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        if requestCount == 0 { throw URLError(.timedOut) }
    }

    nonisolated var transport: BeestatClient.Transport {
        { request in try await self.respond(to: request) }
    }

    private struct Rejected: Error { var message: String }

    private func respond(to request: URLRequest) async throws -> (Data, URLResponse) {
        requestCount += 1
        // Throws if the refresh is cancelled, as URLSession does.
        while held { try await Task.sleep(for: .milliseconds(5)) }

        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as! [String: Any]
        let key = body["api_key"] as! String
        var reply: [String: Any]
        do {
            if let batch = body["batch"] as? String {
                let items = try JSONSerialization.jsonObject(with: Data(batch.utf8)) as! [[String: Any]]
                var results: [String: Any] = [:]
                for item in items { results[item["alias"] as! String] = try answer(item, key: key) }
                reply = ["success": true, "data": results]
            } else {
                reply = ["success": true, "data": try answer(body, key: key)]
            }
        } catch let error as Rejected {
            reply = ["success": false, "data": ["error_code": 10203, "error_message": error.message]]
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (try JSONSerialization.data(withJSONObject: reply), response)
    }

    private func answer(_ call: [String: Any], key: String) throws -> Any {
        let resource = call["resource"] as! String, method = call["method"] as! String
        calls.append("\(key):\(resource).\(method)")
        guard let ids = accounts[key] else { throw Rejected(message: "Session is expired.") }
        if method == "sync" { return NSNull() }

        let arguments = try JSONSerialization.jsonObject(with: Data((call["arguments"] as! String).utf8)) as? [String: Any]
        let attributes = arguments?["attributes"] as? [String: Any] ?? [:]
        switch resource {
        case "thermostat":
            return ids.map { ["thermostat_id": $0, "name": "T\($0)", "time_zone": "America/Chicago"] as [String: Any] }
        case "sensor":
            return ids.map { ["sensor_id": $0 * 10, "thermostat_id": $0, "name": "S\($0)", "in_use": 1] as [String: Any] }
        case "runtime_sensor":
            guard ids.contains((attributes["sensor_id"] as! Int) / 10) else { throw Rejected(message: "Invalid sensor_id.") }
            return [Any]()
        default:
            guard ids.contains(attributes["thermostat_id"] as! Int) else { throw Rejected(message: "Invalid thermostat_id.") }
            return resource == "runtime_thermostat_summary" ? summaries() : [Any]()
        }
    }

    private func summaries() -> [[String: Any]] {
        let calendar = Fmt.calendar(in: TimeZone(identifier: "America/Chicago")!)
        func day(_ offset: Int, cool: Int) -> [String: Any] {
            let date = calendar.date(byAdding: .day, value: offset, to: Date())!
            return ["date": Fmt.ymdString(from: date, calendar: calendar), "sum_compressor_cool_1": cool]
        }
        return yesterdaySettled ? [day(-1, cool: 7200), day(0, cool: 0)] : [day(-1, cool: 3600)]
    }
}
