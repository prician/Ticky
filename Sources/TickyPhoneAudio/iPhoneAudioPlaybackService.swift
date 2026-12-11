import TickyCore

public enum iPhoneAudioUnavailableError: Error, Equatable, Sendable {
    case unsupportedPlatform
}

#if os(iOS)
import AVFAudio
import Foundation

@MainActor
public final class iPhoneAudioPlaybackService: AudioPlaybackService {
    public var onAudioRouteFailure: (() -> Void)?

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var audioSession: AVAudioSession?
    private var routeChangeObserver: NSObjectProtocol?
    private var engineConfigurationObserver: NSObjectProtocol?
    private var format: AVAudioFormat?
    private var isPlaying = false

    public init() {}

    public func start(bpm: BPM) throws {
        guard !isPlaying else { return }

        let session = AVAudioSession.sharedInstance()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        audioSession = session
        self.engine = engine
        self.player = player

        do {
            try session.setCategory(
                .playback,
                mode: .default,
                policy: .longFormAudio,
                options: []
            )
            try session.setActive(true)

            let sampleRate = session.sampleRate
            guard sampleRate > 0,
                  let format = AVAudioFormat(
                    standardFormatWithSampleRate: sampleRate,
                    channels: 1
                  ) else {
                throw AudioPlaybackError.invalidAudioFormat
            }
            let buffer = try Self.makeContinuousTickBuffer(
                sampleRate: sampleRate,
                bpm: bpm,
                format: format
            )

            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.prepare()
            try engine.start()

            player.scheduleBuffer(
                buffer,
                at: AVAudioTime(sampleTime: 0, atRate: sampleRate),
                options: .loops
            )
            player.play()

            guard engine.isRunning,
                  player.isPlaying,
                  !session.currentRoute.outputs.isEmpty else {
                throw AudioPlaybackError.routeUnavailable
            }

            self.engine = engine
            self.player = player
            self.format = format
            isPlaying = true
            observeAudioRouteChanges(engine: engine, session: session)
        } catch {
            tearDownAudio(deactivateSession: true)
            throw AudioPlaybackError.routeUnavailable
        }
    }

    public func changeBPM(to bpm: BPM) throws {
        guard isPlaying, let player, let format else { return }
        guard hasUsableAudioRoute() else {
            failAudioRoute()
            throw AudioPlaybackError.routeUnavailable
        }

        do {
            let buffer = try Self.makeContinuousTickBuffer(
                sampleRate: format.sampleRate,
                bpm: bpm,
                format: format
            )
            let wasPlaying = player.isPlaying
            player.stop()
            player.scheduleBuffer(
                buffer,
                at: AVAudioTime(sampleTime: 0, atRate: format.sampleRate),
                options: .loops
            )
            if wasPlaying {
                player.play()
            }
        } catch {
            throw AudioPlaybackError.bufferAllocationFailed
        }
    }

    public func pause() throws {
        guard isPlaying else { return }
        player?.pause()
    }

    public func resume() throws {
        guard isPlaying, let player else { return }
        guard hasUsableAudioRoute() else {
            failAudioRoute()
            throw AudioPlaybackError.routeUnavailable
        }

        if !player.isPlaying {
            player.play()
        }
    }

    public func stop() throws {
        guard isPlaying else { return }

        tearDownAudio(deactivateSession: true)
    }

    private func observeAudioRouteChanges(
        engine: AVAudioEngine,
        session: AVAudioSession
    ) {
        let center = NotificationCenter.default
        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAudioRouteHealth()
            }
        }
        engineConfigurationObserver = center.addObserver(
            forName: Notification.Name("AVAudioEngineConfigurationChangeNotification"),
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAudioRouteHealth()
            }
        }
    }

    private func evaluateAudioRouteHealth() {
        guard isPlaying, !hasUsableAudioRoute() else { return }

        failAudioRoute()
    }

    private func hasUsableAudioRoute() -> Bool {
        guard let engine, let audioSession else { return false }

        return engine.isRunning && !audioSession.currentRoute.outputs.isEmpty
    }

    private func failAudioRoute() {
        guard isPlaying else { return }

        tearDownAudio(deactivateSession: true)
        onAudioRouteFailure?()
    }

    private func tearDownAudio(deactivateSession: Bool) {
        removeAudioRouteObservers()
        player?.stop()
        engine?.stop()

        if deactivateSession {
            try? audioSession?.setActive(
                false,
                options: .notifyOthersOnDeactivation
            )
        }

        player = nil
        engine = nil
        audioSession = nil
        format = nil
        isPlaying = false
    }

    private func removeAudioRouteObservers() {
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
            self.routeChangeObserver = nil
        }
        if let engineConfigurationObserver {
            NotificationCenter.default.removeObserver(engineConfigurationObserver)
            self.engineConfigurationObserver = nil
        }
    }

    private static func makeContinuousTickBuffer(
        sampleRate: Double,
        bpm: BPM,
        format: AVAudioFormat
    ) throws -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount(
            (sampleRate * bpm.secondsPerBeat).rounded()
        )
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: frameCount
              ),
              let samples = buffer.floatChannelData?[0] else {
            throw AudioPlaybackError.bufferAllocationFailed
        }
        buffer.frameLength = frameCount

        for frame in 0..<Int(frameCount) {
            samples[frame] = 0.00001
        }

        let tickFrameCount = min(Int(sampleRate * 0.025), Int(frameCount))
        for frame in 0..<tickFrameCount {
            let progress = Double(frame) / Double(tickFrameCount)
            let envelope = sin(.pi * progress) * exp(-4 * progress)
            let phase = 2 * Double.pi * 1_200 * Double(frame) / sampleRate
            samples[frame] = Float(0.4 * sin(phase) * envelope)
        }

        return buffer
    }
}

private enum AudioPlaybackError: Error {
    case routeUnavailable
    case invalidAudioFormat
    case bufferAllocationFailed
}
#else
@MainActor
public final class iPhoneAudioPlaybackService: AudioPlaybackService {
    public var onAudioRouteFailure: (() -> Void)?

    public init() {}

    public func start(bpm: BPM) throws {
        throw iPhoneAudioUnavailableError.unsupportedPlatform
    }

    public func pause() throws {
        throw iPhoneAudioUnavailableError.unsupportedPlatform
    }

    public func resume() throws {
        throw iPhoneAudioUnavailableError.unsupportedPlatform
    }

    public func stop() throws {
        throw iPhoneAudioUnavailableError.unsupportedPlatform
    }
}
#endif
