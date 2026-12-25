import AppKit
import CoreGraphics
import Foundation

let S = 1024
let cs = CGColorSpaceCreateDeviceRGB()
// noneSkipLast = 32 位 RGB，无 alpha 通道（App Store 禁止图标含 alpha）
guard let cg = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8,
                         bytesPerRow: 0, space: cs,
                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("cgcontext")
}
let gctx = NSGraphicsContext(cgContext: cg, flipped: false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = gctx
let rect = NSRect(x: 0, y: 0, width: S, height: S)

// 纵向渐变背景（完全不透明）
let top = NSColor(calibratedRed: 0.09, green: 0.16, blue: 0.36, alpha: 1)
let bottom = NSColor(calibratedRed: 0.20, green: 0.45, blue: 0.82, alpha: 1)
NSGradient(colors: [top, bottom])?.draw(in: rect, angle: -90)

// 装饰圆环
let ring = NSBezierPath(ovalIn: NSRect(x: 162, y: 162, width: 700, height: 700))
ring.lineWidth = 12
NSColor(calibratedWhite: 1.0, alpha: 0.16).setStroke()
ring.stroke()

func draw(_ text: String, size: CGFloat, weight: NSFont.Weight, y: CGFloat,
          color: NSColor, kern: CGFloat = 0) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
        .kern: kern
    ]
    let s = (text as NSString).size(withAttributes: attrs)
    (text as NSString).draw(at: NSPoint(x: (CGFloat(S) - s.width) / 2, y: y), withAttributes: attrs)
}

// 主字形：西里尔字母 С
draw("С", size: 520, weight: .bold, y: 292, color: .white)
// 字标与副标题
draw("СЛОВНИК", size: 74, weight: .semibold, y: 196,
     color: NSColor(calibratedWhite: 1.0, alpha: 0.92), kern: 8)
draw("РУССКО-КИТАЙСКИЙ СЛОВАРЬ", size: 30, weight: .medium, y: 806,
     color: NSColor(calibratedWhite: 1.0, alpha: 0.72), kern: 3)

gctx.flushGraphics()
NSGraphicsContext.restoreGraphicsState()

guard let image = cg.makeImage() else { fatalError("image") }
let rep = NSBitmapImageRep(cgImage: image)
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png") }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
try png.write(to: URL(fileURLWithPath: out))
print("wrote \(out): \(png.count) bytes, \(rep.pixelsWide)x\(rep.pixelsHigh), hasAlpha=\(rep.hasAlpha)")
