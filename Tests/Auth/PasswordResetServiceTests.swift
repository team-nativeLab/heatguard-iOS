import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import heatguard_iOS

@MainActor
final class PasswordResetServiceTests: XCTestCase {
    override func tearDown() {
        PasswordResetURLProtocol.handler = nil
        super.tearDown()
    }

    func testResetFlowSendsThreeUnauthenticatedRequestsInOrder() async throws {
        var captured: [CapturedRequest] = []
        PasswordResetURLProtocol.handler = { request in
            let body = try JSONSerialization.jsonObject(with: Self.bodyData(of: request)) as? [String: String] ?? [:]
            captured.append(CapturedRequest(
                path: request.url?.path ?? "",
                method: request.httpMethod,
                body: body,
                authorization: request.value(forHTTPHeaderField: "Authorization")
            ))
            let path = request.url?.path
            let data: String
            switch path {
            case HGAPIPath.passwordResetEmailCodes:
                data = #"{"expiresAt":"2026-12-07T03:10:00Z"}"#
            case HGAPIPath.passwordResetEmailCodeVerify:
                data = #"{"resetToken":"reset-fixture-token","expiresAt":"2026-12-07T03:20:00Z"}"#
            default:
                data = #"{"passwordChanged":true,"changedAt":"2026-12-07T03:11:00Z"}"#
            }
            return try Self.response(
                for: request,
                status: path == HGAPIPath.passwordResetEmailCodes ? 202 : 200,
                body: #"{"success":true,"data":\#(data),"error":null}"#
            )
        }
        let service = HGPasswordResetService(client: makeClient())

        let expiresAt = try await service.requestCode(email: "worker@example.com")
        let token = try await service.verifyCode(email: "worker@example.com", verificationCode: "012345")
        try await service.resetPassword(
            email: "worker@example.com",
            resetToken: token,
            newPassword: "NewPassword123",
            confirmPassword: "NewPassword123"
        )

        XCTAssertEqual(expiresAt, "2026-12-07T03:10:00Z".hgISO8601Date)
        XCTAssertEqual(token, "reset-fixture-token")
        XCTAssertEqual(captured.map(\.path), [
            "/api/v1/auth/password-reset/email-codes",
            "/api/v1/auth/password-reset/email-codes/verify",
            "/api/v1/auth/password-reset"
        ])
        XCTAssertTrue(captured.allSatisfy { $0.method == "POST" && $0.authorization == nil })
        XCTAssertEqual(captured[0].body, ["email": "worker@example.com"])
        // 앞자리 0이 사라지지 않게 인증번호를 문자열로 보낸다.
        XCTAssertEqual(captured[1].body, ["email": "worker@example.com", "verificationCode": "012345"])
        XCTAssertEqual(captured[2].body, [
            "email": "worker@example.com",
            "resetToken": "reset-fixture-token",
            "newPassword": "NewPassword123",
            "confirmPassword": "NewPassword123"
        ])
    }

    func testServerErrorsMapToResetFailures() async throws {
        let cases = [
            FailureCase(status: 400, code: "INVALID_VERIFICATION_CODE", expected: .invalidCode),
            FailureCase(status: 400, code: "INVALID_RESET_TOKEN", expected: .invalidResetToken),
            FailureCase(status: 429, code: "RATE_LIMITED", expected: .rateLimited),
            FailureCase(status: 400, code: "VALIDATION_ERROR", expected: .other),
            FailureCase(status: 503, code: "SERVICE_DEGRADED", expected: .other)
        ]
        let service = HGPasswordResetService(client: makeClient())

        for testCase in cases {
            PasswordResetURLProtocol.handler = { request in
                try Self.response(
                    for: request,
                    status: testCase.status,
                    body: #"{"success":false,"data":null,"error":{"code":"\#(testCase.code)","message":"실패"}}"#
                )
            }
            do {
                _ = try await service.verifyCode(email: "worker@example.com", verificationCode: "123456")
                XCTFail("\(testCase.code) 응답은 실패해야 합니다.")
            } catch {
                XCTAssertEqual(HGPasswordResetFailure(error: error), testCase.expected, testCase.code)
            }
        }
        XCTAssertEqual(HGPasswordResetFailure(error: URLError(.notConnectedToInternet)), .other)
    }

    func testPasswordResetRules() {
        XCTAssertTrue(HGPasswordResetRules.isValidEmail(" worker@example.com "))
        XCTAssertFalse(HGPasswordResetRules.isValidEmail("worker@example"))
        XCTAssertFalse(HGPasswordResetRules.isValidEmail("worker.example.com"))

        XCTAssertTrue(HGPasswordResetRules.isValidPassword("abcd1234"))
        XCTAssertFalse(HGPasswordResetRules.isValidPassword("abc1234"))
        XCTAssertFalse(HGPasswordResetRules.isValidPassword("abcdefgh"))
        XCTAssertFalse(HGPasswordResetRules.isValidPassword("12345678"))

        let sentAt = Date(timeIntervalSinceReferenceDate: 1_000)
        XCTAssertEqual(HGPasswordResetRules.secondsUntilResend(sentAt: nil, now: sentAt), 0)
        XCTAssertEqual(HGPasswordResetRules.secondsUntilResend(sentAt: sentAt, now: sentAt), 60)
        XCTAssertEqual(HGPasswordResetRules.secondsUntilResend(sentAt: sentAt, now: sentAt.addingTimeInterval(59.5)), 1)
        XCTAssertEqual(HGPasswordResetRules.secondsUntilResend(sentAt: sentAt, now: sentAt.addingTimeInterval(61)), 0)
    }

    func testLoginAndResetScreensRender() {
        let screens = [
            AnyView(NavigationStack { LoginView() }),
            AnyView(NavigationStack { PasswordResetFlowView(initialEmail: "worker@example.com") })
        ]
        for screen in screens {
            let host = UIHostingController(rootView: screen)
            host.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
            host.view.layoutIfNeeded()
            XCTAssertGreaterThan(host.sizeThatFits(in: CGSize(width: 402, height: 874)).height, 0)
        }
    }

    // MARK: - 도우미

    private struct FailureCase {
        let status: Int
        let code: String
        let expected: HGPasswordResetFailure
    }

    private struct CapturedRequest {
        let path: String
        let method: String?
        let body: [String: String]
        let authorization: String?
    }

    private func makeClient() -> HGAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PasswordResetURLProtocol.self]
        let suite = "password-reset-fixture-\(UUID().uuidString)"
        return HGAPIClient(
            session: URLSession(configuration: configuration),
            tokenStore: HGAuthTokenStore(account: suite),
            sessionState: HGSessionStateStore(userDefaults: UserDefaults(suiteName: suite) ?? .standard),
            notificationCenter: NotificationCenter()
        )
    }

    nonisolated private static func response(
        for request: URLRequest,
        status: Int,
        body: String
    ) throws -> (HTTPURLResponse, Data) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (response, Data(body.utf8))
    }

    /// URLProtocol로 넘어온 요청은 본문이 스트림에 담겨 올 수 있다.
    nonisolated private static func bodyData(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private final class PasswordResetURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    // URLProtocol requires class overrides for these methods.
    // swiftlint:disable static_over_final_class
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    // swiftlint:enable static_over_final_class
    override func startLoading() {
        do {
            let (response, data) = try XCTUnwrap(Self.handler)(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}
