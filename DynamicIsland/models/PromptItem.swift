import AppKit
import Defaults
import Foundation

struct PromptItem: Codable, Identifiable, Defaults.Serializable, Hashable {
    var id: UUID = UUID()
    var title: String
    var content: String
    var createdDate: Date
    var lastUsedDate: Date?
    var useCount: Int = 0
    var isPinned: Bool = false
    var isSaved: Bool = false  // false = recent/ephemeral (auto-deletes on copy), true = saved
    var listId: UUID?  // nil = no custom list assigned
    var imageFileNames: [String] = []

    // MARK: - Image Storage

    static let promptImageDirectory: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport
            .appendingPathComponent("DynamicIsland", isDirectory: true)
            .appendingPathComponent("PromptImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func getImage(named fileName: String) -> NSImage? {
        let url = Self.promptImageDirectory.appendingPathComponent(fileName)
        return NSImage(contentsOf: url)
    }

    func getImageData(named fileName: String) -> Data? {
        let url = Self.promptImageDirectory.appendingPathComponent(fileName)
        return try? Data(contentsOf: url)
    }

    func deleteImageFiles() {
        for fileName in imageFileNames {
            let url = Self.promptImageDirectory.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Backward-Compatible Codable

    private enum CodingKeys: String, CodingKey {
        case id, title, content, createdDate, lastUsedDate, useCount, isPinned, isSaved, listId, imageFileNames
    }

    init(title: String, content: String, createdDate: Date) {
        self.title = title
        self.content = content
        self.createdDate = createdDate
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        content = try container.decode(String.self, forKey: .content)
        createdDate = try container.decode(Date.self, forKey: .createdDate)
        lastUsedDate = try container.decodeIfPresent(Date.self, forKey: .lastUsedDate)
        useCount = try container.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isSaved = try container.decodeIfPresent(Bool.self, forKey: .isSaved) ?? false
        listId = try container.decodeIfPresent(UUID.self, forKey: .listId)
        imageFileNames = try container.decodeIfPresent([String].self, forKey: .imageFileNames) ?? []
    }
}

struct PromptList: Codable, Identifiable, Defaults.Serializable, Hashable {
    var id: UUID = UUID()
    var name: String
    var createdDate: Date = Date()
}
