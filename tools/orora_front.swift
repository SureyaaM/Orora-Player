// orora_front [check|set]
// Dev tool: frontmost-app check / activation via NSRunningApplication -
// deliberately NOT System Events / the AX bridge (that path can stall for
// minutes on a wedged display). "check" prints yes / "no (<frontmost>
// bundle id)" and exits 0/1; "set" activates the Orora instance.
import AppKit
import Foundation
// Frontmost-app check/activate, NSRunningApplication-based: no System Events,
// no AX bridge, cannot hang or freeze the target app.
//   .orora_front check [name]   prints "yes"/"no (<name>)", exits 0/1
//   .orora_front set [name]     activates the app
let a = CommandLine.arguments
let mode = a.count >= 2 ? a[1] : "check"
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.orora.player")
guard let app = apps.first else {
    print("no (not running)")
    exit(1)
}
switch mode {
case "set":
    app.activate(options: [.activateIgnoringOtherApps])
    print("activated")
default:
    let fm = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
    if fm == "com.orora.player" { print("yes"); exit(0) }
    print("no (\(fm))")
    exit(1)
}
