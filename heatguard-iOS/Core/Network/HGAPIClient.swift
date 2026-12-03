import Foundation
import OSLog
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
    private static let homeRequestLogger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "HeatGuard",
        category: "HomeRequest"
    )

    private let session: URLSession
    private let tokenStore: HGAuthTokenStore
    private let sessionState: HGSessionStateStore
    private let notificationCenter: NotificationCenter

    init(
        session: URLSession = .shared,
        tokenStore: HGAuthTokenStore = .shared,
        sessionState: HGSessionStateStore = .shared,
        notificationCenter: NotificationCenter = .default
    ) {
        self.session = session
        self.tokenStore = tokenStore
        self.sessionState = sessionState
        self.notificationCenter = notificationCenter
    }

    func send<Request: Encodable, Response: Decodable>(
        _ requestBody: Request,
        method: String,
        path: String,
        requiresAuthentication: Bool = false,
        headers: [String: String] = [:],
        pathIsPercentEncoded: Bool = false,
        timeoutInterval: TimeInterval? = nil
    ) async throws -> Response {
        let body = try JSONEncoder().encode(requestBody)
        return try await request(
            method: method,
            path: path,
            body: body,
            requiresAuthentication: requiresAuthentication,
            headers: headers,
            pathIsPercentEncoded: pathIsPercentEncoded,
            timeoutInterval: timeoutInterval
        )
    }

    func get<Response: Decodable>(
        path: String,
        requiresAuthentication: Bool = false,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = [],
        pathIsPercentEncoded: Bool = false,
        timeoutInterval: TimeInterval? = nil
    ) async throws -> Response {
        try await request(
            method: "GET",
            path: path,
            requiresAuthentication: requiresAuthentication,
            headers: headers,
            queryItems: queryItems,
            pathIsPercentEncoded: pathIsPercentEncoded,
            timeoutInterval: timeoutInterval
        )
    }

    func sendVoid(
        method: String,
        path: String,
        requiresAuthentication: Bool = false,
        headers: [String: String] = [:]
    ) async throws {
        try await sendVoid(
            method: method,
            path: path,
            body: nil,
            requiresAuthentication: requiresAuthentication,
            headers: headers
        )
    }

    func sendVoid<Request: Encodable>(
        _ requestBody: Request,
        method: String,
        path: String,
        requiresAuthentication: Bool = false,
        headers: [String: String] = [:]
    ) async throws {
        let body = try JSONEncoder().encode(requestBody)
        try await sendVoid(
            method: method,
            path: path,
            body: body,
            requiresAuthentication: requiresAuthentication,
            headers: headers
        )
    }

    private func sendVoid(
        method: String,
        path: String,
        body: Data?,
        requiresAuthentication: Bool,
        headers: [String: String] = [:]
    ) async throws {
        let baseURL = try HGAPIConfiguration.baseURL()
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        request.httpBody = body
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if requiresAuthentication {
            guard let token = try tokenStore.load() else { throw HGAPIError.authenticationRequired }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        applySelectedTeamHeader(to: &request, path: path, requiresAuthentication: requiresAuthentication)
        let (data, httpResponse) = try await authenticatedData(for: request, requiresAuthentication: requiresAuthentication)
        guard (200 ... 299).contains(httpResponse.statusCode) else {
            throw await failureError(
                from: data,
                statusCode: httpResponse.statusCode,
                path: path,
                requiresAuthentication: requiresAuthentication
            )
        }

        // Void endpoints may return either an empty success (for example 204)
        // or the standard API envelope. Do not treat a 2xx `success: false`
        // envelope as a successful operation.
        if !data.isEmpty,
           let envelope = try? JSONDecoder().decode(HGAPIEnvelope<HGEmptyPayload>.self, from: data),
           !envelope.success {
            throw HGAPIError.server(
                message: envelope.error?.message ?? "요청을 처리하지 못했습니다.",
                statusCode: httpResponse.statusCode,
                serverCode: envelope.error?.code
            )
        }
    }

    private func request<Response: Decodable>(
        method: String,
        path: String,
        body: Data? = nil,
        requiresAuthentication: Bool,
        headers: [String: String] = [:],
        queryItems: [URLQueryItem] = [],
        pathIsPercentEncoded: Bool = false,
        timeoutInterval: TimeInterval? = nil
    ) async throws -> Response {
        let baseURL = try HGAPIConfiguration.baseURL()
        let requestBaseURL: URL
        if pathIsPercentEncoded {
            guard var baseComponents = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
                throw HGAPIError.configuration("서버 주소를 처리하지 못했습니다.")
            }
            baseComponents.percentEncodedPath = path
            guard let encodedURL = baseComponents.url else {
                throw HGAPIError.configuration("서버 요청 주소를 만들지 못했습니다.")
            }
            requestBaseURL = encodedURL
        } else {
            requestBaseURL = baseURL.appending(path: path)
        }
        guard var components = URLComponents(url: requestBaseURL, resolvingAgainstBaseURL: false) else {
            throw HGAPIError.configuration("서버 주소를 처리하지 못했습니다.")
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else {
            throw HGAPIError.configuration("서버 요청 주소를 만들지 못했습니다.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let timeoutInterval {
            request.timeoutInterval = timeoutInterval
        }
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
        applySelectedTeamHeader(to: &request, path: path, requiresAuthentication: requiresAuthentication)

        let isHomeRequest = path == HGAPIPath.teamHome || path == HGAPIPath.teamWeather
        let requestStartedAt = ProcessInfo.processInfo.systemUptime
        let data: Data
        let httpResponse: HTTPURLResponse
        do {
            (data, httpResponse) = try await authenticatedData(for: request, requiresAuthentication: requiresAuthentication)
        } catch {
            if isHomeRequest {
                let elapsedMilliseconds = Int((ProcessInfo.processInfo.systemUptime - requestStartedAt) * 1_000)
                let diagnostic = (error as? URLError).map { "URL_ERROR_\($0.code.rawValue)" }
                    ?? String(describing: type(of: error))
                Self.homeRequestLogger.error(
                    "Home request failed method=\(method, privacy: .public) path=\(path, privacy: .public)"
                )
                Self.homeRequestLogger.error(
                    "diagnostic=\(diagnostic, privacy: .public) elapsedMs=\(elapsedMilliseconds)"
                )
            }
            throw error
        }

        if isHomeRequest {
            let requestID = Self.requestID(from: data) ?? httpResponse.value(forHTTPHeaderField: "X-Request-Id") ?? "unavailable"
            let elapsedMilliseconds = Int((ProcessInfo.processInfo.systemUptime - requestStartedAt) * 1_000)
            let serverCode = Self.serverErrorCode(from: data) ?? "none"
            Self.homeRequestLogger.info(
                "Home response method=\(method, privacy: .public) path=\(path, privacy: .public)"
            )
            Self.homeRequestLogger.info(
                "status=\(httpResponse.statusCode) serverCode=\(serverCode, privacy: .public)"
            )
            Self.homeRequestLogger.info(
                "requestId=\(requestID, privacy: .public) elapsedMs=\(elapsedMilliseconds)"
            )
        }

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
            if isHomeRequest {
                Self.homeRequestLogger.error(
                    "Home response decode failed path=\(path, privacy: .public) status=\(httpResponse.statusCode)"
                )
                Self.homeRequestLogger.error(
                    "requestId=\(Self.requestID(from: data) ?? "unavailable", privacy: .public)"
                )
            }
            throw HGAPIError.responseDecoding
        }
    }

    /// 현장(팀) 범위 API의 403 중 "현장 미선택"을 일반 권한 오류와 구분한다.
    /// `TEAM_MEMBERSHIP_REQUIRED`가 아닌 403이면 선택 현장을 한 번 더 확인한다.
    private func failureError(
        from data: Data,
        statusCode: Int,
        path: String,
        requiresAuthentication: Bool
    ) async -> HGAPIError {
        let error = responseError(from: data, statusCode: statusCode)
        guard requiresAuthentication, statusCode == 403,
              case let .server(_, _, serverCode) = error, serverCode != "ACCOUNT_DISABLED",
              HGAPIPath.requiresSelectedSite(path)
        else { return error }
        // 이미 현장 선택 필요로 식별되는 코드는 화면별 안내(체크리스트 등)를 그대로 쓰도록 유지한다.
        guard serverCode != HGAPIError.teamMembershipRequiredCode else { return error }
        return await isSiteSelectionMissing() ? .siteSelectionRequired : error
    }

    /// 서버 기준 선택 현장을 확인하고, `X-Team-Id`에 쓰는 로컬 선택 현장도 함께 맞춘다.
    private func isSiteSelectionMissing() async -> Bool {
        guard let memberships: HGTeamMemberships = try? await get(
            path: HGAPIPath.teamMemberships,
            requiresAuthentication: true
        ) else { return false }
        guard let selectedTeamID = memberships.selectedTeamID,
              memberships.items.contains(where: { $0.teamID == selectedTeamID }) else {
            sessionState.clearSelectedTeamID()
            return true
        }
        sessionState.setSelectedTeamID(selectedTeamID)
        return false
    }

    private func applySelectedTeamHeader(
        to request: inout URLRequest,
        path: String,
        requiresAuthentication: Bool
    ) {
        guard requiresAuthentication,
              HGAPIPath.requiresSelectedSite(path),
              request.value(forHTTPHeaderField: "X-Team-Id") == nil,
              let teamID = sessionState.selectedTeamID else { return }
        request.setValue(teamID, forHTTPHeaderField: "X-Team-Id")
    }

    private static func requestID(from data: Data) -> String? {
        (try? JSONDecoder().decode(HGAPIEnvelope<HGEmptyPayload>.self, from: data).meta?.requestID)
    }

    private static func serverErrorCode(from data: Data) -> String? {
        (try? JSONDecoder().decode(HGAPIEnvelope<HGEmptyPayload>.self, from: data).error?.code)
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
    let meta: HGAPIResponseMeta?
}

struct HGAPIResponseMeta: Decodable {
    let requestID: String?

    enum CodingKeys: String, CodingKey {
        case requestID = "requestId"
    }
}

struct HGAPIErrorDetail: Decodable {
    let code: String?
    let message: String?
}

private struct HGEmptyPayload: Decodable {}

enum HGAPIError: LocalizedError {
    static let teamMembershipRequiredCode = "TEAM_MEMBERSHIP_REQUIRED"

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
