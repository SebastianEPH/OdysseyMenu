// Genera Resources/odysseymenu-logo.png (1024x1024): monitor curvo con sol.
// Uso: swift scripts/make-icon.swift Resources/odysseymenu-logo.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.dropFirst().first ?? "Resources/odysseymenu-logo.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Pantalla curva (bordes superior e inferior arqueados)
let screen = NSBezierPath()
screen.move(to: NSPoint(x: 90, y: 330))
screen.curve(to: NSPoint(x: 934, y: 330), controlPoint1: NSPoint(x: 360, y: 390), controlPoint2: NSPoint(x: 664, y: 390))
screen.line(to: NSPoint(x: 934, y: 820))
screen.curve(to: NSPoint(x: 90, y: 820), controlPoint1: NSPoint(x: 664, y: 880), controlPoint2: NSPoint(x: 360, y: 880))
screen.close()
NSGradient(starting: NSColor(red: 0.10, green: 0.12, blue: 0.30, alpha: 1),
           ending: NSColor(red: 0.42, green: 0.16, blue: 0.80, alpha: 1))!.draw(in: screen, angle: 90)
NSColor(white: 0.85, alpha: 1).setStroke()
screen.lineWidth = 28
screen.stroke()

// Sol (brillo)
let center = NSPoint(x: 512, y: 600)
NSColor(red: 1.0, green: 0.78, blue: 0.25, alpha: 1).setFill()
NSBezierPath(ovalIn: NSRect(x: center.x - 95, y: center.y - 95, width: 190, height: 190)).fill()
NSColor(red: 1.0, green: 0.78, blue: 0.25, alpha: 1).setStroke()
for i in 0..<8 {
    let a = Double(i) * .pi / 4
    let ray = NSBezierPath()
    ray.lineWidth = 34
    ray.lineCapStyle = .round
    ray.move(to: NSPoint(x: center.x + 140 * cos(a), y: center.y + 140 * sin(a)))
    ray.line(to: NSPoint(x: center.x + 200 * cos(a), y: center.y + 200 * sin(a)))
    ray.stroke()
}

// Base
NSColor(white: 0.85, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 472, y: 200, width: 80, height: 130), xRadius: 16, yRadius: 16).fill()
NSBezierPath(roundedRect: NSRect(x: 330, y: 150, width: 364, height: 60), xRadius: 30, yRadius: 30).fill()

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Icono generado: \(out)")
