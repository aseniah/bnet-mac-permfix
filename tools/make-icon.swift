// Draws the app icon: an open padlock with a check mark. Usage: swift tools/make-icon.swift <output.png>
import AppKit

let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: size - 200, height: size - 200), xRadius: 185, yRadius: 185)
NSGradient(starting: NSColor(red: 0.10, green: 0.45, blue: 0.50, alpha: 1), ending: NSColor(red: 0.16, green: 0.68, blue: 0.62, alpha: 1))!
    .draw(in: tile, angle: 90)
NSColor.white.set()
let shackle = NSBezierPath()
shackle.lineWidth = 62; shackle.lineCapStyle = .round
shackle.move(to: NSPoint(x: 395, y: 520)); shackle.line(to: NSPoint(x: 395, y: 660))
shackle.appendArc(withCenter: NSPoint(x: 512, y: 660), radius: 117, startAngle: 180, endAngle: 0, clockwise: true)
shackle.stroke()
NSBezierPath(roundedRect: NSRect(x: 312, y: 250, width: 400, height: 310), xRadius: 56, yRadius: 56).fill()
NSColor(red: 0.12, green: 0.52, blue: 0.54, alpha: 1).set()
let check = NSBezierPath()
check.lineWidth = 56; check.lineCapStyle = .round; check.lineJoinStyle = .round
check.move(to: NSPoint(x: 420, y: 402)); check.line(to: NSPoint(x: 488, y: 336)); check.line(to: NSPoint(x: 610, y: 474))
check.stroke()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
