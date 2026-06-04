import AppKit
import Defaults
import Foundation
import SwiftUI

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
    var skyHour: Int?  // Hour (0-23) when prompt was saved, for sky-tint on hover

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
        case id, title, content, createdDate, lastUsedDate, useCount, isPinned, isSaved, listId, imageFileNames, skyHour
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
        skyHour = try container.decodeIfPresent(Int.self, forKey: .skyHour)
    }

    /// Returns gradient colors representing the sky at the given hour (0-23).
    static func skyColors(for hour: Int) -> (top: Color, bottom: Color) {
        switch hour {
        case 5:  // dawn
            return (Color(red: 0.95, green: 0.65, blue: 0.45), Color(red: 0.55, green: 0.35, blue: 0.60))
        case 6...7:  // sunrise
            return (Color(red: 1.0, green: 0.75, blue: 0.40), Color(red: 0.45, green: 0.55, blue: 0.80))
        case 8...10:  // morning
            return (Color(red: 0.55, green: 0.78, blue: 1.0), Color(red: 0.30, green: 0.50, blue: 0.85))
        case 11...14:  // midday
            return (Color(red: 0.35, green: 0.65, blue: 1.0), Color(red: 0.15, green: 0.40, blue: 0.85))
        case 15...16:  // afternoon
            return (Color(red: 0.40, green: 0.60, blue: 0.95), Color(red: 0.20, green: 0.35, blue: 0.75))
        case 17...18:  // sunset
            return (Color(red: 1.0, green: 0.55, blue: 0.30), Color(red: 0.50, green: 0.25, blue: 0.60))
        case 19:  // dusk
            return (Color(red: 0.45, green: 0.30, blue: 0.65), Color(red: 0.15, green: 0.15, blue: 0.40))
        case 20...22:  // evening
            return (Color(red: 0.18, green: 0.18, blue: 0.45), Color(red: 0.08, green: 0.08, blue: 0.25))
        default:  // night (23, 0-4)
            return (Color(red: 0.08, green: 0.08, blue: 0.22), Color(red: 0.03, green: 0.03, blue: 0.12))
        }
    }
}

struct PromptList: Codable, Identifiable, Defaults.Serializable, Hashable {
    var id: UUID = UUID()
    var name: String
    var createdDate: Date = Date()
}
