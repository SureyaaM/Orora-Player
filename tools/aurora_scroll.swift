// aurora_scroll <x> <y> <lineDelta> [count]
// Dev tool: posts synthesized scroll-wheel events (trackpad-like, in
// line units; negative lineDelta scrolls down) at a screen point.
// Used by quicktest.sh to exercise the list without a physical trackpad.
// Compiled on demand: swiftc aurora_scroll.swift -o .aurora_scroll
import CoreGraphics
import Foundation
// aurora_scroll <x> <y> <lineDelta> [count] — posts synthesized trackpad-like
// scroll wheel events at a screen point (negative lineDelta = scroll down).
let a = CommandLine.arguments
guard a.count >= 4, let x = Double(a[1]), let y = Double(a[2]), let dy = Int32(a[3]) else { exit(1) }
let n = max(1, (a.count >= 5 ? Int(a[4]) : 6) ?? 6)
let pt = CGPoint(x: x, y: y)
for _ in 0..<n {
    let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0)
    e?.location = pt
    e?.post(tap: .cghidEventTap)
    usleep(40_000)
}
print("scrolled dy=\(dy) x\(n) at \(a[1]),\(a[2])")
