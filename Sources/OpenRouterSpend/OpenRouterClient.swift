import Foundation

struct APIKeyUsage {
    let usage: Double
    let usageDaily: Double
    let usageWeekly: Double
    let usageMonthly: Double
}

enum Scope {
    case allKeys
    case thisKeyOnly
}

struct Snapshot {
    var month: Double
    var today: Double
    var week: Double
    var allTime: Double
    var creditsRemaining: Double?
    var scope: Scope
}

enum ClientError: Error {
    case noKey
    case http(status: Int, message: String?)
    case network(String)
    case decoding(String)

    var isAuthError: Bool {
        if case .http(let status, _) = self { return status == 401 || status == 403 }
        return false
    }

    var isTransient: Bool {
        if case .http(let status, _) = self { return status == 429 || status >= 500 }
        if case .network = self { return true }
        return false
    }
}

struct OpenRouterClient {
    static let base = "https://openrouter.ai/api/v1"
    private static let maxPages = 200

    func fetchUsage(key: String) async throws -> Snapshot {
        do {
            return try await fetchManagement(key: key)
        } catch let error as ClientError {
            if case .http(let status, _) = error, status == 403 {
                return try await fetchSingleKey(key: key)
            }
            throw error
        }
    }

    // MARK: - Management-key path

    private func fetchManagement(key: String) async throws -> Snapshot {
        var keys: [APIKeyUsage] = []
        let workspaceIDs = (try? await getWorkspaceIDs(key: key)) ?? []
        if workspaceIDs.isEmpty {
            keys = try await listKeys(key: key, workspaceID: nil)
        } else {
            for id in workspaceIDs {
                keys += try await listKeys(key: key, workspaceID: id)
            }
        }
        let credits = try? await getCreditsRemaining(key: key)
        return Snapshot(
            month: keys.reduce(0) { $0 + $1.usageMonthly },
            today: keys.reduce(0) { $0 + $1.usageDaily },
            week: keys.reduce(0) { $0 + $1.usageWeekly },
            allTime: keys.reduce(0) { $0 + $1.usage },
            creditsRemaining: credits,
            scope: .allKeys
        )
    }

    private func getWorkspaceIDs(key: String) async throws -> [String] {
        var ids: [String] = []
        var offset = 0
        var page = 0
        while page < Self.maxPages {
            page += 1
            let url = URL(string: "\(OpenRouterClient.base)/workspaces?offset=\(offset)&limit=100")!
            let (data, _) = try await get(url, key: key)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = root["data"] as? [[String: Any]] else {
                throw ClientError.decoding("workspaces")
            }
            if rows.isEmpty { break }
            for row in rows {
                if let id = row["id"] as? String { ids.append(id) }
            }
            offset += rows.count
            if rows.count < 100 { break }
        }
        return ids
    }

    private func listKeys(key: String, workspaceID: String?) async throws -> [APIKeyUsage] {
        var items: [APIKeyUsage] = []
        var offset = 0
        var page = 0
        while page < Self.maxPages {
            page += 1
            var query = "include_disabled=true&include_expired=true&offset=\(offset)"
            if let workspaceID {
                query += "&workspace_id=\(workspaceID)"
            }
            let url = URL(string: "\(OpenRouterClient.base)/keys?\(query)")!
            let (data, _) = try await get(url, key: key)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = root["data"] as? [[String: Any]] else {
                throw ClientError.decoding("keys")
            }
            if rows.isEmpty { break }
            for row in rows {
                items.append(APIKeyUsage(
                    usage: row["usage"] as? Double ?? 0,
                    usageDaily: row["usage_daily"] as? Double ?? 0,
                    usageWeekly: row["usage_weekly"] as? Double ?? 0,
                    usageMonthly: row["usage_monthly"] as? Double ?? 0
                ))
            }
            offset += rows.count
        }
        return items
    }

    // MARK: - Normal API-key fallback

    private func fetchSingleKey(key: String) async throws -> Snapshot {
        let url = URL(string: "\(OpenRouterClient.base)/key")!
        let (data, _) = try await get(url, key: key)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = root["data"] as? [String: Any] else {
            throw ClientError.decoding("key")
        }
        let credits = try? await getCreditsRemaining(key: key)
        return Snapshot(
            month: d["usage_monthly"] as? Double ?? 0,
            today: d["usage_daily"] as? Double ?? 0,
            week: d["usage_weekly"] as? Double ?? 0,
            allTime: d["usage"] as? Double ?? 0,
            creditsRemaining: credits,
            scope: .thisKeyOnly
        )
    }

    // MARK: - Credits

    private func getCreditsRemaining(key: String) async throws -> Double? {
        let url = URL(string: "\(OpenRouterClient.base)/credits")!
        let (data, _) = try await get(url, key: key)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = root["data"] as? [String: Any] else {
            throw ClientError.decoding("credits")
        }
        guard let total = d["total_credits"] as? Double else { return nil }
        let used = d["total_usage"] as? Double ?? 0
        return total - used
    }

    // MARK: - HTTP

    private func get(_ url: URL, key: String) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw ClientError.network(String(describing: error))
        }
        guard let http = response as? HTTPURLResponse else {
            throw ClientError.network("no HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            var message: String?
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = root["error"] as? [String: Any] {
                message = err["message"] as? String
            }
            throw ClientError.http(status: http.statusCode, message: message)
        }
        return (data, http)
    }
}