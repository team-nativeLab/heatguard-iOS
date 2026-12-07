import SwiftUI
import UIKit

enum HGPasswordResetStep: Int, CaseIterable {
    case email = 1
    case verification
    case password

    var title: String {
        switch self {
        case .email: "이메일 입력"
        case .verification: "이메일 인증"
        case .password: "새 비밀번호 설정"
        }
    }
}

/// 재설정 입력값 규칙. 가입 화면과 같은 비밀번호 규칙을 쓴다.
enum HGPasswordResetRules {
    static let resendInterval: TimeInterval = 60
    static let passwordGuide = "영문, 숫자를 포함해 8자 이상 입력해 주세요"

    static func isValidEmail(_ value: String) -> Bool {
        let normalizedEmail = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalizedEmail.contains("@") && normalizedEmail.split(separator: "@").last?.contains(".") == true
    }

    static func isValidPassword(_ value: String) -> Bool {
        value.count >= 8 && value.contains(where: \.isLetter) && value.contains(where: \.isNumber)
    }

    /// 재발송까지 남은 초. 0이면 바로 다시 받을 수 있다.
    static func secondsUntilResend(sentAt: Date?, now: Date) -> Int {
        guard let sentAt else { return 0 }
        return max(0, Int((sentAt.addingTimeInterval(resendInterval).timeIntervalSince(now)).rounded(.up)))
    }
}

/// 로그인 화면에서 여는 비밀번호 재설정 3단계 화면.
/// 완료하면 바꾼 이메일을 넘기고 로그인 화면으로 돌아간다. 자동 로그인은 하지 않는다.
struct PasswordResetFlowView: View {
    let onCompleted: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    private let service = HGPasswordResetService()

    @State private var step = HGPasswordResetStep.email
    @State private var email: String
    @State private var verificationCode = ""
    @State private var resetToken: String?
    @State private var newPassword = ""
    @State private var passwordConfirmation = ""
    @State private var codeExpiresAt: Date?
    @State private var codeSentAt: Date?
    @State private var isVerificationCodeFocused = false
    @State private var busy = false
    @State private var codeErrorMessage: String?
    @State private var errorMessage: String?

