// Builds a macOS-style icon: artwork clipped to Apple's 824pt rounded tile
// centered on a transparent 1024 canvas, with a soft drop shadow.
import AppKit

let args = CommandLine.arguments
let src = NSImage(contentsOfFile: args[1])!
let out = URL(fileURLWithPath: args[2])

let canvas: CGFloat = 1024, tile: CGFloat = 824, radius: CGFloat = 185.4
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let rect = NSRect(x: (canvas - tile) / 2, y: (canvas - tile) / 2 + 10, width: tile, height: tile)
let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor.white.setFill()
path.fill()
NSGraphicsContext.restoreGraphicsState()

path.addClip()
src.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: out)
