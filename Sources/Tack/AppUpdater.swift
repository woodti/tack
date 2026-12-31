import Foundation
import Observation
import Sparkle
import SwiftUI

/// In-app automatic updates powered by Sparkle 2.
/// Updates must pass both EdDSA signature verification and Developer ID checks before installation.
@MainActor @Observable
final class AppUpdater {
    /// Nil when running without `SUFeedURL` / `SUPublicEDKey` (e.g. `swift run` or local dev builds).
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observers: [NSKeyValueObservation] = []

    private(set) var canCheck = false
    private(set) var automaticallyChecksForUpdates = false
    private(set) var automaticallyDownloadsUpdates = false

    var isAvailable: Bool { controller != nil }
    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    init() {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let feed = info["SUFeedURL"] as? String,
              !feed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !feed.contains("__FEED_URL__"),
              let key = info["SUPublicEDKey"] as? String,
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !key.contains("__UPDATE_PUBLIC_KEY__") else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        observers = [
            observe(controller.updater, \.canCheckForUpdates) { $0.canCheck = $1 },
            observe(controller.updater, \.automaticallyChecksForUpdates) { $0.automaticallyChecksForUpdates = $1 },
            observe(controller.updater, \.automaticallyDownloadsUpdates) { $0.automaticallyDownloadsUpdates = $1 },
        ]
    }

    func checkForUpdates() {
        controller?.updater.checkForUpdates()
    }

    func binding(_ key: ReferenceWritableKeyPath<SPUUpdater, Bool>) -> Binding<Bool> {
        Binding(
            get: {
                key == \.automaticallyChecksForUpdates
                    ? self.automaticallyChecksForUpdates
                    : self.automaticallyDownloadsUpdates
            },
            set: { self.controller?.updater[keyPath: key] = $0 }
        )
    }

    private func observe(
        _ updater: SPUUpdater,
        _ key: KeyPath<SPUUpdater, Bool>,
        _ apply: @escaping @MainActor @Sendable (AppUpdater, Bool) -> Void
    ) -> NSKeyValueObservation {
        updater.observe(key, options: [.initial, .new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    apply(self, value)
                }
            } else {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    apply(self, value)
                }
            }
        }
    }
}

struct CheckForUpdatesButton: View {
    var updater: AppUpdater

    var body: some View {
        Button("检查更新…") {
            updater.checkForUpdates()
        }
        .disabled(!updater.canCheck)
    }
}
