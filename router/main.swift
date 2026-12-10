// Claude Router
//
// A small background app that macOS can use as the handler for claude:// links.
// When a link arrives, it finds the running Claude Desktop instances, asks which
// one should get the link (if there is more than one), and sends the link to
// that process only.
//
// It does not read or change /Applications/Claude.app.
//
// Command-line modes, for tests. They do not show a dialog:
//   ClaudeRouter --list
//       Prints one line for each running instance: pid, name, data dir.
//   ClaudeRouter --route <url> [--choose <name>] [--dry-run]
//       Routes the link like a click does. With two or more instances,
//       --choose names the instance. --dry-run prints the target only.
//
// Environment variables, for tests only (LaunchServices never sets them):
//   CLAUDE_ROUTER_BUNDLE_ID     bundle ID of the instances (default: Claude)
//   CLAUDE_ROUTER_APP           app to open when no instance runs
//   CLAUDE_ROUTER_LAUNCHER_DIR  folder with the launchers (default: ~/Applications)

import AppKit
import Darwin

let environment = ProcessInfo.processInfo.environment
let claudeBundleID = environment["CLAUDE_ROUTER_BUNDLE_ID"] ?? "com.anthropic.claudefordesktop"
let claudeAppPath = environment["CLAUDE_ROUTER_APP"] ?? "/Applications/Claude.app"
let launcherDir = environment["CLAUDE_ROUTER_LAUNCHER_DIR"]
  ?? (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
// 'GURL' is both the event class and the event ID that macOS uses for URLs.
let getURLCode: UInt32 = 0x4755_524C

struct Instance {
  let pid: pid_t
  let name: String
  let dataDir: String  // empty for the default instance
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

/// The --user-data-dir of a process, or "" for the default instance.
func dataDir(pid: pid_t) -> String {
  let prefix = "--user-data-dir="
  guard let flag = arguments(of: pid).first(where: { $0.hasPrefix(prefix) }) else { return "" }
  return String(flag.dropFirst(prefix.count))
}

/// The name of the launcher that "create-profile.sh --default" made, for
/// example "Claude Personal". The launcher has the key ClaudeProfilesDefault.
func defaultLauncherName() -> String? {
  guard let items = try? FileManager.default.contentsOfDirectory(atPath: launcherDir) else { return nil }
  for item in items.sorted() where item.hasSuffix(".app") {
    let plist = ((launcherDir as NSString).appendingPathComponent(item) as NSString)
      .appendingPathComponent("Contents/Info.plist")
    guard let info = NSDictionary(contentsOfFile: plist),
      info["ClaudeProfilesDefault"] as? Bool == true
    else { continue }
    return (item as NSString).deletingPathExtension
  }
  return nil
}

/// The display name of an instance. The default instance gets the name of
/// its launcher, or "Claude" if it has none. An instance with
/// --user-data-dir=.../Claude-<Name> gets "Claude <Name>".
func instanceName(dataDir: String, defaultName: String) -> String {
  if dataDir.isEmpty { return defaultName }
  let base = (dataDir as NSString).lastPathComponent
  return base.hasPrefix("Claude-") ? "Claude " + base.dropFirst("Claude-".count) : base
}

func runningInstances() -> [Instance] {
  let defaultName = defaultLauncherName() ?? "Claude"
  return NSRunningApplication.runningApplications(withBundleIdentifier: claudeBundleID)
    .filter { !$0.isTerminated }
    .map { app -> Instance in
      let dir = dataDir(pid: app.processIdentifier)
      return Instance(
        pid: app.processIdentifier, name: instanceName(dataDir: dir, defaultName: defaultName),
        dataDir: dir)
    }
    .sorted { a, b in
      if a.dataDir.isEmpty != b.dataDir.isEmpty { return a.dataDir.isEmpty }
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
  // A pop-up menu works for any number of instances. Buttons do not.
  let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
  for instance in instances {
    menu.addItem(withTitle: instance.name)
  }
  alert.accessoryView = menu
  alert.addButton(withTitle: "Open")
  alert.addButton(withTitle: "Cancel")
  alert.window.initialFirstResponder = menu
  guard alert.runModal() == .alertFirstButtonReturn else { return nil }
  let index = menu.indexOfSelectedItem
  return index >= 0 && index < instances.count ? instances[index] : nil
}

/// No instance runs: let Claude.app start and take the link.
func openClaude(with url: String) {
  let task = Process()
  task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
  task.arguments = ["-a", claudeAppPath, url]
  try? task.run()
  task.waitUntilExit()
}

func route(_ url: String) {
  let instances = runningInstances()
  switch instances.count {
  case 0:
    openClaude(with: url)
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

/// Runs a command-line mode and returns its exit code, or nil for app mode.
func commandLine(_ args: [String]) -> Int32? {
  guard let mode = args.first, mode.hasPrefix("--") else { return nil }
  func value(after flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
  }
  switch mode {
  case "--list":
    for instance in runningInstances() {
      print("\(instance.pid)\t\(instance.name)\t\(instance.dataDir.isEmpty ? "(default)" : instance.dataDir)")
    }
    return 0
  case "--route":
    guard let url = value(after: "--route") else {
      FileHandle.standardError.write("error: --route needs a link\n".data(using: .utf8)!)
      return 2
    }
    let dryRun = args.contains("--dry-run")
    let instances = runningInstances()
    var target: Instance?
    switch instances.count {
    case 0:
      print("open \(claudeAppPath)")
      if !dryRun { openClaude(with: url) }
      return 0
    case 1:
      target = instances[0]
    default:
      guard let name = value(after: "--choose") else {
        FileHandle.standardError.write("error: \(instances.count) instances run. Add --choose <name>.\n".data(using: .utf8)!)
        return 3
      }
      target = instances.first { $0.name == name }
    }
    guard let chosen = target else {
      FileHandle.standardError.write("error: no running instance has that name\n".data(using: .utf8)!)
      return 4
    }
    print("\(chosen.pid)\t\(chosen.name)")
    if dryRun { return 0 }
    return send(url, to: chosen) ? 0 : 1
  default:
    return nil
  }
}

if let code = commandLine(Array(CommandLine.arguments.dropFirst())) {
  exit(code)
}

let app = NSApplication.shared
let delegate = RouterDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
