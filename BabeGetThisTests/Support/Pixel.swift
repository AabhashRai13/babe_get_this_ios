import UIKit

struct Pixel: Equatable {
    let red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8

    /// Two renderings of one picture differ by a step or two per channel.
    func isClose(to other: Pixel, within tolerance: Int = 4) -> Bool {
        zip([red, green, blue, alpha], [other.red, other.green, other.blue, other.alpha])
            .allSatisfy { abs(Int($0) - Int($1)) <= tolerance }
    }
}

extension UIImage {
    /// The pixel at a fraction of the image's width and height, (0, 0) being its top-left corner.
    func pixel(atFraction point: CGPoint) -> Pixel? {
        let width = Int(size.width * scale), height = Int(size.height * scale)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        // UIKit draws from the top left, and so does this, to make (0, 0) the image's top-left pixel.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        UIGraphicsPopContext()

        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let column = Int(point.x * CGFloat(width - 1)), row = Int(point.y * CGFloat(height - 1))
        let offset = (row * width + column) * 4
        return Pixel(red: pixels[offset], green: pixels[offset + 1], blue: pixels[offset + 2], alpha: pixels[offset + 3])
    }
}
