#!/usr/bin/swift
import AppKit
import Foundation

// Extract a PNG from the macOS clipboard. Exit 2 when it contains no image.
let pasteboard = NSPasteboard.general
let output = CommandLine.arguments.count == 2 ? CommandLine.arguments[1] : ""
guard !output.isEmpty else { exit(3) }
if let png = pasteboard.data(forType: .png), !png.isEmpty {
    do { try png.write(to: URL(fileURLWithPath: output), options: .atomic); exit(0) }
    catch { fputs("无法写入图片：\(error)\n", stderr); exit(3) }
}
if let tiff = pasteboard.data(forType: .tiff),
   let bitmap = NSBitmapImageRep(data: tiff),
   let png = bitmap.representation(using: .png, properties: [:]) {
    do { try png.write(to: URL(fileURLWithPath: output), options: .atomic); exit(0) }
    catch { fputs("无法写入图片：\(error)\n", stderr); exit(3) }
}
exit(2)
