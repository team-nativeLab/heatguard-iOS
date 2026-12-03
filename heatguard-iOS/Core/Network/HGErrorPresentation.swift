import Foundation

struct HGErrorPresentation: Hashable {
    let title: String
    let message: String
    let diagnosticCode: String

    init(title: String, message: String, diagnosticCode: String) {
        self.title = title
        self.message = message
        self.diagnosticCode = diagnosticCode
    }

    init(error: Error) {
        if let apiError = error as? HGAPIError {
            title = apiError.failureTitle
            message = apiError.localizedDescription
            diagnosticCode = apiError.diagnosticCode
            return
        }

        if let uploadError = error as? HGRecordUploadError {
            title = "사진 업로드 오류"
            message = uploadError.localizedDescription
            diagnosticCode = uploadError.diagnosticCode
            return
        }

        if let imageError = error as? HGImageProcessingError {
            title = "사진 처리 오류"
            message = imageError.localizedDescription
            diagnosticCode = imageError == .photoTooLarge ? "PHOTO_TOO_LARGE" : "INVALID_PHOTO"
            return
        }

        if let emergencyError = error as? HGEmergencyCallError {
            title = "긴급 호출 오류"
            message = emergencyError.localizedDescription
            diagnosticCode = emergencyError.diagnosticCode
            return
        }

        if let urlError = error as? URLError {
            title = "네트워크 연결 오류"
            message = urlError.localizedDescription
            diagnosticCode = "URL_ERROR_\(urlError.code.rawValue)"
            return
        }

        title = "처리 중 오류가 발생했습니다"
        message = error.localizedDescription
        diagnosticCode = String(describing: type(of: error))
    }

    var isNetworkFailure: Bool {
        diagnosticCode.hasPrefix("URL_ERROR_")
    }

    var isSiteSelectionRequired: Bool {
        diagnosticCode == HGAPIError.siteSelectionRequired.diagnosticCode
            || diagnosticCode == "HTTP 403 · \(HGAPIError.teamMembershipRequiredCode)"
    }

    var alertMessage: String {
        "\(message)\n\n오류 코드: \(diagnosticCode)"
    }
}

extension Error {
    var hgIsNetworkCancellation: Bool {
        if self is CancellationError { return true }

        let error = self as NSError
        return error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
    }
}
