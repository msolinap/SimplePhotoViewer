import Foundation

enum ImageNavigation {
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp"]

    static func isSupported(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    static func images(in directory: URL) throws -> [URL] {
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        return entries.filter {
            isSupported($0) && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }.sorted {
            let comparison = $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent)
            if comparison == .orderedSame { return $0.path < $1.path }
            return comparison == .orderedAscending
        }
    }

    static func nextIndex(_ current: Int, step: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return ((current + step) % count + count) % count
    }
}
