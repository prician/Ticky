#if os(watchOS)
import AVFAudio
import Foundation
import TickyCore

@MainActor
public final class WatchAudioPlaybackService: AudioPlaybackService {
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var isPlaying = false

    public init() {}

    public func start(bpm: BPM) throws {
        guard !isPlaying else { return }

        let session = AVAudioSession.sharedInstance()
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()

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

            self.engine = engine
            self.player = player
            isPlaying = true
        } catch {
            player.stop()
            engine.stop()
            try? session.setActive(false)
            throw error
        }
    }

    public func pause() throws {
        guard isPlaying else { return }
        player?.pause()
    }

    public func resume() throws {
        guard isPlaying, let player else { return }
        if !player.isPlaying {
            player.play()
        }
    }

    public func stop() throws {
        guard isPlaying else { return }

        player?.stop()
        engine?.stop()
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )

        player = nil
        engine = nil
        isPlaying = false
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

        // One loop contains exactly one sample-positioned beat. Looping this
        // buffer advances the next beat by BPM.secondsPerBeat without a clock.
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
    case invalidAudioFormat
    case bufferAllocationFailed
}
#endif
