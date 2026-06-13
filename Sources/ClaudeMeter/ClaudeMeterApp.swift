import SwiftUI

/// Entry point. A menu-bar-only ("accessory") app: the gauge lives in the status
/// bar and clicking it opens the detailed window. No dock icon, no main window.
@main
struct ClaudeMeterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = UsageViewModel()

    var body: some Scene {
        MenuBarExtra {
            DetailView(viewModel: viewModel)
        } label: {
            // Always-visible gauge + percentage + overflow badge.
            HStack(spacing: 3) {
                Image(nsImage: viewModel.gaugeImage)
                Text(viewModel.percentText)
                if let symbol = viewModel.menuBarStateSymbol {
                    Image(systemName: symbol)
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

/// Hides the dock icon so the app behaves like a true menu-bar utility.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
