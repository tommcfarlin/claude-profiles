// url-handler.swift
// Shows or sets the default app for claude:// links.
//
// Usage:
//   swift url-handler.swift get          Print the path of the current handler.
//   swift url-handler.swift set <app>    Make <app> the handler.

import AppKit

let scheme = "claude"
let args = CommandLine.arguments

func current() -> String {
  NSWorkspace.shared.urlForApplication(toOpen: URL(string: "\(scheme)://")!)?.path ?? ""
}

switch (args.count, args.count > 1 ? args[1] : "") {
case (2, "get"):
  print(current())
case (3, "set"):
  let app = URL(fileURLWithPath: args[2])
  var failure: Error?
  let done = DispatchSemaphore(value: 0)
  NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: scheme) { error in
    failure = error
    done.signal()
  }
  // The completion handler runs on another queue, so wait on this one.
  while done.wait(timeout: .now() + 0.1) == .timedOut {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
  }
  if let failure = failure {
    FileHandle.standardError.write("could not set the \(scheme):// handler: \(failure)\n".data(using: .utf8)!)
    exit(1)
  }
  print(current())
default:
  FileHandle.standardError.write("usage: url-handler.swift get | set <app path>\n".data(using: .utf8)!)
  exit(2)
}
