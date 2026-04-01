import AppKit
import Foundation
import UniformTypeIdentifiers

enum PromptImageManager {

    static let directory = PromptItem.promptImageDirectory

    private static let maxDimension: CGFloat = 2048

    /// Save an NSImage to disk as PNG, returning the generated filename
    static func save(image: NSImage, promptId: UUID) -> String? {
        let resized = downsampleIfNeeded(image)
        guard let tiff = resized.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let pngData = bitmap.representation(using: .png, properties: [:])
        else { return nil }

        let fileName = "prompt_\(promptId.uuidString)_\(UUID().uuidString.prefix(8)).png"
        let url = directory.appendingPathComponent(fileName)
        do {
            try pngData.write(to: url, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    /// Import an image from a file URL (for drag-and-drop of images)
    static func importFromURL(_ sourceURL: URL, promptId: UUID) -> String? {
        guard let image = NSImage(contentsOf: sourceURL) else { return nil }
        return save(image: image, promptId: promptId)
    }

    /// Import any file by copying it to the prompt attachments directory
    static func importFile(from sourceURL: URL, promptId: UUID) -> String? {
        let ext = sourceURL.pathExtension
        let fileName = "prompt_\(promptId.uuidString)_\(UUID().uuidString.prefix(8)).\(ext.isEmpty ? "dat" : ext)"
        let destURL = directory.appendingPathComponent(fileName)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            return fileName
        } catch {
            return nil
        }
    }

    /// Delete a single file
    static func delete(fileName: String) {
        let url = directory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }

    /// Delete all files for given filenames
    static func deleteAll(fileNames: [String]) {
        for name in fileNames {
            delete(fileName: name)
        }
    }

    /// Check if a filename represents an image based on its extension
    static func isImageFile(_ fileName: String) -> Bool {
        let ext = (fileName as NSString).pathExtension.lowercased()
        guard !ext.isEmpty else { return false }
        if let utType = UTType(filenameExtension: ext) {
            return utType.conforms(to: .image)
        }
        return false
    }

    // MARK: - Private

    private static func downsampleIfNeeded(_ image: NSImage) -> NSImage {
        let size = image.size
        guard size.width > maxDimension || size.height > maxDimension else { return image }

        let scale: CGFloat
        if size.width > size.height {
            scale = maxDimension / size.width
        } else {
            scale = maxDimension / size.height
        }
        let newSize = NSSize(width: size.width * scale, height: size.height * scale)

        let resized = NSImage(size: newSize)
        resized.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: newSize),
                   from: NSRect(origin: .zero, size: size),
                   operation: .copy, fraction: 1.0)
        resized.unlockFocus()
        return resized
    }
}
