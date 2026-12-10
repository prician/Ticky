import SwiftUI
import TickyCore
import TickyPhoneAudio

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
struct TickyPhoneApp: App {
    @State private var session: MetronomeSession

    init() {
        let defaults = UserDefaults.standard
        if ProcessInfo.processInfo.arguments.contains("-reset-bpm") {
            defaults.removeObject(forKey: "ticky.bpm")
        }

        _session = State(initialValue: MetronomeSession(
            audioPlaybackService: iPhoneAudioPlaybackService(),
            bpmStorage: UserDefaultsBPMStorage(defaults: defaults)
        ))
    }

    var body: some Scene {
        WindowGroup {
            PhoneBPMView(session: session)
        }
    }
}

private struct PhoneBPMView: View {
    let session: MetronomeSession

    var body: some View {
        ZStack {
            Theme.phoneBackground.ignoresSafeArea()

            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("Ticky")
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.phoneText)
                        .accessibilityIdentifier("tickyTitle")

                    HStack(spacing: 6) {
                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 7, height: 7)

                        Text("尚未同步")
                            .font(.system(.caption, design: .rounded, weight: .medium))
                            .foregroundStyle(Theme.phoneText.opacity(0.58))
                            .accessibilityIdentifier("syncStatus")
                    }
                }

                Spacer()

                VStack(spacing: 2) {
                    Text(session.bpm.value, format: .number)
                        .font(.system(size: 96, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.phoneText)
                        .accessibilityIdentifier("bpmValue")

                    Text("BPM")
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.phoneText.opacity(0.55))
                }

                HStack(spacing: 36) {
                    Button {
                        session.setBPM(session.bpm.value - 1)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: 64, height: 64)
                            .background(Theme.accent, in: Circle())
                    }
                    .accessibilityLabel("减少 BPM")
                    .accessibilityIdentifier("bpmDecreaseButton")

                    Button {
                        session.setBPM(session.bpm.value + 1)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: 64, height: 64)
                            .background(Theme.accent, in: Circle())
                    }
                    .accessibilityLabel("增加 BPM")
                    .accessibilityIdentifier("bpmIncreaseButton")
                }

                Slider(
                    value: Binding(
                        get: { Double(session.bpm.value) },
                        set: { session.setBPM(Int($0.rounded())) }
                    ),
                    in: Double(BPM.minimum)...Double(BPM.maximum),
                    step: 1
                )
                .tint(Theme.accent)
                .accessibilityLabel("BPM")
                .accessibilityIdentifier("bpmSlider")
                .padding(.horizontal, 12)

                VStack(spacing: 6) {
                    Image(systemName: "applewatch")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(Theme.phoneText.opacity(0.7))

                    Text("在手表上开始")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .foregroundStyle(Theme.phoneText.opacity(0.65))
                        .accessibilityIdentifier("watchPrompt")
                }

                Spacer()
            }
            .padding(32)
        }
    }
}
