import SwiftUI
import UIKit

/// Named haptic intents. Call sites say what the buzz means.
enum Haptic: CaseIterable, Sendable {
    case selection, light, medium, heavy, success
}

/// The physical effect a `Haptic` resolves to.
enum HapticEffect: Equatable, Sendable {
    case selectionChanged
    case lightImpact
    case mediumImpact
    case heavyImpact
    case successNotification
}

extension Haptic {
    var effect: HapticEffect {
        switch self {
        case .selection: .selectionChanged
        case .light: .lightImpact
        case .medium: .mediumImpact
        case .heavy: .heavyImpact
        case .success: .successNotification
        }
    }
}

/// Seam so tests can record which haptic fired.
@MainActor
protocol HapticPlaying {
    func play(_ haptic: Haptic)
}

@MainActor
struct SystemHapticPlayer: HapticPlaying {
    func play(_ haptic: Haptic) {
        switch haptic.effect {
        case .selectionChanged: UISelectionFeedbackGenerator().selectionChanged()
        case .lightImpact: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .mediumImpact: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .heavyImpact: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case .successNotification: UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
