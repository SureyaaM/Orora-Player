// aurora_key [virtualKeyCode]   (default: 49 = space)
// Dev tool: posts a synthesized keyboard event to the focused window.
// Used by quicktest.sh (space = pause/resume); compiled on demand.
import CoreGraphics
import Foundation
// Post a keyboard key (default: space = 49) to the focused window.
let a = CommandLine.arguments
let code: CGKeyCode = a.count >= 2 ? (UInt16(a[1]) ?? 49) : 49
let src = CGEventSource(stateID: .combinedSessionState)
let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)
let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)
down?.post(tap: .cghidEventTap); usleep(30_000); up?.post(tap: .cghidEventTap)
print("key \(code) posted")
