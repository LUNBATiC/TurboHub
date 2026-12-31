//
//  TurboHubApp.swift
//  TurboHub
//

import SwiftUI

@main
struct TurboHubApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(Color.thAccent)
                .onOpenURL { url in
                    _ = app.handleCallback(url: url)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active {
                        app.syncSharedCredentialsFromActiveProfile()
                    }
                }
        }
    }
}
