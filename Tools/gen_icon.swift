// 图标生成器：1024×1024 PNG（CoreGraphics 绘制：蓝青渐变圆角方块 + 白色波形柱）
// 用法: swiftc gen_icon.swift -o gen_icon && ./gen_icon /path/to/icon_1024.png
import Foundation
import CoreGraphics
import ImageIO

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let size = 1024

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// macOS 图标规范：四周留 ~10% 透明边距，圆角方形
let inset: CGFloat = 100
let side = CGFloat(size) - inset * 2
let radius: CGFloat = 185

let rect = CGRect(x: inset, y: inset, width: side, height: side)
let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.addPath(path)
ctx.clip()

// 垂直渐变：#0A84FF → #00C2E8
let colors = [CGColor(red: 0.04, green: 0.52, blue: 1.00, alpha: 1),
              CGColor(red: 0.00, green: 0.76, blue: 0.91, alpha: 1)] as CFArray
let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: 0, y: 0), options: [])

// 轻微高光（左上白 8% → 透明）
let hl = CGGradient(colorsSpace: cs,
                    colors: [CGColor(red: 1, green: 1, blue: 1, alpha: 0.22),
                             CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                    locations: [0, 0.6])!
ctx.drawLinearGradient(hl, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: 0, y: 0), options: [])

// 白色波形柱（监控仪表意象）：5 根圆头柱，高度起伏
let barW: CGFloat = 96
let gap: CGFloat = 46
let heights: [CGFloat] = [0.38, 0.62, 0.88, 0.52, 0.72]
let maxBarH = side * 0.42
let totalW = barW * 5 + gap * 4
let startX = (CGFloat(size) - totalW) / 2
let centerY = CGFloat(size) / 2

ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
for (i, hfrac) in heights.enumerated() {
    let h = maxBarH * hfrac
    let x = startX + (barW + gap) * CGFloat(i)
    let y = centerY - h / 2
    let bar = CGRect(x: x, y: y, width: barW, height: h)
    let barPath = CGPath(roundedRect: bar, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil)
    ctx.addPath(barPath)
    ctx.fillPath()
}

// 底部基线细条（透明度 60%）
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.6))
let lineY = centerY - maxBarH * 0.72 - 40
let linePath = CGPath(roundedRect: CGRect(x: startX, y: lineY, width: totalW, height: 18),
                      cornerWidth: 9, cornerHeight: 9, transform: nil)
ctx.addPath(linePath)
ctx.fillPath()

guard let img = ctx.makeImage() else { exit(1) }
let url = URL(fileURLWithPath: outPath) as CFURL
guard let dest = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil) else { exit(2) }
CGImageDestinationAddImage(dest, img, nil)
guard CGImageDestinationFinalize(dest) else { exit(3) }
print("图标已生成: \(outPath)")
