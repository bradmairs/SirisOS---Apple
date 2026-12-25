import XCTest
@testable import SirisKit

final class OldHealthFileTests: XCTestCase {
    func testOnlyTheOldFiguresGo() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = folder.appendingPathComponent("health-last.json"), other = folder.appendingPathComponent("other.json")
        try Data("{}".utf8).write(to: old)
        try Data("{}".utf8).write(to: other)
        OldHealthFile.remove(in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
        OldHealthFile.remove(in: folder)  // and nothing to do the next time
    }
}
