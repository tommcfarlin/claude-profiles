// A fake Claude instance for tests/router-test.sh.
//
// It has its own bundle ID, so the router finds it only when the test sets
// CLAUDE_ROUTER_BUNDLE_ID. It does not claim the claude:// scheme. Each link
// that it gets goes to <out dir>/<name>.log. The name is the last part of
// --user-data-dir, or "default". The out dir is in Resources/out-dir.txt.

import AppKit

let getURLCode: UInt32 = 0x4755_524C

func logName() -> String {
  let prefix = "--user-data-dir="
  guard let flag = CommandLine.arguments.first(where: { $0.hasPrefix(prefix) }) else { return "default" }
  return (String(flag.dropFirst(prefix.count)) as NSString).lastPathComponent
}

final class FakeDelegate: NSObject, NSApplicationDelegate {
  func applicationWillFinishLaunching(_ notification: Notification) {
    NSAppleEventManager.shared().setEventHandler(
      self, andSelector: #selector(handleGetURL(_:reply:)),
      forEventClass: AEEventClass(getURLCode), andEventID: AEEventID(getURLCode))
  }

  @objc func handleGetURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    guard let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
      let outFile = Bundle.main.path(forResource: "out-dir", ofType: "txt"),
      let outDir = try? String(contentsOfFile: outFile, encoding: .utf8)
    else { return }
    let log = (outDir.trimmingCharacters(in: .whitespacesAndNewlines) as NSString)
      .appendingPathComponent(logName() + ".log")
    let line = url + "\n"
    if let handle = FileHandle(forWritingAtPath: log) {
      handle.seekToEndOfFile()
      handle.write(line.data(using: .utf8)!)
      handle.closeFile()
    } else {
      FileManager.default.createFile(atPath: log, contents: line.data(using: .utf8))
    }
  }
}

let app = NSApplication.shared
let delegate = FakeDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
