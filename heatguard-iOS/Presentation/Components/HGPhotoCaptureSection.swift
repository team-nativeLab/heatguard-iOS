import AVFoundation
import PhotosUI
import SwiftUI

/// 카메라 촬영과 앨범 선택을 공통으로 제공하는 사진 입력 영역입니다.
struct HGPhotoCaptureSection: View {
    private let maximumPhotoCount = 2

    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var showsSourceDialog = false
    @State private var showsPhotoPicker = false
    @State private var showsCameraPicker = false
    @State private var showsCameraUnavailable = false
    @State private var showsCameraPermissionRequired = false
    @State private var photoImportMessage: String?
    @Binding private var images: [UIImage]
    private let isSourceSheet: Bool

    init(images: Binding<[UIImage]> = .constant([]), isSourceSheet: Bool = false) {
        _images = images
        self.isSourceSheet = isSourceSheet
    }

    var body: some View {
        Group {
            if isSourceSheet {
                sourceSheet
            } else {
                Button {
                    UIApplication.shared.dismissKeyboard()
                    showsSourceDialog = true
                } label: {
                    content
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityLabel("사진 선택")
        .accessibilityValue(selectionDescription)
        .alert("사진 추가", isPresented: $showsSourceDialog) {
            Button("카메라로 촬영") { presentCamera() }
            Button("앨범에서 선택") { showsPhotoPicker = true }
            Button("취소", role: .cancel) {}
        }
        .photosPicker(
            isPresented: $showsPhotoPicker,
            selection: $selectedPhotos,
            maxSelectionCount: availablePhotoCount,
            matching: .images
        )
        .onChange(of: selectedPhotos) { _, newItems in
            Task { await importPhotos(newItems) }
        }
        .sheet(isPresented: $showsCameraPicker) {
            HGCameraPicker { image in
                guard images.count < maximumPhotoCount else { return }
                do {
                    images.append(try HGImageProcessing.downsampledImage(from: image))
                    photoImportMessage = nil
                } catch {
                    photoImportMessage = error.localizedDescription
                }
            }
            .ignoresSafeArea()
        }
        .alert(
            showsCameraPermissionRequired ? "카메라 접근 권한이 필요합니다." : "카메라를 사용할 수 없습니다.",
            isPresented: Binding(
                get: { showsCameraUnavailable || showsCameraPermissionRequired },
                set: { isPresented in
                    if !isPresented {
                        showsCameraUnavailable = false
                        showsCameraPermissionRequired = false
                    }
                }
            )
        ) {
            if showsCameraPermissionRequired {
                Button("설정 열기") {
                    guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(settingsURL)
                }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text(
                showsCameraPermissionRequired
                    ? "설정 앱에서 HeatGuard의 카메라 접근을 허용해주세요."
                    : "실제 기기에서 카메라 촬영을 사용할 수 있습니다."
            )
        }
    }

    private var sourceSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("사진 추가")
                .font(HGFont.bold(20, relativeTo: .title2))
                .foregroundStyle(HGColor.primaryText)
            Text(selectionDescription)
                .font(HGFont.regular(14))
                .foregroundStyle(HGColor.secondaryText)
            sourceButton("사진 촬영", icon: "camera") { presentCamera() }
            sourceButton("앨범에서 선택", icon: "photo.on.rectangle") { showsPhotoPicker = true }
            if let photoImportMessage {
                Text(photoImportMessage).foregroundStyle(HGColor.error)
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HGColor.appBackground.ignoresSafeArea())
    }

    private func sourceButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(HGFont.semiBold(16))
                .foregroundStyle(HGColor.primary)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                .padding(.horizontal, 18)
                .background(HGColor.surface, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(selectedPhotoCount >= maximumPhotoCount)
    }

    private var content: some View {
        VStack(spacing: 0) {
            Image("camera")
                .resizable()
                .scaledToFit()
                .frame(width: 42, height: 42)

            Text("사진 촬영 또는\n앨범에서 선택")
                .font(HGFont.bold(15, relativeTo: .subheadline))
                .foregroundStyle(textColor)
                .multilineTextAlignment(.center)
                .padding(.top, 17)

            Text(selectionDescription)
                .font(HGFont.bold(15, relativeTo: .subheadline))
                .foregroundStyle(countColor)
                .padding(.top, 51)

            if let photoImportMessage {
                Text(photoImportMessage)
                    .font(HGFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(HGColor.error)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, minHeight: contentHeight, maxHeight: contentHeight)
        .background(backgroundColor, in: RoundedRectangle(cornerRadius: 25))
    }

    private var contentHeight: CGFloat { HGLayout.photoSelectionHeight }

    private var selectedPhotoCount: Int { images.count }
    private var availablePhotoCount: Int { max(1, maximumPhotoCount - images.count) }
    private var selectionDescription: String { selectedPhotoCount == 0 ? "1 ~ 2장 선택 가능" : "\(selectedPhotoCount) / 2장 선택됨" }

    private func presentCamera() {
        guard selectedPhotoCount < maximumPhotoCount else { return }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            showsCameraUnavailable = true
            return
        }

        Task { @MainActor in
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                showsCameraPicker = true
            case .notDetermined:
                let isAuthorized = await AVCaptureDevice.requestAccess(for: .video)
                showsCameraPicker = isAuthorized
                showsCameraPermissionRequired = !isAuthorized
            case .denied, .restricted:
                showsCameraPermissionRequired = true
            @unknown default:
                showsCameraUnavailable = true
            }
        }
    }

    private var backgroundColor: Color { HGColor.photoSelectionBackground }
    private var textColor: Color { HGColor.photoSelectionText }
    private var countColor: Color { HGColor.photoCountText }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        let availableSlots = maximumPhotoCount - images.count
        guard availableSlots > 0, !items.isEmpty else { return }

        var importedImages: [UIImage] = []
        var failedCount = 0
        for item in items.prefix(availableSlots) {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    failedCount += 1
                    continue
                }
                let image = try HGImageProcessing.downsampledImage(from: data)
                importedImages.append(image)
            } catch {
                failedCount += 1
            }
        }
        images.append(contentsOf: importedImages)
        if failedCount > 0 {
            photoImportMessage = importedImages.isEmpty
                ? "선택한 사진을 불러오지 못했습니다. 다시 선택해주세요."
                : "일부 사진을 불러오지 못했습니다. 다시 선택해주세요."
        } else {
            photoImportMessage = nil
        }
        selectedPhotos = []
    }
}
