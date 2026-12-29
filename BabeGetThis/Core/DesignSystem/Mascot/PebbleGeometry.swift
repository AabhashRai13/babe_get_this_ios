import SwiftUI

extension GraphicsContext {
    /// Lets the drawing that follows use `designSize` coordinates, scaled to fit and centred in `size`.
    mutating func fit(_ designSize: CGSize, in size: CGSize) {
        let scale = min(size.width / designSize.width, size.height / designSize.height)
        translateBy(x: (size.width - designSize.width * scale) / 2, y: (size.height - designSize.height * scale) / 2)
        scaleBy(x: scale, y: scale)
    }

    mutating func scale(around pivot: CGPoint, x: CGFloat, y: CGFloat) {
        translateBy(x: pivot.x, y: pivot.y)
        scaleBy(x: x, y: y)
        translateBy(x: -pivot.x, y: -pivot.y)
    }

    mutating func rotate(around pivot: CGPoint, by angle: Angle) {
        translateBy(x: pivot.x, y: pivot.y)
        rotate(by: angle)
        translateBy(x: -pivot.x, y: -pivot.y)
    }
}

extension CGRect {
    init(center: CGPoint, size: CGSize) {
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}

extension Path {
    init(circleAt center: CGPoint, radius: CGFloat) {
        self.init(ellipseIn: CGRect(center: center, size: CGSize(width: 2 * radius, height: 2 * radius)))
    }
}
