// Claude Router
//
// A small background app that macOS can use as the handler for claude:// links.
// When a link arrives, it finds the running Claude Desktop instances, asks which
// one should get the link (if there is more than one), and sends the link to
// that process only.
//
// It does not read or change /Applications/Claude.app.

import AppKit
import Darwin

let claudeBundleID = "com.anthropic.claudefordesktop"
let claudeAppPath = "/Applications/Claude.app"
// 'GURL' is both the event class and the event ID that macOS uses for URLs.
let getURLCode: UInt32 = 0x4755_524C

struct Instance {
  let pid: pid_t
  let name: String
}

/// Returns the command-line arguments of a process, without the executable path.
func arguments(of pid: pid_t) -> [String] {
  var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
  var size = 0
  guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
  var buffer = [UInt8](repeating: 0, count: size)
  guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }

  var argc: Int32 = 0
  memcpy(&argc, buffer, 4)
  var i = 4
  while i < size && buffer[i] != 0 { i += 1 }  // executable path
  while i < size && buffer[i] == 0 { i += 1 }  // padding

  var result: [String] = []
  var start = i
  while i < size && result.count < Int(argc) {
    if buffer[i] == 0 {
      result.append(String(decoding: buffer[start..<i], as: UTF8.self))
      start = i + 1
    }
    i += 1
  }
  return Array(result.dropFirst())  // argv[0]
}

/// The display name of an instance: "Claude" for the default instance, and
/// "Claude <Name>" for an instance with --user-data-dir=.../Claude-<Name>.
func instanceName(pid: pid_t) -> String {
  let prefix = "--user-data-dir="
  guard let flag = arguments(of: pid).first(where: { $0.hasPrefix(prefix) }) else {
    return "Claude"
  }
  let base = (String(flag.dropFirst(prefix.count)) as NSString).lastPathComponent
  return base.hasPrefix("Claude-") ? "Claude " + base.dropFirst("Claude-".count) : base
}

func runningInstances() -> [Instance] {
  NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundleID)
    .filter { !$0.isTerminated }
    .map { Instance(pid: $0.processIdentifier, name: instanceName(pid: $0.processIdentifier)) }
    .sorted { a, b in
      if a.name == "Claude" { return true }
      if b.name == "Claude" { return false }
      return a.name < b.name
    }
}

/// Sends a GetURL Apple event to one process.
func send(_ url: String, to instance: Instance) -> Bool {
  let event = NSAppleEventDescriptor(
    eventClass: AEEventClass(getURLCode),
    eventID: AEEventID(getURLCode),
    targetDescriptor: NSAppleEventDescriptor(processIdentifier: instance.pid),
    returnID: AEReturnID(kAutoGenerateReturnID),
    transactionID: AETransactionID(kAnyTransactionID))
  event.setParam(NSAppleEventDescriptor(string: url), forKeyword: keyDirectObject)
  do {
    _ = try event.sendEvent(options: NSAppleEventDescriptor.SendOptions.noReply, timeout: 5)
    NSRunningApplication(processIdentifier: instance.pid)?.activate()
    return true
  } catch {
    NSLog("Claude Router: could not send link to %@ (pid %d): %@", instance.name, instance.pid, "\(error)")
    return false
  }
}

/// A short form of the link for the dialog. The query can hold sign-in codes,
/// so the dialog shows only the path.
func summary(of url: String) -> String {
  guard let parsed = URL(string: url) else { return "a Claude link" }
  return "claude://" + (parsed.host ?? "") + parsed.path
}

func choose(from instances: [Instance], url: String) -> Instance? {
  NSApp.activate(ignoringOtherApps: true)
  let alert = NSAlert()
  alert.messageText = "Open this link in which Claude?"
  alert.informativeText = summary(of: url)
  for instance in instances {
    alert.addButton(withTitle: instance.name)
  }
  alert.addButton(withTitle: "Cancel")
  let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
  return index >= 0 && index < instances.count ? instances[index] : nil
}

func route(_ url: String) {
  let instances = runningInstances()
  switch instances.count {
  case 0:
    // No instance runs: let Claude.app start and take the link.
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    task.arguments = ["-a", claudeAppPath, url]
    try? task.run()
    task.waitUntilExit()
  case 1:
    _ = send(url, to: instances[0])
  default:
    if let target = choose(from: instances, url: url) {
      _ = send(url, to: target)
    }
  }
}

final class RouterDelegate: NSObject, NSApplicationDelegate {
  private var receivedLink = false

  func applicationWillFinishLaunching(_ notification: Notification) {
    NSAppleEventManager.shared().setEventHandler(
      self, andSelector: #selector(handleGetURL(_:reply:)),
      forEventClass: AEEventClass(getURLCode), andEventID: AEEventID(getURLCode))
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Opened without a link (for example from Finder): explain, then quit.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
      guard !self.receivedLink else { return }
      NSApp.activate(ignoringOtherApps: true)
      let alert = NSAlert()
      alert.messageText = "Claude Router"
      alert.informativeText =
        "Claude Router sends claude:// links to the Claude instance that you choose. It runs only when a link opens."
      alert.runModal()
      NSApp.terminate(nil)
    }
  }

  @objc func handleGetURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    receivedLink = true
    if let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue {
      route(url)
    }
    NSApp.terminate(nil)
  }
}

let app = NSApplication.shared
let delegate = RouterDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
