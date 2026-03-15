import SwiftUI

/// Protocol defining the contract for pluggable avatar backends.
///
/// V1 ships with `LocalCartoonAvatarView` rendered entirely on-device.
///
/// ## Future Renderers
///
/// To add a new avatar backend (e.g., server-side photoreal via MuseTalk):
///
/// 1. Create a new SwiftUI view conforming to the same input contract
///    (`phase`, `mouthOpenness`).
/// 2. Add a case to `AppSettings.AvatarStyle`.
/// 3. Add the case to the `switch` in `AvatarView`.
///
/// ```swift
/// // TODO: Example future renderer
/// struct RemotePhotorealAvatarView: View {
///     let phase: ConversationPhase
///     let mouthOpenness: CGFloat
///     // Streams audio amplitude to a MuseTalk server and displays
///     // the returned video frames in a VideoPlayer or Metal view.
///     var body: some View { … }
/// }
/// ```
protocol AvatarRenderable {
    /// The current conversation phase that drives visual state.
    var phase: ConversationPhase { get }

    /// Mouth openness driven by audio amplitude (0.0 – 1.0).
    var mouthOpenness: CGFloat { get }
}
