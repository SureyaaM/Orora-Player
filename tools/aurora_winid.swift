import CoreGraphics
import Foundation
// Lists on-screen Aurora windows: "id=<n> x=<n> y=<n> w=<n> h=<n> layer=<n>"
let opts: CGWindowListOption = [.optionOnScreenOnly]
let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as! [[String: Any]]
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    if owner == "Aurora" {
        let id = w[kCGWindowNumber as String] as? Int ?? 0
        let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
        print("id=\(id) x=\(b["X"] ?? 0) y=\(b["Y"] ?? 0) w=\(b["Width"] ?? 0) h=\(b["Height"] ?? 0) layer=\(w[kCGWindowLayer as String] ?? -1)")
    }
}
