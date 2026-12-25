import Foundation

/// 0.26.0's Health screen kept its last figures in a file on the iPhone. The screen has gone (0.26.1), so the file goes too.
public enum OldHealthFile {
    static let name = "health-last.json"

    public static func remove(in folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }
}
