#if os(watchOS)
import AVFAudio
import Foundation
import TickyCore
import TickyAudio

@MainActor
public final class WatchAudioPlaybackService: AudioPlaybackService {
    public var onAudioRouteFailure: (() -> Void)?
    public private(set) var lastFailureDiagnostic: String?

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

        lastFailureDiagnostic = nil
        let session = AVAudioSession.sharedInstance()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        audioSession = session
        self.engine = engine
        self.player = player

        var failureStage = "prepare"
        do {
            failureStage = "setCategory"
            try session.setCategory(
                .playback,
                mode: .default,
                policy: AudioSessionConfiguration.watchMetronomeRoutePolicy.avRouteSharingPolicy,
                options: []
            )
            failureStage = "setActive"
            try session.setActive(true)

            failureStage = "readFormat"
            let sampleRate = session.sampleRate
            guard sampleRate > 0,
                  let format = AVAudioFormat(
                    standardFormatWithSampleRate: sampleRate,
                    channels: 1
                  ) else {
                throw AudioPlaybackError.invalidAudioFormat
            }
            failureStage = "buildTickBuffer"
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

            failureStage = "configureEngine"
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.prepare()
            failureStage = "startEngine"
            try engine.start()

            failureStage = "scheduleBuffer"
            player.scheduleBuffer(
                buffer,
                at: AVAudioTime(sampleTime: 0, atRate: sampleRate),
                options: .loops
            )
            player.play()

            failureStage = "verifyPlayback"
            guard engine.isRunning,
                  player.isPlaying else {
                throw AudioPlaybackServiceError.playbackFailed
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
            lastFailureDiagnostic = Self.describeFailure(
                error,
                stage: failureStage
            )
            tearDownAudio(deactivateSession: true)
            if let playbackError = error as? AudioPlaybackServiceError {
                throw playbackError
            }
            throw AudioPlaybackServiceError.playbackFailed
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
            throw AudioPlaybackServiceError.routeUnavailable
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
            throw AudioPlaybackServiceError.playbackFailed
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
            throw AudioPlaybackServiceError.routeUnavailable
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
                throw AudioPlaybackServiceError.playbackFailed
            }
        } else if !player.isPlaying {
            player.play()
        }
        self.pausedAt = nil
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
        let beatFrameCount = Int((format.sampleRate * schedule.bpm.secondsPerBeat).rounded())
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
        guard beatFrameCount > 0 else { return }

        player.stop()
        player.scheduleBuffer(transition, at: nil, options: [])
        player.scheduleBuffer(loop, at: nil, options: .loops)
        player.play()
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

        return AudioRouteHealth(
            engineIsRunning: engine.isRunning,
            reportedOutputCount: audioSession.currentRoute.outputs.count
        ).isUsable
    }

    private func failAudioRoute() {
        guard isPlaying else { return }

        lastFailureDiagnostic = Self.describeRouteFailure(
            engineIsRunning: engine?.isRunning ?? false,
            outputCount: audioSession?.currentRoute.outputs.count ?? 0
        )
        tearDownAudio(deactivateSession: true)
        onAudioRouteFailure?()
    }

    private static func describeFailure(_ error: Error, stage: String) -> String {
        let nsError = error as NSError
        let codeHex = String(format: "0x%08X", nsError.code)
        return "\(stage) | \(nsError.domain) \(nsError.code) \(codeHex) | \(nsError.localizedDescription)"
    }

    private static func describeRouteFailure(
        engineIsRunning: Bool,
        outputCount: Int
    ) -> String {
        "routeChange: engineRunning=\(engineIsRunning), outputs=\(outputCount)"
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
        beatSchedule = nil
        currentAccentPattern = .none
        pausedAt = nil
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
        guard let tick = TickSoundRenderer.render(
            beatAccent: beatAccent,
            sampleRate: sampleRate
        ) else {
            return
        }
        let tickFrameCount = min(tick.frameCount, frameCount - startFrame)
        guard tickFrameCount > 0 else { return }
        for frame in 0..<tickFrameCount {
            samples[startFrame + frame] = tick.samples[frame]
        }
    }
}

private enum AudioPlaybackError: Error {
    case invalidAudioFormat
    case bufferAllocationFailed
}

private extension AudioSessionRoutePolicy {
    var avRouteSharingPolicy: AVAudioSession.RouteSharingPolicy {
        switch self {
        case .systemDefault:
            .default
        case .longFormAudio:
            .longFormAudio
        }
    }
}
#endif
