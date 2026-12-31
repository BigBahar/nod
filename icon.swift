// Draws Nod's icon: a head that nods. Run on a Mac: swift icon.swift
import SwiftUI
let S = 1024.0, space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ v: UInt32, _ a: Double = 1) -> CGColor { CGColor(colorSpace: space, components: [CGFloat(v >> 16 & 255) / 255, CGFloat(v >> 8 & 255) / 255, CGFloat(v & 255) / 255, a])! }
/// Without a plate the ground stays clear, for iOS to fill.
func icon(plate: UInt32?, head: UInt32, eyes: UInt32, mac: Bool = false) -> Data {
  let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: (plate == nil || mac ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
  c.translateBy(x: 0, y: S); c.scaleBy(x: 1, y: -1)
  let tile = CGRect(x: 0, y: 0, width: S, height: S), round = RoundedRectangle(cornerRadius: 184 * S / 824, style: .continuous).path(in: tile).cgPath
  if mac { c.translateBy(x: 100, y: 92); c.scaleBy(x: 824 / S, y: 824 / S); c.addPath(round); c.clip() }
  if let plate { c.setFillColor(rgb(plate)); c.fill(tile) }
  // Where the head was, a moment ago and before that.
  for (y, a) in [(338.0, 0.22), (446.0, 0.42)] { c.setFillColor(rgb(head, a)); c.fillEllipse(in: CGRect(x: 512 - 232, y: y - 232, width: 464, height: 464)) }
  c.setFillColor(rgb(head)); c.fillEllipse(in: CGRect(x: 512 - 246, y: 604 - 246, width: 492, height: 492))
  // Looking down: closed eyes, low in the face.
  c.setStrokeColor(rgb(eyes)); c.setLineWidth(40); c.setLineCap(.round)
  for x in [418.0, 606.0] { c.move(to: CGPoint(x: x - 48, y: 660)); c.addQuadCurve(to: CGPoint(x: x + 48, y: 660), control: CGPoint(x: x, y: 722)); c.strokePath() }
  return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent(), set = here.appending(path: "phone/Nod/Assets.xcassets/AppIcon.appiconset")
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for (file, png) in [("icon.png", icon(plate: 0x0E7A3F, head: 0xFFFFFF, eyes: 0x07311A)), ("icon-dark.png", icon(plate: nil, head: 0x4ADE80, eyes: 0x07200F)), ("icon-tinted.png", icon(plate: 0x1A1A1A, head: 0xF2F2F2, eyes: 0x1A1A1A))] { try! png.write(to: set.appending(path: file)) }
try! icon(plate: 0x0E7A3F, head: 0xFFFFFF, eyes: 0x07311A, mac: true).write(to: here.appending(path: "mac/icon.png"))
