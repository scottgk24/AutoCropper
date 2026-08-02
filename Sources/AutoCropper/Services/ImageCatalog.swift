import Foundation
import ImageIO

enum ImageCatalog {
    static func collectImages(
        in directory: URL,
        recursive: Bool,
        skipFolderNames: [String]
    ) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []
        let skip = skipFolderNames
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        for case let url as URL in enumerator {
            if !recursive {
                let parent = url.deletingLastPathComponent().standardizedFileURL
                if parent != directory.standardizedFileURL {
                    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        enumerator.skipDescendants()
                    }
                    continue
                }
            }

            if url.pathComponents.contains(where: { component in
                skip.contains { component.caseInsensitiveCompare($0) == .orderedSame }
            }) {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                continue
            }

            if ImagePipeline.isSupportedImage(url) {
                results.append(url)
            }
        }

        return results
    }

    static func captureDate(for url: URL) -> Date? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return nil
        }

        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String,
           let date = parseExifDate(raw) {
            return date
        }
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let raw = tiff[kCGImagePropertyTIFFDateTime] as? String,
           let date = parseExifDate(raw) {
            return date
        }
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    }

    private static func parseExifDate(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: raw)
    }

    static func sortByCaptureTime(_ urls: [URL]) -> [URL] {
        urls.enumerated().sorted { a, b in
            let da = captureDate(for: a.element)
            let db = captureDate(for: b.element)
            switch (da, db) {
            case let (x?, y?) where x != y:
                return x < y
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                let nameCmp = a.element.lastPathComponent.localizedStandardCompare(b.element.lastPathComponent)
                if nameCmp != .orderedSame { return nameCmp == .orderedAscending }
                return a.offset < b.offset
            }
        }.map(\.element)
    }
}
