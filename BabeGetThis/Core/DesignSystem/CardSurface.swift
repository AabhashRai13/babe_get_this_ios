import SwiftUI

/// How far a card sits off the screen's background.
enum Elevation: CaseIterable {
    case flat, card, raised

    var shadowOpacity: Double {
        switch self {
        case .flat: 0
        case .card: 0.08
        case .raised: 0.14
        }
    }

    var shadowRadius: CGFloat {
        switch self {
        case .flat: 0
        case .card: 6
        case .raised: 10
        }
    }

    var shadowY: CGFloat {
        switch self {
        case .flat: 0
        case .card: 2
        case .raised: 4
        }
    }
}

extension View {
    func cardSurface(_ fill: Color = AppColors.surfaceContainerLow,
                     radius: CGFloat = AppMetrics.cardRadius,
                     elevation: Elevation = .card,
                     isBordered: Bool = true) -> some View {
        modifier(CardSurface(fill: fill, radius: radius, elevation: elevation, isBordered: isBordered))
    }
}

private struct CardSurface: ViewModifier {
    let fill: Color
    let radius: CGFloat
    let elevation: Elevation
    let isBordered: Bool

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            // The shadow sits on the fill alone, so the card's text and icons cast none.
            // The colour is clear in dark mode, where the lighter fill carries the depth.
            .background {
                shape.fill(fill)
                    .shadow(color: AppColors.shadow.opacity(elevation.shadowOpacity),
                            radius: elevation.shadowRadius, y: elevation.shadowY)
            }
            .overlay {
                if isBordered {
                    shape.strokeBorder(AppColors.outline.opacity(AppMetrics.cardBorderOpacity),
                                       lineWidth: AppMetrics.cardBorderWidth)
                }
            }
    }
}
