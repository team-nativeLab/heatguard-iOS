import Foundation
import UIKit
import CryptoKit

struct HGStoredRecordDraft {
    let draft: HGRecordDraft
    let images: [UIImage]
}

struct HGRecordDraftStore {
    private let fileManager: FileManager
    private let ownerID: String?
    private let rootDirectory: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(
        fileManager: FileManager = .default,
        ownerID: String? = HGSessionStateStore.shared.userID,
        rootDirectory: URL? = nil
    ) {
        self.fileManager = fileManager
        self.ownerID = ownerID
        self.rootDirectory = rootDirectory ?? Self.defaultRootDirectory(fileManager: fileManager)
    }

    func save(draft: HGRecordDraft, images: [UIImage]) throws {
        guard let ownerID, !ownerID.isEmpty else { throw HGRecordDraftStoreError.accountRequired }
        guard !images.isEmpty || draft.type == .thermometer else { throw HGRecordDraftStoreError.photoRequired }

        try clear()
        try fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: photosDirectory, withIntermediateDirectories: true)

        let photoFileNames = try images.enumerated().map { index, image in
            let data = try HGImageProcessing.jpegData(from: image, maximumByteCount: 5 * 1_024 * 1_024)

            let fileName = "photo-\(index + 1).jpg"
            try data.write(to: photosDirectory.appending(path: fileName), options: .atomic)
            return fileName
        }

        let storedDraft = StoredDraft(ownerID: ownerID, draft: draft, photoFileNames: photoFileNames)
        let data = try encoder.encode(storedDraft)
        try data.write(to: draftFileURL, options: .atomic)
    }

    func load() throws -> HGStoredRecordDraft? {
        guard let ownerID, !ownerID.isEmpty else { return nil }
        guard fileManager.fileExists(atPath: draftFileURL.path) else { return nil }

        let data = try Data(contentsOf: draftFileURL)
        let storedDraft = try decoder.decode(StoredDraft.self, from: data)
        guard storedDraft.ownerID == ownerID else { return nil }
        let images = try storedDraft.photoFileNames.map { fileName in
            let photoURL = photosDirectory.appending(path: fileName)
            let attributes = try fileManager.attributesOfItem(atPath: photoURL.path)
            guard let fileSize = attributes[.size] as? NSNumber,
                  fileSize.uint64Value <= UInt64(HGImageProcessing.maximumEncodedByteCount) else {
                throw HGRecordDraftStoreError.unavailablePhotos
            }
            return try HGImageProcessing.downsampledImage(from: Data(contentsOf: photoURL))
        }

        guard images.count == storedDraft.photoFileNames.count,
              !images.isEmpty || storedDraft.draft.type == .thermometer else {
            throw HGRecordDraftStoreError.unavailablePhotos
        }

        return HGStoredRecordDraft(draft: storedDraft.draft, images: images)
    }

    func clear() throws {
        guard let ownerID, !ownerID.isEmpty else { return }
        guard fileManager.fileExists(atPath: storageDirectory.path) else { return }
        try fileManager.removeItem(at: storageDirectory)
    }

    private var storageDirectory: URL {
        let digest = SHA256.hash(data: Data((ownerID ?? "").utf8))
        let accountDirectory = digest.map { String(format: "%02x", $0) }.joined()
        return rootDirectory.appending(path: accountDirectory)
    }

    // Old drafts did not identify their owner. Never offer them to a new session.
    func clearLegacyDraft() throws {
        for name in ["draft.json", "photos"] {
            let url = rootDirectory.appending(path: name)
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }
    }

    private var photosDirectory: URL {
        storageDirectory.appending(path: "photos")
    }

    private var draftFileURL: URL {
        storageDirectory.appending(path: "draft.json")
    }

    private static func defaultRootDirectory(fileManager: FileManager) -> URL {
        let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appending(path: "Library/Application Support")
        return applicationSupport.appending(path: "HeatGuardTemporaryRecord")
    }
}

private struct StoredDraft: Codable {
    let ownerID: String
    let draft: HGRecordDraft
    let photoFileNames: [String]
}

enum HGRecordDraftStoreError: LocalizedError {
    case accountRequired
    case photoRequired
    case photoEncoding
    case unavailablePhotos

    var errorDescription: String? {
        switch self {
        case .accountRequired:
            return "계정 정보를 확인한 뒤 임시저장해주세요."
        case .photoRequired:
            return "임시저장할 사진을 선택해주세요."
        case .photoEncoding:
            return "선택한 사진을 임시저장하지 못했습니다."
        case .unavailablePhotos:
            return "임시저장한 사진을 불러오지 못했습니다."
        }
    }
}
