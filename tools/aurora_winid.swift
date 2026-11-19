import CoreGraphics
import Foundation
// Lists on-screen Aurora windows: "id=<n> x=<n> y=<n> w=<n> h=<n> layer=<n>"
// Optional arg: process id — only list that instance's windows (keeps a test
// instance unambiguous when the user has their own Aurora running).
let opts: CGWindowListOption = [.optionOnScreenOnly]
let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as! [[String: Any]]
let pidFilter = CommandLine.arguments.count > 1 ? (CommandLine.arguments[1].flatMap { Int($0) } ?? -1) : -1
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    guard owner == "Aurora" else { continue }
    if pidFilter >= 0 {
        let wpid = w[kCGWindowOwnerPID as String] as? Int ?? -1
        if wpid != pidFilter { continue }
    }
    let id = w[kCGWindowNumber as String] as? Int ?? 0
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    print("id=\(id) x=\(b["X"] ?? 0) y=\(b["Y"] ?? 0) w=\(b["Width"] ?? 0) h=\(b["Height"] ?? 0) layer=\(w[kCGWindowLayer as String] ?? -1)")
}
