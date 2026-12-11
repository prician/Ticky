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
    private var beatSchedule: BeatAccentSchedule?
    private var currentAccentPattern: AccentPattern = .none
    private var pausedAt: Date?

    public init() {}

    public func start(bpm: BPM) throws {
        try start(bpm: bpm, accentPattern: .none)
    }

    public func start(bpm: BPM, accentPattern: AccentPattern) throws {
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
            let now = Date()
            let schedule = BeatAccentSchedule(
                bpm: bpm,
                accentPattern: accentPattern,
                startingAt: now
            )
            let buffer = try Self.makeTickBuffer(
                sampleRate: sampleRate,
                bpm: bpm,
                accentPattern: accentPattern,
                startingBeatIndex: schedule.nextBeat.index,
                leadFrames: 0,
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
            beatSchedule = schedule
            currentAccentPattern = accentPattern
            pausedAt = nil
            isPlaying = true
            observeAudioRouteChanges(engine: engine, session: session)
        } catch {
            tearDownAudio(deactivateSession: true)
            throw AudioPlaybackError.routeUnavailable
        }
    }

    public func changeBPM(to bpm: BPM) throws {
        try changeBPM(
            to: bpm,
            accentPattern: currentAccentPattern,
            restartsAccentCycle: false
        )
    }

    public func changeBPM(
        to bpm: BPM,
        accentPattern: AccentPattern,
        restartsAccentCycle: Bool
    ) throws {
        guard isPlaying else { return }
        guard hasUsableAudioRoute() else {
            failAudioRoute()
            throw AudioPlaybackError.routeUnavailable
        }

        do {
            let now = pausedAt ?? Date()
            var schedule = beatSchedule ?? BeatAccentSchedule(
                bpm: bpm,
                accentPattern: accentPattern,
                startingAt: now
            )
            let nextBeat = schedule.changeBPM(
                to: bpm,
                accentPattern: accentPattern,
                at: now,
                restartsAccentCycle: restartsAccentCycle
            )
            beatSchedule = schedule
            currentAccentPattern = accentPattern
            if pausedAt == nil {
                try replaceAudioBuffer(
                    with: schedule,
                    nextBeat: nextBeat,
                    playedAt: now
                )
            }
        } catch {
            throw AudioPlaybackError.bufferAllocationFailed
        }
    }

    public func pause() throws {
        guard isPlaying else { return }
        let now = Date()
        if var schedule = beatSchedule {
            schedule.advance(to: now)
            beatSchedule = schedule
        }
        pausedAt = now
        player?.pause()
    }

    public func resume() throws {
        guard isPlaying, let player, let format else { return }
        guard hasUsableAudioRoute() else {
            failAudioRoute()
            throw AudioPlaybackError.routeUnavailable
        }

        let now = Date()
        if let pausedAt, var schedule = beatSchedule {
            schedule.delayNextBeat(by: now.timeIntervalSince(pausedAt))
            beatSchedule = schedule
            do {
                try replaceAudioBuffer(
                    with: schedule,
                    nextBeat: schedule.nextBeat,
                    playedAt: now
                )
            } catch {
                throw AudioPlaybackError.bufferAllocationFailed
            }
        } else if !player.isPlaying {
            player.play()
        }
        self.pausedAt = nil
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
        beatSchedule = nil
        currentAccentPattern = .none
        pausedAt = nil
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

    private func replaceAudioBuffer(
        with schedule: BeatAccentSchedule,
        nextBeat: ScheduledBeat,
        playedAt date: Date
    ) throws {
        guard let player, let format else { return }

        let leadFrames = max(
            0,
            Int((nextBeat.dueDate.timeIntervalSince(date) * format.sampleRate).rounded())
        )
        let beatsInLoop = schedule.accentPattern == .heavyLight ? 2 : 1
        let nextLoopBeatIndex = nextBeat.index + beatsInLoop
        let transition = try Self.makeTickBuffer(
            sampleRate: format.sampleRate,
            bpm: schedule.bpm,
            accentPattern: schedule.accentPattern,
            startingBeatIndex: nextBeat.index,
            leadFrames: leadFrames,
            format: format
        )
        let loop = try Self.makeTickBuffer(
            sampleRate: format.sampleRate,
            bpm: schedule.bpm,
            accentPattern: schedule.accentPattern,
            startingBeatIndex: nextLoopBeatIndex,
            leadFrames: 0,
            format: format
        )

        player.stop()
        player.scheduleBuffer(transition, at: nil, options: [])
        player.scheduleBuffer(loop, at: nil, options: .loops)
        player.play()
    }

    private static func makeTickBuffer(
        sampleRate: Double,
        bpm: BPM,
        accentPattern: AccentPattern,
        startingBeatIndex: Int,
        leadFrames: Int,
        format: AVAudioFormat
    ) throws -> AVAudioPCMBuffer {
        let beatFrameCount = Int((sampleRate * bpm.secondsPerBeat).rounded())
        let beatsInLoop = accentPattern == .heavyLight ? 2 : 1
        let frameCount = leadFrames + beatFrameCount * beatsInLoop
        guard beatFrameCount > 0,
              let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(frameCount)
              ),
              let samples = buffer.floatChannelData?[0] else {
            throw AudioPlaybackError.bufferAllocationFailed
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)

        for frame in 0..<frameCount {
            samples[frame] = 0.00001
        }

        let firstTickFrame = max(0, leadFrames)
        writeTick(
            to: samples,
            at: firstTickFrame,
            beatAccent: accentPattern.beatAccent(forBeatIndex: startingBeatIndex),
            sampleRate: sampleRate,
            frameCount: frameCount
        )
        if accentPattern == .heavyLight {
            writeTick(
                to: samples,
                at: firstTickFrame + beatFrameCount,
                beatAccent: accentPattern.beatAccent(
                    forBeatIndex: startingBeatIndex + 1
                ),
                sampleRate: sampleRate,
                frameCount: frameCount
            )
        }

        return buffer
    }

    private static func writeTick(
        to samples: UnsafeMutablePointer<Float>,
        at startFrame: Int,
        beatAccent: BeatAccent,
        sampleRate: Double,
        frameCount: Int
    ) {
        let frequency: Double
        let amplitude: Double
        let duration: Double
        switch beatAccent {
        case .heavy:
            frequency = 820
            amplitude = 0.62
            duration = 0.038
        case .light:
            frequency = 1_460
            amplitude = 0.26
            duration = 0.022
        case .regular:
            frequency = 1_200
            amplitude = 0.4
            duration = 0.025
        }

        let tickFrameCount = min(Int(sampleRate * duration), frameCount - startFrame)
        guard tickFrameCount > 0 else { return }
        for frame in 0..<tickFrameCount {
            let progress = Double(frame) / Double(tickFrameCount)
            let envelope = sin(.pi * progress) * exp(-4 * progress)
            let phase = 2 * Double.pi * frequency * Double(frame) / sampleRate
            samples[startFrame + frame] = Float(amplitude * sin(phase) * envelope)
        }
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
