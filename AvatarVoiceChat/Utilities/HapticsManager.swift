import UIKit

/// Provides haptic feedback for key interaction moments.
final class HapticsManager {
    static let shared = HapticsManager()

    private let impactLight  = UIImpactFeedbackGenerator(style: .light)
    private let impactMedium = UIImpactFeedbackGenerator(style: .medium)
    private let notification = UINotificationFeedbackGenerator()

    func prepare() {
        impactLight.prepare()
        impactMedium.prepare()
        notification.prepare()
    }

    func tap()        { impactLight.impactOccurred() }
    func connected()  { impactMedium.impactOccurred() }
    func success()    { notification.notificationOccurred(.success) }
    func error()      { notification.notificationOccurred(.error) }
}
