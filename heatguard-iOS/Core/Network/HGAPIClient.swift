import Foundation
import Security

enum HGAPIConfiguration {
    static let baseURLKey = "HeatGuardAPIBaseURL"

    static func baseURL() throws -> URL {
        guard
            let rawValue = Bundle.main.object(forInfoDictionaryKey: baseURLKey) as? String,
            let url = URL(string: rawValue),
            url.scheme != nil,
            url.host != nil
        else {
            throw HGAPIError.configuration("서버 주소가 설정되지 않았습니다.")
        }

        return url
    }
}

struct HGAPIClient {
    private let session: URLSession
    private let tokenStore: HGAuthTokenStore
    private let notificationCenter: NotificationCenter

    init(
        session: URLSession = .shared,
        tokenStore: HGAuthTokenStore = .shared,
        notificationCenter: NotificationCenter = .default
    ) {
        self.session = session
        self.tokenStore = tokenStore
        self.notificationCenter = notificationCenter
    }

    func send<Request: Encodable, Response: Decodable>(
        _ requestBody: Request,
        method: String,
        path: String,
        requiresAuthentication: Bool = false,
        headers: [String: String] = [:]
    ) async throws -> Response {
        let body = try JSONEncoder().encode(requestBody)
        return try await request(
            method: method,
            path: path,
            body: body,
            requiresAuthentication: requiresAuthentication,
            headers: headers
        )
    }

    func get<Response: Decodable>(
        path: String,
        requiresAuthentication: Bool = false,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = []
    ) async throws -> Response {
        try await request(
            method: "GET",
            path: path,
            requiresAuthentication: requiresAuthentication,
            headers: headers,
            queryItems: queryItems
        )
    }

    func sendVoid(method: String, path: String, requiresAuthentication: Bool = false) async throws {
        try await sendVoid(method: method, path: path, body: nil, requiresAuthentication: requiresAuthentication)
    }

    func sendVoid<Request: Encodable>(
        _ requestBody: Request,
        method: String,
        path: String,
        requiresAuthentication: Bool = false
    ) async throws {
        let body = try JSONEncoder().encode(requestBody)
        try await sendVoid(
            method: method,
            path: path,
            body: body,
            requiresAuthentication: requiresAuthentication
        )
    }

    private func sendVoid(method: String, path: String, body: Data?, requiresAuthentication: Bool) async throws {
        let baseURL = try HGAPIConfiguration.baseURL()
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if requiresAuthentication {
            guard let token = try tokenStore.load() else { throw HGAPIError.authenticationRequired }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, httpResponse) = try await authenticatedData(for: request, requiresAuthentication: requiresAuthentication)
        guard (200 ... 299).contains(httpResponse.statusCode) else {
            throw await failureError(
                from: data,
                statusCode: httpResponse.statusCode,
                path: path,
                requiresAuthentication: requiresAuthentication
            )
        }
    }

