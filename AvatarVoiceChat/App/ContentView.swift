import SwiftUI

/// Root view that creates the dependency graph and presents HomeView.
///
/// The `@StateObject`s are created once and persist for the app's lifetime.
/// `HomeView` creates its own `@StateObject<HomeViewModel>` from the service.
struct ContentView: View {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var realtimeService = OpenAIRealtimeService()

    var body: some View {
        HomeView(realtimeService: realtimeService)
            .environmentObject(settings)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