    /// `startingStep`은 미리보기·화면 확인용이다. 실제 진입은 항상 이메일 단계부터 시작한다.
    init(
        initialEmail: String = "",
        startingStep: HGPasswordResetStep = .email,
        onCompleted: @escaping (String) -> Void = { _ in }
    ) {
        self.onCompleted = onCompleted
        _email = State(initialValue: initialEmail.trimmingCharacters(in: .whitespacesAndNewlines))
        _step = State(initialValue: startingStep)
        if startingStep == .verification {
            _codeExpiresAt = State(initialValue: Date().addingTimeInterval(10 * 60))
            _codeSentAt = State(initialValue: Date())
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HGRegistrationProgress(step: step.rawValue, title: step.title)
                    .id(step)
                switch step {
                case .email: emailStep
                case .verification: verificationStep
                case .password: passwordStep
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(HGFont.regular(12, relativeTo: .caption))
                        .foregroundStyle(HGColor.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("passwordReset.error")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .dismissKeyboardOnBackgroundTap()
        .background(HGColor.appBackground.ignoresSafeArea())
        .navigationTitle("비밀번호 재설정")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(HGColor.appBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: goBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(HGColor.primaryText)
                        .frame(width: 44, height: 44, alignment: .leading)
                }
                .accessibilityLabel(step == .email ? "로그인으로 돌아가기" : "이전 단계")
                .accessibilityIdentifier("passwordReset.back")
            }
            ToolbarItem(placement: .principal) {
                Text("비밀번호 재설정")
                    .font(HGFont.semiBold(18, relativeTo: .headline))
                    .foregroundStyle(HGColor.primaryText)
            }
        }
        .onChange(of: email) { _, _ in errorMessage = nil }
        .onChange(of: newPassword) { _, _ in errorMessage = nil }
        .onChange(of: passwordConfirmation) { _, _ in errorMessage = nil }
    }

    // MARK: - 단계별 화면

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("가입한 이메일을\n입력해주세요")
                .font(HGFont.bold(22, relativeTo: .title2))
                .foregroundStyle(HGColor.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text("가입된 이메일이면 비밀번호를 다시 정할 수 있는 6자리 인증번호를 보내드려요")
                .font(HGFont.regular(13, relativeTo: .subheadline))
                .foregroundStyle(HGColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HGTextField(
                title: "이메일",
                placeholder: "example@email.com",
                text: $email,
                fieldHeight: 50,
                inputType: .email
            )
            .accessibilityIdentifier("passwordReset.email")
        }
    }

    private var verificationStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("인증번호를\n입력해주세요")
                .font(HGFont.bold(22, relativeTo: .title2))
                .foregroundStyle(HGColor.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(email)로 보낸 6자리 숫자를 입력해주세요\n메일이 없다면 스팸함과 이메일 주소를 확인해주세요")
                .font(HGFont.regular(12, relativeTo: .caption))
                .foregroundStyle(HGColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            verificationCodeInput

            if let codeErrorMessage {
                Text(codeErrorMessage)
                    .font(HGFont.regular(11, relativeTo: .caption))
                    .foregroundStyle(HGColor.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("passwordReset.code.error")
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let waitSeconds = HGPasswordResetRules.secondsUntilResend(sentAt: codeSentAt, now: context.date)
                HStack {
                    HStack(spacing: 4) {
                        Text("남은 시간")
                            .foregroundStyle(HGColor.secondaryText)
                        Text(formattedRemainingTime(at: context.date))
                            .font(HGFont.semiBold(12, relativeTo: .caption))
                            .foregroundStyle(HGColor.primary)
                    }
                    .font(HGFont.regular(11, relativeTo: .caption))
                    Spacer()
                    Button(resendTitle(waitSeconds: waitSeconds)) {
                        Task { await requestCode() }
                    }
                    .font(HGFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(waitSeconds > 0 ? HGColor.secondaryText : HGColor.primaryText)
                    .disabled(busy || waitSeconds > 0)
                    .accessibilityIdentifier("passwordReset.resend")
                }
            }
        }
    }

    private var verificationCodeInput: some View {
        let digits = Array(verificationCode)
        return HStack(spacing: 10) {
            ForEach(0..<6, id: \.self) { index in
                Text(index < digits.count ? String(digits[index]) : "")
                    .font(HGFont.semiBold(20, relativeTo: .title3))
                    .foregroundStyle(HGColor.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(HGColor.surface, in: RoundedRectangle(cornerRadius: 11))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(
                                codeErrorMessage != nil ? HGColor.error :
                                    (isVerificationCodeFocused && index == min(digits.count, 5)
                                        ? HGColor.primary : HGColor.textInputBorder),
                                lineWidth: 1
                            )
                    }
            }
        }
        .overlay {
            HGOneTimeCodeTextField(text: $verificationCode, isFocused: $isVerificationCodeFocused)
                .opacity(0.02)
                .accessibilityLabel("비밀번호 재설정 인증번호 6자리")
                .accessibilityIdentifier("passwordReset.code")
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: HGKeyboardInputFramesPreferenceKey.self,
                            value: [geometry.frame(in: .named(HGKeyboardDismissTapConstants.coordinateSpace))]
                        )
                    }
                }
                .onChange(of: verificationCode) { _, value in
                    let digitsOnly = String(value.filter(\.isNumber).prefix(6))
                    if digitsOnly != value { verificationCode = digitsOnly }
                    codeErrorMessage = nil
                }
        }
        .contentShape(Rectangle())
        .onTapGesture { isVerificationCodeFocused = true }
    }

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("새 비밀번호를\n설정해주세요")
                .font(HGFont.bold(22, relativeTo: .title2))
                .foregroundStyle(HGColor.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text("바꾸면 다른 기기에서도 로그아웃돼요. 새 비밀번호로 다시 로그인해주세요")
                .font(HGFont.regular(12, relativeTo: .caption))
                .foregroundStyle(HGColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .foregroundStyle(HGColor.primary)
                Text("인증 완료")
                    .font(HGFont.semiBold(12, relativeTo: .caption))
                    .foregroundStyle(HGColor.primary)
                Text(email)
                    .font(HGFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(HGColor.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(HGColor.photoSelectionBackground, in: RoundedRectangle(cornerRadius: 10))
            HGTextField(
                title: "새 비밀번호",
                placeholder: "새 비밀번호를 입력해주세요",
                text: $newPassword,
                isSecure: true,
                fieldHeight: 46,
                inputType: .newPassword
            )
            .accessibilityIdentifier("passwordReset.newPassword")
            Text(HGPasswordResetRules.passwordGuide)
                .font(HGFont.regular(11, relativeTo: .caption))
                .foregroundStyle(
                    newPassword.isEmpty || HGPasswordResetRules.isValidPassword(newPassword)
                        ? HGColor.secondaryText : HGColor.error
                )
            HGTextField(
                title: "새 비밀번호 확인",
                placeholder: "새 비밀번호를 한 번 더 입력해주세요",
                text: $passwordConfirmation,
                isSecure: true,
                fieldHeight: 46,
                inputType: .newPassword
            )
            .accessibilityIdentifier("passwordReset.confirmPassword")
            if !passwordConfirmation.isEmpty && newPassword != passwordConfirmation {
                Text("비밀번호가 일치하지 않아요")
                    .font(HGFont.regular(11, relativeTo: .caption))
                    .foregroundStyle(HGColor.error)
            }
        }
    }

    private var footer: some View {
        HGPrimaryButton(
            title: buttonTitle,
            isEnabled: canContinue && !busy,
            isLoading: busy
        ) {
            Task { await continueFromCurrentStep() }
        }
        .accessibilityIdentifier("passwordReset.continue")
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(HGColor.appBackground)
    }

    // MARK: - 상태

    private var buttonTitle: String {
        switch step {
        case .email: busy ? "인증번호 보내는 중..." : "인증번호 받기"
        case .verification: busy ? "확인 중..." : "다음"
        case .password: busy ? "변경 중..." : "비밀번호 변경"
        }
    }

    private var canContinue: Bool {
        switch step {
        case .email:
            HGPasswordResetRules.isValidEmail(email)
        case .verification:
            verificationCode.count == 6
        case .password:
            HGPasswordResetRules.isValidPassword(newPassword) && newPassword == passwordConfirmation
        }
    }

    private func resendTitle(waitSeconds: Int) -> String {
        if busy { return "전송 중..." }
        return waitSeconds > 0 ? "\(waitSeconds)초 후 다시 받기" : "인증번호 다시 받기"
    }

    private func formattedRemainingTime(at date: Date) -> String {
        let remaining = max(0, Int((codeExpiresAt ?? date).timeIntervalSince(date)))
        return String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    private func goBack() {
        UIApplication.shared.dismissKeyboard()
        errorMessage = nil
        switch step {
        case .email:
            dismiss()
        case .verification:
            codeErrorMessage = nil
            isVerificationCodeFocused = false
            step = .email
        case .password:
            // 재설정 토큰은 한 번만 쓸 수 있으니 돌아가면 새 인증번호를 확인받는다.
            resetToken = nil
            newPassword = ""
            passwordConfirmation = ""
            verificationCode = ""
            step = .verification
            isVerificationCodeFocused = true
        }
    }

    // MARK: - 요청

    @MainActor
    private func continueFromCurrentStep() async {
        guard canContinue, !busy else { return }
        switch step {
        case .email: await requestCode()
        case .verification: await verifyCode()
        case .password: await resetPassword()
        }
    }

    @MainActor
    private func requestCode() async {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard HGPasswordResetRules.isValidEmail(normalizedEmail), !busy else { return }
        errorMessage = nil
        busy = true
        defer { busy = false }
        do {
            let expiresAt = try await service.requestCode(email: normalizedEmail)
            email = normalizedEmail
            verificationCode = ""
            resetToken = nil
            codeErrorMessage = nil
            codeExpiresAt = expiresAt
            codeSentAt = .now
            step = .verification
            isVerificationCodeFocused = true
        } catch {
            guard !error.hgIsNetworkCancellation else { return }
            let message = HGPasswordResetFailure(error: error) == .rateLimited
                ? "인증번호는 1분에 한 번만 받을 수 있어요. 잠시 후 다시 시도해주세요."
                : HGErrorPresentation(error: error).alertMessage
            if step == .verification {
                codeErrorMessage = message
            } else {
                errorMessage = message
            }
        }
    }

    @MainActor
    private func verifyCode() async {
        busy = true
        defer { busy = false }
        do {
            resetToken = try await service.verifyCode(email: email, verificationCode: verificationCode)
            codeErrorMessage = nil
            isVerificationCodeFocused = false
            step = .password
        } catch {
            guard !error.hgIsNetworkCancellation else { return }
            switch HGPasswordResetFailure(error: error) {
            case .invalidCode:
                codeErrorMessage = "인증번호가 올바르지 않거나 만료됐어요. 다시 확인해주세요."
            case .rateLimited:
                codeErrorMessage = "시도 횟수를 넘었어요. 인증번호를 다시 받아주세요."
            case .invalidResetToken, .other:
                codeErrorMessage = HGErrorPresentation(error: error).alertMessage
            }
            isVerificationCodeFocused = true
        }
    }

    @MainActor
    private func resetPassword() async {
        guard let resetToken else {
            step = .verification
            codeErrorMessage = "인증번호 확인을 다시 해주세요."
            return
        }
        UIApplication.shared.dismissKeyboard()
        busy = true
        defer { busy = false }
        do {
            try await service.resetPassword(
                email: email,
                resetToken: resetToken,
                newPassword: newPassword,
                confirmPassword: passwordConfirmation
            )
            onCompleted(email)
            dismiss()
        } catch {
            guard !error.hgIsNetworkCancellation else { return }
            if HGPasswordResetFailure(error: error) == .invalidResetToken {
                self.resetToken = nil
                verificationCode = ""
                step = .verification
                codeErrorMessage = "인증 시간이 지났어요. 인증번호를 다시 받아주세요."
            } else {
                errorMessage = HGErrorPresentation(error: error).alertMessage
            }
        }
    }
}

#Preview("1 이메일") {
    NavigationStack {
        PasswordResetFlowView(initialEmail: "worker@example.com")
    }
}

#Preview("2 인증번호") {
    NavigationStack {
        PasswordResetFlowView(initialEmail: "worker@example.com", startingStep: .verification)
    }
}

#Preview("3 새 비밀번호") {
    NavigationStack {
        PasswordResetFlowView(initialEmail: "worker@example.com", startingStep: .password)
    }
}