    private func request<Response: Decodable>(
        method: String,
        path: String,
        body: Data? = nil,
        requiresAuthentication: Bool,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = []
    ) async throws -> Response {
        let baseURL = try HGAPIConfiguration.baseURL()
        guard var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false) else {
            throw HGAPIError.configuration("서버 주소를 처리하지 못했습니다.")
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else {
            throw HGAPIError.configuration("서버 요청 주소를 만들지 못했습니다.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }

        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        if requiresAuthentication {
            guard let token = try tokenStore.load() else {
                throw HGAPIError.authenticationRequired
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, httpResponse) = try await authenticatedData(for: request, requiresAuthentication: requiresAuthentication)

        guard (200 ... 299).contains(httpResponse.statusCode) else {
            throw await failureError(
                from: data,
                statusCode: httpResponse.statusCode,
                path: path,
                requiresAuthentication: requiresAuthentication
            )
        }

        do {
            let envelope = try JSONDecoder().decode(HGAPIEnvelope<Response>.self, from: data)
            guard envelope.success, let payload = envelope.data else {
                throw HGAPIError.server(
                    message: envelope.error?.message ?? "요청을 처리하지 못했습니다.",
                    statusCode: httpResponse.statusCode,
                    serverCode: envelope.error?.code
                )
            }

            return payload
        } catch let error as HGAPIError {
            throw error
        } catch {
            throw HGAPIError.responseDecoding
        }
    }

    /// 현장(팀) 범위 API의 403은 서버 에러 코드만으로 원인을 알 수 없어서,
    /// 선택된 현장이 있는지 한 번 더 확인해 "현장 미선택"을 일반 권한 오류와 구분한다.
    private func failureError(
        from data: Data,
        statusCode: Int,
        path: String,
        requiresAuthentication: Bool
    ) async -> HGAPIError {
        let error = responseError(from: data, statusCode: statusCode)
        guard requiresAuthentication, statusCode == 403,
              case let .server(_, _, serverCode) = error, serverCode != "ACCOUNT_DISABLED",
              HGAPIPath.requiresSelectedSite(path),
              await isSiteSelectionMissing()
        else { return error }
        return .siteSelectionRequired
    }

    private func isSiteSelectionMissing() async -> Bool {
        guard let memberships: HGTeamMemberships = try? await get(
            path: HGAPIPath.teamMemberships,
            requiresAuthentication: true
        ) else { return false }
        guard let selectedTeamID = memberships.selectedTeamID else { return true }
        return !memberships.items.contains { $0.teamID == selectedTeamID }
    }

    private func responseError(from data: Data, statusCode: Int) -> HGAPIError {
        let errorEnvelope = try? JSONDecoder().decode(HGAPIEnvelope<HGEmptyPayload>.self, from: data)
        let fallbackMessage = HTTPURLResponse.localizedString(forStatusCode: statusCode)

        return HGAPIError.server(
            message: errorEnvelope?.error?.message ?? fallbackMessage,
            statusCode: statusCode,
            serverCode: errorEnvelope?.error?.code
        )
    }

    private func authenticatedData(
        for request: URLRequest,
        requiresAuthentication: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HGAPIError.invalidResponse
        }
        let error = try? JSONDecoder().decode(HGAPIEnvelope<HGEmptyPayload>.self, from: data).error
        let sessionExpired = (httpResponse.statusCode == 401 && error?.code != "INVALID_CREDENTIALS")
            || (httpResponse.statusCode == 403 && error?.code == "ACCOUNT_DISABLED")
        if requiresAuthentication, sessionExpired,
           let authorization = request.value(forHTTPHeaderField: "Authorization"),
           let currentToken = try tokenStore.load(), authorization == "Bearer \(currentToken)" {
            await MainActor.run {
                notificationCenter.post(name: .hgSessionExpired, object: currentToken)
            }
        }
        return (data, httpResponse)
    }
}

extension Notification.Name {
    static let hgSessionExpired = Notification.Name("HeatGuardSessionExpired")
}

struct HGAPIEnvelope<Payload: Decodable>: Decodable {
    let success: Bool
    let data: Payload?
    let error: HGAPIErrorDetail?
}

struct HGAPIErrorDetail: Decodable {
    let code: String?
    let message: String?
}

private struct HGEmptyPayload: Decodable {}

enum HGAPIError: LocalizedError {
    case configuration(String)
    case keychain(message: String, status: OSStatus)
    case authenticationRequired
    case invalidResponse
    case responseDecoding
    case siteSelectionRequired
    case server(message: String, statusCode: Int, serverCode: String?)

    var errorDescription: String? {
        switch self {
        case let .configuration(message), let .keychain(message, _), let .server(message, _, _):
            return message
        case .authenticationRequired:
            return "로그인이 필요합니다."
        case .invalidResponse:
            return "서버 응답을 처리하지 못했습니다."
        case .responseDecoding:
            return "서버 응답 형식을 처리하지 못했습니다."
        case .siteSelectionRequired:
            return "선택된 현장이 없습니다. 현장을 선택한 뒤 다시 시도해주세요."
        }
    }

    var failureTitle: String {
        switch self {
        case .authenticationRequired:
            return "로그인이 필요합니다"
        case .siteSelectionRequired:
            return "현장을 선택해주세요"
        case .server(_, _, "INVALID_CREDENTIALS"):
            return "로그인 정보를 확인해주세요"
        case .server(_, _, "ACCOUNT_DISABLED"):
            return "비활성화된 계정입니다"
        case let .server(_, statusCode, _) where statusCode == 401:
            return "인증이 만료됐습니다"
        case let .server(_, statusCode, _) where statusCode == 403:
            return "접근 권한이 없습니다"
        case .configuration:
            return "서버 설정 오류"
        case .keychain:
            return "인증 정보 오류"
        case .invalidResponse, .responseDecoding:
            return "서버 응답 오류"
        case .server:
            return "서버 요청 오류"
        }
    }

    var diagnosticCode: String {
        switch self {
        case .configuration:
            return "CONFIGURATION"
        case let .keychain(_, status):
            return "KEYCHAIN_\(status)"
        case .authenticationRequired:
            return "AUTH_REQUIRED"
        case .invalidResponse:
            return "INVALID_RESPONSE"
        case .responseDecoding:
            return "RESPONSE_DECODING"
        case .siteSelectionRequired:
            return "SITE_SELECTION_REQUIRED"
        case let .server(_, statusCode, serverCode):
            guard let serverCode, !serverCode.isEmpty else {
                return "HTTP \(statusCode)"
            }
            return "HTTP \(statusCode) · \(serverCode)"
        }
    }
}
