// tint-icon.swift
// Writes a hue-shifted copy of an app's icon as an .iconset folder.
//
// Usage: swift tint-icon.swift <app path> <output .iconset dir> <hue degrees>
//
// The script reads the icon with NSWorkspace, so it does not read or change
// any file inside the source app bundle.

import AppKit
import CoreImage

let args = CommandLine.arguments
guard args.count == 4, let degrees = Double(args[3]) else {
  FileHandle.standardError.write("usage: tint-icon.swift <app> <out.iconset> <hue degrees>\n".data(using: .utf8)!)
  exit(2)
}

let source = NSWorkspace.shared.icon(forFile: args[1])
let outDir = args[2]
try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let context = CIContext()
let sizes: [(String, Int)] = [
  ("icon_16x16", 16), ("icon_16x16@2x", 32),
  ("icon_32x32", 32), ("icon_32x32@2x", 64),
  ("icon_128x128", 128), ("icon_128x128@2x", 256),
  ("icon_256x256", 256), ("icon_256x256@2x", 512),
  ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

for (name, px) in sizes {
  var rect = NSRect(x: 0, y: 0, width: px, height: px)
  guard let cg = source.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
    FileHandle.standardError.write("could not read icon at \(px)px\n".data(using: .utf8)!)
    exit(1)
  }
  let filter = CIFilter(name: "CIHueAdjust")!
  filter.setValue(CIImage(cgImage: cg), forKey: kCIInputImageKey)
  filter.setValue(Float(degrees * .pi / 180), forKey: kCIInputAngleKey)
  guard let output = filter.outputImage,
        let tinted = context.createCGImage(output, from: output.extent),
        let png = NSBitmapImageRep(cgImage: tinted).representation(using: .png, properties: [:])
  else {
    FileHandle.standardError.write("could not tint icon at \(px)px\n".data(using: .utf8)!)
    exit(1)
  }
  try png.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}
