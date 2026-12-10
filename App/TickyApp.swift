import Foundation
import SwiftUI
import TickyCore
import TickyWatchAudio

private struct UserDefaultsBPMStorage: BPMStorage {
    private static let key = "ticky.bpm"

    let defaults: UserDefaults

    func loadBPM() -> Int? {
        guard defaults.object(forKey: Self.key) != nil else { return nil }
        return defaults.integer(forKey: Self.key)
    }

    func saveBPM(_ bpm: BPM) {
        defaults.set(bpm.value, forKey: Self.key)
    }
}

@main
struct TickyApp: App {
    @State private var session = MetronomeSession(
        audioPlaybackService: WatchAudioPlaybackService(),
        bpmStorage: UserDefaultsBPMStorage(defaults: .standard)
    )

    var body: some Scene {
        WindowGroup {
            MetronomeView(session: session)
        }
    }
}
