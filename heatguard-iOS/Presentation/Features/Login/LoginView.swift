//
//  LoginView.swift
//  heatguard-iOS
//

import SwiftUI
import UIKit

struct LoginView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var requestError: HGErrorPresentation?
    @State private var keyboardHeight: CGFloat = 0
    @State private var showsPasswordReset = false
    @State private var noticeMessage: String?

    private let authenticationService = HGAuthenticationService()
    private let onAuthenticated: (TeamSession) -> Void
    private let onSignUpTap: () -> Void

    init(
        onAuthenticated: @escaping (TeamSession) -> Void = { _ in },
        onSignUpTap: @escaping () -> Void = {}
    ) {
        self.onAuthenticated = onAuthenticated
        self.onSignUpTap = onSignUpTap
    }

    var body: some View {
        GeometryReader { geometry in
            let horizontalInset = min(28, max(18, geometry.size.width * 0.06))
            let fieldInset = min(36, max(28, geometry.size.width * 0.08))
            let isKeyboardVisible = keyboardHeight > 0
            let keyboardLift = HGKeyboardMotion.loginLift(
                keyboardHeight: keyboardHeight,
                bottomSafeArea: geometry.safeAreaInsets.bottom
            )
            let contentHeight = max(
                0,
                geometry.size.height - keyboardLift - (isKeyboardVisible ? 16 : 0)
            )

            ZStack(alignment: .top) {
                HGColor.surface
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    Image("BrandIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 80, height: 80)
                        .padding(.top, isKeyboardVisible ? 8 : 54)

                    VStack(alignment: .leading, spacing: 0) {
                        Text("안전한 현장을 위해\n로그인해주세요")
                            .font(HGFont.bold(25, relativeTo: .title))
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                        // 비밀번호를 바꾼 직후에는 같은 자리에 안내를 보여 화면 높이를 늘리지 않는다.
                        Text(noticeMessage ?? "팀 계정 이메일과 비밀번호로 로그인할 수 있어요")
                            .font(noticeMessage == nil ? HGFont.regular(14) : HGFont.medium(14))
                            .foregroundStyle(noticeMessage == nil ? HGColor.secondaryText : HGColor.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                            .accessibilityIdentifier("login.subtitle")
                        VStack(spacing: isKeyboardVisible ? 24 : 26) {
                            HGTextField(title: "이메일", placeholder: "example@email.com", text: $email, inputType: .email)
                            HGTextField(
                                title: "비밀번호", placeholder: "비밀번호를 입력해주세요", text: $password, isSecure: true,
                                errorMessage: requestError?.message, inputType: .currentPassword)
                        }
                        .padding(.top, isKeyboardVisible ? 14 : 31)
                        Button("비밀번호를 잊으셨나요?") {
                            UIApplication.shared.dismissKeyboard()
                            showsPasswordReset = true
                        }
                        .font(HGFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(HGColor.secondaryText)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 4)
                        .accessibilityIdentifier("login.forgotPassword")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, fieldInset)
                    .padding(.top, isKeyboardVisible ? 16 : 34)

                    Spacer(minLength: isKeyboardVisible ? 24 : 32)
                    HGPrimaryButton(
                        title: isSubmitting ? "로그인 중..." : "로그인",
                        isEnabled: !isSubmitting,
                        isLoading: isSubmitting,
                        height: HGLayout.primaryButtonHeight,
                        font: HGFont.bold(15),
                        cornerRadius: 14,
                        tint: HGColor.loginPrimary
                    ) { login() }
                    .padding(.horizontal, horizontalInset)
                    HStack(spacing: 6) {
                        Text("계정이 없으신가요?")
                            .foregroundStyle(HGColor.secondaryText)
                        Button("회원가입", action: onSignUpTap)
                            .font(HGFont.semiBold(13))
                            .foregroundStyle(HGColor.primary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .font(HGFont.regular(12, relativeTo: .caption))
                    .padding(.top, isKeyboardVisible ? 4 : 14)
                    .padding(.bottom, isKeyboardVisible ? 4 : 14)
                }
                .frame(maxWidth: .infinity, minHeight: contentHeight, maxHeight: contentHeight, alignment: .top)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background {
            HGColor.surface.ignoresSafeArea()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
            withAnimation(HGKeyboardMotion.animation(for: notification)) {
                keyboardHeight = HGKeyboardMotion.overlapHeight(for: notification)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .dismissKeyboardOnBackgroundTap()
        .navigationDestination(isPresented: $showsPasswordReset) {
            PasswordResetFlowView(initialEmail: email) { resetEmail in
                email = resetEmail
                password = ""
                requestError = nil
                noticeMessage = "비밀번호를 바꿨어요. 새 비밀번호로 로그인해주세요."
            }
        }
    }

    private func login() {
        UIApplication.shared.dismissKeyboard()
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            requestError = HGErrorPresentation(
                title: "입력 정보를 확인해주세요",
                message: "이메일과 비밀번호를 입력해주세요.",
                diagnosticCode: "INPUT_REQUIRED"
            )
            return
        }

        isSubmitting = true
        requestError = nil

        Task {
            defer { isSubmitting = false }

            do {
                let session = try await authenticationService.login(email: trimmedEmail, password: password)
                onAuthenticated(session)
            } catch {
                requestError = HGErrorPresentation(error: error)
            }
        }
    }
}

#Preview {
    NavigationStack {
        LoginView()
    }
}
