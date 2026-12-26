import Foundation

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

check(ImageNavigation.nextIndex(2, step: 1, count: 3) == 0, "forward wrap")
check(ImageNavigation.nextIndex(0, step: -1, count: 3) == 2, "backward wrap")
check(ImageNavigation.nextIndex(0, step: 1, count: 0) == nil, "empty folder")
check(ImageNavigation.nextIndex(0, step: 1, count: 1) == 0, "single image")
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }
for name in ["image10.JPG", "image2.png", "image1.webp", "notes.txt", ".hidden.jpg"] {
    try Data().write(to: directory.appendingPathComponent(name))
}
try FileManager.default.createDirectory(at: directory.appendingPathComponent("folder.jpg"), withIntermediateDirectories: true)
let names = try ImageNavigation.images(in: directory).map(\.lastPathComponent)
check(names == ["image1.webp", "image2.png", "image10.JPG"], "filter and natural sort")
print("Navigation tests passed")
