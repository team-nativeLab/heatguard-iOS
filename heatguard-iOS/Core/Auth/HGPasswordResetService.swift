import Foundation

/// 로그인하지 않은 사용자가 이메일 인증으로 비밀번호를 다시 정하는 흐름.
/// 세 요청 모두 인증 헤더 없이 보내며, 완료돼도 자동 로그인하지 않는다.
struct HGPasswordResetService {
    private let client: HGAPIClient

    init(client: HGAPIClient = HGAPIClient()) {
        self.client = client
    }

    /// 재설정 인증번호를 보낸다. 가입되지 않은 이메일도 서버가 같은 응답을 준다.
    func requestCode(email: String) async throws -> Date {
        let response: PasswordResetCodeResponse = try await client.send(
            PasswordResetCodeRequest(email: email),
            method: "POST",
            path: HGAPIPath.passwordResetEmailCodes
        )
        guard let expiresAt = response.expiresAt.hgISO8601Date else {
            throw HGAPIError.responseDecoding
        }
        return expiresAt
    }

    /// 인증번호를 확인하고 마지막 단계에서 한 번 쓸 재설정 토큰을 받는다.
    func verifyCode(email: String, verificationCode: String) async throws -> String {
        let response: PasswordResetVerificationResponse = try await client.send(
            PasswordResetVerificationRequest(email: email, verificationCode: verificationCode),
            method: "POST",
            path: HGAPIPath.passwordResetEmailCodeVerify
        )
        guard !response.resetToken.isEmpty else {
            throw HGAPIError.responseDecoding
        }
        return response.resetToken
    }

    func resetPassword(
        email: String,
        resetToken: String,
        newPassword: String,
        confirmPassword: String
    ) async throws {
        let response: PasswordResetCompletionResponse = try await client.send(
            PasswordResetRequest(
                email: email,
                resetToken: resetToken,
                newPassword: newPassword,
                confirmPassword: confirmPassword
            ),
            method: "POST",
            path: HGAPIPath.passwordReset
        )
        guard response.passwordChanged else {
            throw HGAPIError.responseDecoding
        }
    }
}

/// 재설정 화면이 서버 오류를 어느 단계에서 어떻게 안내할지 정한다.
enum HGPasswordResetFailure: Equatable {
    /// 인증번호가 틀렸거나 만료됐다. 인증번호 단계에서 다시 입력받는다.
    case invalidCode
    /// 재설정 토큰이 만료됐거나 이미 쓰였다. 인증번호를 다시 받아야 한다.
    case invalidResetToken
    /// 재발송 간격 등 요청 횟수 제한에 걸렸다.
    case rateLimited
    case other

    init(error: Error) {
        guard case let .server(_, statusCode, serverCode) = error as? HGAPIError else {
            self = .other
            return
        }
        switch serverCode {
        case "INVALID_VERIFICATION_CODE": self = .invalidCode
        case "INVALID_RESET_TOKEN": self = .invalidResetToken
        case "RATE_LIMITED": self = .rateLimited
        default: self = statusCode == 429 ? .rateLimited : .other
        }
    }
}

private struct PasswordResetCodeRequest: Encodable {
    let email: String
}

private struct PasswordResetCodeResponse: Decodable {
    let expiresAt: String
}

private struct PasswordResetVerificationRequest: Encodable {
    let email: String
    let verificationCode: String
}

private struct PasswordResetVerificationResponse: Decodable {
    let resetToken: String
    let expiresAt: String
}

private struct PasswordResetRequest: Encodable {
    let email: String
    let resetToken: String
    let newPassword: String
    let confirmPassword: String
}

private struct PasswordResetCompletionResponse: Decodable {
    let passwordChanged: Bool
}
