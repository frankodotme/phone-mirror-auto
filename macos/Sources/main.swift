import AppKit
import Foundation

var mode = "watcher"
var serial = ""
var targetPid: pid_t = 0

let args = CommandLine.arguments
var i = 1
while i < args.count {
    switch args[i] {
    case "--popup":
        mode = "popup"
    case "--controls":
        mode = "controls"
    case "--serial":
        if i + 1 < args.count {
            serial = args[i + 1]
            i += 1
        }
    case "--pid":
        if i + 1 < args.count {
            targetPid = pid_t(args[i + 1]) ?? 0
            i += 1
        }
    default:
        break
    }
    i += 1
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate(mode: mode, serial: serial, pid: targetPid)
app.delegate = delegate
app.run()
