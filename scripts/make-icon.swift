#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// 程序化生成 塔克目标 · Tack 图标：
/// 深靛海蓝圆角方块 + 极简帆船换舷（Tack）锐利折帆与目标进度弧，兼顾 512px 质感与 32px Dock 辨识度。
let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let resourcesDir = root.appendingPathComponent("Resources", isDirectory: true)
let docsDir = root.appendingPathComponent("docs", isDirectory: true)
let iconsetDir = FileManager.default.temporaryDirectory.appendingPathComponent("Tack-\(UUID().uuidString).iconset", isDirectory: true)
let outputICNS = resourcesDir.appendingPathComponent("AppIcon.icns")
try FileManager.default.createDirectory(at: resourcesDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconsetDir) }

func renderIcon(pixels: Int) -> CGImage {
    let size = CGFloat(pixels)
    let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    let inset = size * 0.088
    let card = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cardRadius = card.width * 0.2237
    let cardPath = CGPath(roundedRect: card, cornerWidth: cardRadius, cornerHeight: cardRadius, transform: nil)

    // 外阴影
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.016), blur: size * 0.032, color: CGColor(gray: 0, alpha: 0.28))
    ctx.setFillColor(CGColor(colorSpace: space, components: [0.06, 0.14, 0.28, 1])!)
    ctx.addPath(cardPath)
    ctx.fillPath()
    ctx.restoreGState()

    // 背景渐变
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: space,
        colors: [
            CGColor(colorSpace: space, components: [0.10, 0.31, 0.62, 1])!,
            CGColor(colorSpace: space, components: [0.05, 0.11, 0.24, 1])!,
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: card.midX, y: card.maxY),
        end: CGPoint(x: card.midX, y: card.minY),
        options: []
    )

    // 柔和顶部光晕
    let glowCenter = CGPoint(x: card.midX + card.width * 0.06, y: card.maxY - card.height * 0.22)
    let glowGrad = CGGradient(
        colorsSpace: space,
        colors: [
            CGColor(colorSpace: space, components: [0.25, 0.72, 1.0, 0.30])!,
            CGColor(colorSpace: space, components: [0.25, 0.72, 1.0, 0.0])!,
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: glowCenter,
        startRadius: 0,
        endCenter: glowCenter,
        endRadius: card.width * 0.65,
        options: []
    )

    // 进度圆环轨道（象征目标达成进度）
    let center = CGPoint(x: card.midX, y: card.midY)
    let ringRadius = card.width * 0.34
    let ringWidth = card.width * 0.068

    ctx.setStrokeColor(CGColor(colorSpace: space, components: [1, 1, 1, 0.16])!)
    ctx.setLineWidth(ringWidth)
    ctx.setLineCap(.round)
    ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    // 进度高亮弧（约 72%，青蓝色渐变感）
    ctx.setStrokeColor(CGColor(colorSpace: space, components: [0.36, 0.85, 0.98, 1.0])!)
    ctx.setLineWidth(ringWidth)
    ctx.setLineCap(.round)
    let startAngle = CGFloat.pi * 0.5
    let endAngle = startAngle - CGFloat.pi * 2 * 0.72
    ctx.addArc(center: center, radius: ringRadius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
    ctx.strokePath()

    // 中心「换舷三角帆 / 航向箭标」图形
    let sail = CGMutablePath()
    let sx = center.x
    let sy = center.y
    sail.move(to: CGPoint(x: sx - card.width * 0.02, y: sy + card.height * 0.21))
    sail.addLine(to: CGPoint(x: sx + card.width * 0.17, y: sy - card.height * 0.09))
    sail.addLine(to: CGPoint(x: sx - card.width * 0.02, y: sy - card.height * 0.09))
    sail.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.01), blur: size * 0.02, color: CGColor(gray: 0, alpha: 0.25))
    ctx.setFillColor(CGColor(colorSpace: space, components: [1, 1, 1, 0.96])!)
    ctx.addPath(sail)
    ctx.fillPath()
    ctx.restoreGState()

    // 左侧小副帆（象征动态转向）
    let jib = CGMutablePath()
    jib.move(to: CGPoint(x: sx - card.width * 0.06, y: sy + card.height * 0.14))
    jib.addLine(to: CGPoint(x: sx - card.width * 0.06, y: sy - card.height * 0.09))
    jib.addLine(to: CGPoint(x: sx - card.width * 0.17, y: sy - card.height * 0.09))
    jib.closeSubpath()
    ctx.setFillColor(CGColor(colorSpace: space, components: [0.56, 0.90, 1.0, 0.88])!)
    ctx.addPath(jib)
    ctx.fillPath()

    // 底部船体横弧
    let hull = CGMutablePath()
    hull.move(to: CGPoint(x: sx - card.width * 0.17, y: sy - card.height * 0.145))
    hull.addLine(to: CGPoint(x: sx + card.width * 0.17, y: sy - card.height * 0.145))
    ctx.setStrokeColor(CGColor(colorSpace: space, components: [1, 1, 1, 0.92])!)
    ctx.setLineWidth(card.width * 0.048)
    ctx.setLineCap(.round)
    ctx.addPath(hull)
    ctx.strokePath()

    // 细微高光内描边
    ctx.setStrokeColor(CGColor(colorSpace: space, components: [1, 1, 1, 0.22])!)
    ctx.setLineWidth(max(1, size * 0.004))
    ctx.addPath(cardPath.copy(strokingWithWidth: 0, lineCap: .butt, lineJoin: .miter, miterLimit: 10))
    ctx.addPath(cardPath)
    ctx.strokePath()

    ctx.restoreGState()
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "make-icon", code: 1)
    }
    try data.write(to: url)
}

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (px, name) in sizes {
    try writePNG(renderIcon(pixels: px), to: iconsetDir.appendingPathComponent(name))
}

try writePNG(renderIcon(pixels: 512), to: docsDir.appendingPathComponent("icon.png"))

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetDir.path, "-o", outputICNS.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    throw NSError(domain: "make-icon", code: Int(process.terminationStatus))
}
print("已生成 \(outputICNS.path) 与 docs/icon.png")
