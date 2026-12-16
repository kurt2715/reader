import AppKit

let script = URL(fileURLWithPath: #filePath).standardizedFileURL
let source = script.deletingLastPathComponent().appendingPathComponent("Artwork/MobyDick.png")
let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first
    ?? "Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

guard let artwork = NSBitmapImageRep(data: try Data(contentsOf: source))?.cgImage,
      artwork.width == 1254, artwork.height == 1254 else {
    fatalError("请检查白鲸图标原稿及其尺寸")
}

// Follow the inner edge of the original rounded tile, excluding the presentation shadow.
let outline = CGMutablePath()
outline.move(to: CGPoint(x: 376, y: 83))
outline.addLine(to: CGPoint(x: 870, y: 83))
outline.addCurve(to: CGPoint(x: 1164, y: 380), control1: CGPoint(x: 1040, y: 83), control2: CGPoint(x: 1164, y: 208))
outline.addLine(to: CGPoint(x: 1164, y: 887))
outline.addCurve(to: CGPoint(x: 870, y: 1178), control1: CGPoint(x: 1164, y: 1040), control2: CGPoint(x: 1030, y: 1178))
outline.addLine(to: CGPoint(x: 376, y: 1178))
outline.addCurve(to: CGPoint(x: 81, y: 887), control1: CGPoint(x: 214, y: 1178), control2: CGPoint(x: 81, y: 1040))
outline.addLine(to: CGPoint(x: 81, y: 380))
outline.addCurve(to: CGPoint(x: 376, y: 83), control1: CGPoint(x: 81, y: 210), control2: CGPoint(x: 208, y: 83))
outline.closeSubpath()

let size = 1024
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.interpolationQuality = .high
context.translateBy(x: 100, y: 924)
context.scaleBy(x: 824 / 1083.0, y: -824 / 1095.0)
context.translateBy(x: -81, y: -83)
context.addPath(outline)
context.clip()
context.translateBy(x: 0, y: 1254)
context.scaleBy(x: 1, y: -1)
context.draw(artwork, in: CGRect(x: 0, y: 0, width: 1254, height: 1254))
let master = NSBitmapImageRep(cgImage: context.makeImage()!)
let base = output.appendingPathComponent("icon_512x512@2x.png")
try master.representation(using: .png, properties: [:])!.write(to: base, options: .atomic)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] where points * scale < size {
        let suffix = scale == 2 ? "@2x" : ""
        let file = output.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        process.arguments = ["-Z", String(points * scale), base.path, "--out", file.path]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { fatalError("生成图标失败：\(file.path)") }
    }
}
