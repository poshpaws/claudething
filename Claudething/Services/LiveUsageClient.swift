import Foundation

enum UsageClientError: Error, Equatable {
    case unauthorised
    case serverError(status: Int)
}

/// Poll backoff: doubles from 60 s per consecutive failure, capped at 900 s.
enum PollInterval {
    static let baseSeconds = 60.0
    static let capSeconds = 900.0

    static func seconds(afterFailures failures: Int) -> Double {
        min(baseSeconds * pow(2, Double(failures)), capSeconds)
    }
}

/// Tolerant decoder for the usage endpoint response: decodes only the fields we
/// use, treats everything as optional, skips incomplete limits, and ignores the
/// endpoint's churning experimental fields.
enum UsageSnapshotDecoder {
    private struct ResponseDTO: Decodable {
        struct LimitDTO: Decodable {
            let kind: String?
            let percent: Int?
            let severity: String?
            let resetsAt: String?
            let isActive: Bool?
        }

        struct SpendDTO: Decodable {
            struct UsedDTO: Decodable {
                let amountMinor: Int?
                let currency: String?
                let exponent: Int?
            }

            let used: UsedDTO?
        }

        let limits: [LimitDTO]?
        let spend: SpendDTO?
    }

    static func decode(_ data: Data, fetchedAt: Date) throws -> UsageSnapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let dto = try decoder.decode(ResponseDTO.self, from: data)
        return UsageSnapshot(
            limits: (dto.limits ?? []).compactMap(gauge),
            creditSpend: money(from: dto.spend?.used),
            fetchedAt: fetchedAt,
            tokenActivity: nil,
            creditUsage: nil
        )
    }

    private static func gauge(from dto: ResponseDTO.LimitDTO) -> LimitGauge? {
        guard let kind = dto.kind, let percent = dto.percent,
              let raw = dto.resetsAt, let resetsAt = parseDate(raw)
        else { return nil }
        return LimitGauge(
            id: kind,
            kind: LimitGauge.Kind(raw: kind),
            percent: percent,
            severity: dto.severity.flatMap(Severity.init(rawValue:)) ?? .normal,
            resetsAt: resetsAt,
            isActive: dto.isActive ?? false,
            title: nil
        )
    }

    private static func money(from dto: ResponseDTO.SpendDTO.UsedDTO?) -> Money? {
        guard let dto, let amount = dto.amountMinor, let currency = dto.currency else {
            return nil
        }
        return Money(amountMinor: amount, exponent: dto.exponent ?? 2, currencyCode: currency)
    }

    private static func parseDate(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        return ISO8601DateFormatter().date(from: raw)
    }
}

/// Live client for `GET /api/oauth/usage`.
struct LiveUsageClient: UsageClient {
    private static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    private static let betaHeader = "oauth-2025-04-20"

    func fetchUsage(token: String) async throws -> UsageSnapshot {
        var request = URLRequest(url: Self.endpoint)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(Self.betaHeader, forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 401 else { throw UsageClientError.unauthorised }
        guard (200..<300).contains(status) else {
            throw UsageClientError.serverError(status: status)
        }
        return try UsageSnapshotDecoder.decode(data, fetchedAt: Date())
    }
}
