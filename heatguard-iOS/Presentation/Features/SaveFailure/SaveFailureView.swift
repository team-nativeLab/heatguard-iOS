import SwiftUI

struct SaveFailureView: View {
    let failure: HGRecordSaveFailure
    let onRetry: () -> Void
    let onTemporarySave: () -> Void
    let onSiteSelection: () -> Void

    @State private var hasAppeared = false

    init(
        failure: HGRecordSaveFailure,
        onRetry: @escaping () -> Void = {},
        onTemporarySave: @escaping () -> Void = {},
        onSiteSelection: @escaping () -> Void = {}
    ) {
        self.failure = failure
        self.onRetry = onRetry
        self.onTemporarySave = onTemporarySave
        self.onSiteSelection = onSiteSelection
    }

    var body: some View {
        HGStatusPopup(title: "기록 저장") {
            statusCard.padding(.top, 52)
            HGPopupCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("오류 내용")
                        .font(HGFont.bold(15))
                    Text(failure.title)
                        .font(HGFont.semiBold(15))
                        .foregroundStyle(HGColor.primaryText)
                    Text(failure.message)
                        .font(HGFont.medium(15))
                        .foregroundStyle(HGColor.secondaryText)
                        .lineSpacing(8)
                    Text(failure.diagnosticCode)
                        .font(HGFont.regular(11, relativeTo: .caption2))
                        .foregroundStyle(HGColor.secondaryText)
                }
                .frame(maxWidth: .infinity, minHeight: 83, alignment: .leading)
            }
            .padding(.horizontal, HGLayout.screenHorizontalPadding)
            .padding(.top, 26)
        } actions: {
            VStack(spacing: 14) {
                if failure.isSiteSelectionRequired {
                    HGPrimaryButton(title: "임시저장 후 현장 선택하기", action: onSiteSelection)
                } else {
                    HGPrimaryButton(title: "다시 시도하기", action: onRetry)
                    HGSecondaryButton(title: "임시저장 후 나가기", action: onTemporarySave)
                }
            }
            .padding(.horizontal, 28)
        }
        // 저장이 안 됐다는 걸 화면을 보지 않아도 알 수 있게 한 번 진동한다.
        .sensoryFeedback(.error, trigger: hasAppeared) { _, appeared in appeared }
        .onAppear { hasAppeared = true }
    }

    private var statusCard: some View {
        HGPopupCard {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(HGColor.saveFailureIconBackground)
                        .frame(width: 84, height: 84)

                    Image("Warning")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 59, height: 59)
                }
                Text("기록을 저장하지 못했어요")
                    .font(HGFont.bold(20, relativeTo: .title2))
                    .padding(.top, 34)
                Text(guidance)
                    .multilineTextAlignment(.center)
                    .font(HGFont.semiBold(15))
                    .foregroundStyle(HGColor.secondaryText)
                    .padding(.top, 15)
            }
            .frame(maxWidth: .infinity, minHeight: 178)
        }
        .padding(.horizontal, HGLayout.screenHorizontalPadding)
    }

    private var guidance: String {
        if failure.isSiteSelectionRequired { return "현장을 선택한 후 다시 시도해 주세요" }
        if failure.isNetworkFailure { return "네트워크 연결을 확인한 후 다시 시도해 주세요" }
        return "잠시 후 다시 시도해 주세요"
    }
}
