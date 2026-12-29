// Builds the launch screen image (LaunchIcon, 160 × 160 pt) from the Prod app icon, with its
// corners rounded and transparent outside them.
// Uses CoreGraphics/ImageIO only (AppKit drawing crashes when run headless).
//
// Usage: swift scripts/make-launch-icon.swift <icon-1024.png> <Assets.xcassets>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3,
      let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
      let source = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    FileHandle.standardError.write("usage: make-launch-icon.swift <icon-1024.png> <Assets.xcassets>\n".data(using: .utf8)!)
    exit(1)
}
let imageset = URL(fileURLWithPath: args[2]).appendingPathComponent("LaunchIcon.imageset")
let pointSize = 160
let scales = [2, 3]
let cornerRadiusFraction: CGFloat = 0.225

func roundedIcon(side: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let rect = CGRect(x: 0, y: 0, width: side, height: side)
    let radius = CGFloat(side) * cornerRadiusFraction
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.clip()
    ctx.draw(source, in: rect)
    return ctx.makeImage()!
}

func filename(scale: Int) -> String { "launch-icon@\(scale)x.png" }

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    precondition(CGImageDestinationFinalize(dest))
}

func imageEntry(scale: Int) -> String {
    """
        {
          "filename" : "\(filename(scale: scale))",
          "idiom" : "universal",
          "scale" : "\(scale)x"
        }
    """
}

try? FileManager.default.removeItem(at: imageset)
try! FileManager.default.createDirectory(at: imageset, withIntermediateDirectories: true)
for scale in scales {
    writePNG(roundedIcon(side: pointSize * scale), to: imageset.appendingPathComponent(filename(scale: scale)))
}
let contents = """
{
  "images" : [
\(scales.map(imageEntry).joined(separator: ",\n"))
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  },
  "properties" : {
    "template-rendering-intent" : "original"
  }
}

"""
try! contents.write(to: imageset.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("wrote LaunchIcon")
