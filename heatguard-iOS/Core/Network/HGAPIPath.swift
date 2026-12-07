import Foundation

enum HGAPIPath {
    static let teamEmailCodes = "/api/v1/auth/team/email-codes"
    static let teamRegister = "/api/v1/auth/team/register"
    static let teamLogin = "/api/v1/auth/team/login"
    static let teamMe = "/api/v1/auth/team/me"
    static let teamEmailCodeVerify = "/api/v1/auth/team/email-codes/verify"
    static let teamProfilePhoto = "/api/v1/auth/team/profile-photo"
    static let teamProfilePhotoUploads = "/api/v1/auth/team/profile-photo/uploads"
    static let teamLogout = "/api/v1/auth/team/logout"
    static let teamPassword = "/api/v1/auth/team/password"
    static let passwordReset = "/api/v1/auth/password-reset"
    static let passwordResetEmailCodes = "\(passwordReset)/email-codes"
    static let passwordResetEmailCodeVerify = "\(passwordResetEmailCodes)/verify"
    static let teamMemberships = "/api/v1/team/memberships"
    static let teamInvitationAccept = "/api/v1/team/invitations/accept"
    static let teamProfile = "/api/v1/team/profile"
    static let teamHome = "/api/v1/team"
    static let teamWeather = "/api/v1/team/weather"
    static let teamChecklist = "/api/v1/team/checklist"
    static let teamChecklistRounds = "\(teamChecklist)/rounds"
    static let teamUploads = "/api/v1/team/uploads"
    static let teamRecords = "/api/v1/team/records"
    static let teamEmergencyCalls = "/api/v1/team/emergency-calls"
    static let teamCurrentEmergencyCall = "\(teamEmergencyCalls)/current"
    static let teamInquiries = "/api/v1/team/inquiries"
    static let teamNotifications = "/api/v1/team/notifications"

    /// 선택된 현장(팀)이 있어야 하는 API인지. `X-Team-Id` 헤더 부착과 현장 미선택 403 판별에 함께 쓴다.
    /// 인증·현장 목록·초대 수락·날씨는 현장 선택 전에도 호출된다.
    static func requiresSelectedSite(_ path: String) -> Bool {
        guard path == teamHome || path.hasPrefix("\(teamHome)/") else { return false }
        if path == teamWeather { return false }
        return ![teamMemberships, "/api/v1/team/invitations"].contains {
            path == $0 || path.hasPrefix("\($0)/")
        }
    }

    static func teamChecklistItem(id: String) -> String { "\(teamChecklist)/items/\(id)" }
    static func teamChecklistRound(id: String) -> String { "\(teamChecklistRounds)/\(encodedPathSegment(id))" }
    static func teamChecklistRoundItem(roundID: String, itemID: String) -> String {
        "\(teamChecklistRound(id: roundID))/items/\(encodedPathSegment(itemID))"
    }
    static func teamRecord(id: String) -> String { "\(teamRecords)/\(id)" }
    static func teamEmergencyCall(id: String) -> String { "\(teamEmergencyCalls)/\(id)" }
    static func teamInquiry(id: String) -> String { "\(teamInquiries)/\(id)" }
    static func teamNotificationRead(id: String) -> String { "\(teamNotifications)/\(id)/read" }
    static func teamMembershipSelect(id: String) -> String { "\(teamMemberships)/\(id)/select" }
    static func teamMembershipLeave(id: String) -> String { "\(teamMemberships)/\(id)" }

    private static func encodedPathSegment(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
