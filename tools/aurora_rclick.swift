// aurora_rclick <x> <y>
// Dev tool: posts a synthesized right mouse click (context-menu trigger)
// at a screen point. Used by quicktest.sh; compiled on demand.
import CoreGraphics
import Foundation
// Post a RIGHT click (context menu trigger) at x,y.
let a = CommandLine.arguments
guard a.count >= 3, let x = Double(a[1]), let y = Double(a[2]) else { exit(1) }
let pt = CGPoint(x: x, y: y)
let down = CGEvent(mouseEventSource: nil, mouseType: .rightMouseDown, mouseCursorPosition: pt, mouseButton: .right)
let up = CGEvent(mouseEventSource: nil, mouseType: .rightMouseUp, mouseCursorPosition: pt, mouseButton: .right)
down?.post(tap: .cghidEventTap); usleep(60_000); up?.post(tap: .cghidEventTap)
print("rclicked \(a[1]),\(a[2])")
