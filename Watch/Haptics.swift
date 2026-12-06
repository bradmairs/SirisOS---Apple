import WatchKit

enum Haptics {
    static func restOver() { WKInterfaceDevice.current().play(.notification) }
    static func setDone() { WKInterfaceDevice.current().play(.click) }
}
