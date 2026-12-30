//
//  TurboHubApp.swift
//  TurboHub
//

import SwiftUI

@main
struct TurboHubApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(Color.thAccent)
                .onOpenURL { url in
                    _ = app.handleCallback(url: url)
                }
        }
    }
}
