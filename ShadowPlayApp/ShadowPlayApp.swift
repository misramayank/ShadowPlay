import SwiftUI

@main
struct ShadowPlayApp: App {
    private let model = PlayModel.shared

    var body: some Scene {
        WindowGroup {
            ControlView(model: model)
                .preferredColorScheme(.dark)
                // iOS 27 only gives an app the projector if it registers like this.
                // Otherwise it mirrors the phone.
                .sceneAccessory {
                    ExternalNonInteractiveAccessory {
                        WallView(model: model)
                            .ignoresSafeArea()
                            .onAppear { model.projectorConnected = true }
                            .onDisappear { model.projectorConnected = false }
                    }
                }
        }
    }
}
