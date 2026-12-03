import Foundation
import XCTest
@testable import heatguard_iOS

@MainActor
final class SiteSelectionErrorTests: XCTestCase {
    func testSiteScopedPathsRequireSelectedSite() {
        XCTAssertTrue(HGAPIPath.requiresSelectedSite(HGAPIPath.teamHome))
        XCTAssertTrue(HGAPIPath.requiresSelectedSite(HGAPIPath.teamRecords))
        XCTAssertTrue(HGAPIPath.requiresSelectedSite(HGAPIPath.teamUploads))
        XCTAssertTrue(HGAPIPath.requiresSelectedSite(HGAPIPath.teamChecklistItem(id: "item")))
        XCTAssertTrue(HGAPIPath.requiresSelectedSite(HGAPIPath.teamCurrentEmergencyCall))

        XCTAssertFalse(HGAPIPath.requiresSelectedSite(HGAPIPath.teamMe))
        XCTAssertFalse(HGAPIPath.requiresSelectedSite(HGAPIPath.teamMemberships))
        XCTAssertFalse(HGAPIPath.requiresSelectedSite(HGAPIPath.teamMembershipSelect(id: "team")))
        XCTAssertFalse(HGAPIPath.requiresSelectedSite(HGAPIPath.teamInvitationAccept))
        XCTAssertFalse(HGAPIPath.requiresSelectedSite(HGAPIPath.teamWeather))
    }

    func testForbiddenWithoutSelectedSiteBecomesSiteSelectionError() async throws {
        let error = try await forbiddenError(memberships: #"{"items":[{"teamId":"a","teamName":"A"}],"selectedTeamId":null}"#)
        XCTAssertEqual(error.diagnosticCode, "SITE_SELECTION_REQUIRED")
        let presentation = HGErrorPresentation(error: error)
        XCTAssertTrue(presentation.isSiteSelectionRequired)
        XCTAssertFalse(presentation.isNetworkFailure)
        XCTAssertEqual(presentation.title, "현장을 선택해주세요")
    }

    func testForbiddenWithStaleSelectedSiteBecomesSiteSelectionError() async throws {
        let error = try await forbiddenError(memberships: #"{"items":[{"teamId":"a","teamName":"A"}],"selectedTeamId":"gone"}"#)
        XCTAssertEqual(error.diagnosticCode, "SITE_SELECTION_REQUIRED")
    }

    func testForbiddenWithSelectedSiteStaysPermissionError() async throws {
        let error = try await forbiddenError(memberships: #"{"items":[{"teamId":"a","teamName":"A"}],"selectedTeamId":"a"}"#)
        XCTAssertEqual(error.diagnosticCode, "HTTP 403 · FORBIDDEN")
        XCTAssertFalse(HGErrorPresentation(error: error).isSiteSelectionRequired)
    }

    func testMembershipLookupFailureKeepsOriginalError() async throws {
        let error = try await forbiddenError(memberships: nil)
        XCTAssertEqual(error.diagnosticCode, "HTTP 403 · FORBIDDEN")
    }

    func testNetworkFailureIsOnlyReportedForURLErrors() {
        XCTAssertTrue(HGErrorPresentation(error: URLError(.notConnectedToInternet)).isNetworkFailure)
        XCTAssertFalse(
            HGErrorPresentation(error: HGAPIError.server(message: "x", statusCode: 403, serverCode: "FORBIDDEN"))
                .isNetworkFailure
        )
    }

    private func forbiddenError(memberships: String?) async throws -> HGAPIError {
        let tokenStore = HGAuthTokenStore(account: "site-fixture-\(UUID().uuidString)")
        try tokenStore.save("fixture-token")
        defer { try? tokenStore.clear() }
        SiteSelectionURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let isMembershipLookup = url.path.hasSuffix(HGAPIPath.teamMemberships)
            let status = isMembershipLookup && memberships != nil ? 200 : 403
            let body = isMembershipLookup && memberships != nil
                ? #"{"success":true,"data":\#(memberships ?? "null")}"#
                : #"{"success":false,"error":{"code":"FORBIDDEN","message":"fixture"}}"#
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (response, Data(body.utf8))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SiteSelectionURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer {
            session.invalidateAndCancel()
            SiteSelectionURLProtocol.handler = nil
        }
        let client = HGAPIClient(session: session, tokenStore: tokenStore, notificationCenter: NotificationCenter())
        do {
            try await client.sendVoid(method: "POST", path: HGAPIPath.teamRecords, requiresAuthentication: true)
            XCTFail("fixture should reject the request")
            throw HGAPIError.invalidResponse
        } catch let error as HGAPIError {
            return error
        }
    }
}

private final class SiteSelectionURLProtocol: URLProtocol {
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
