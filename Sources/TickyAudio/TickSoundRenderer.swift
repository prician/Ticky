import Foundation
import TickyCore

public struct RenderedTick: Equatable, Sendable {
    public let samples: [Float]

    public var frameCount: Int { samples.count }
    public var peak: Float {
        samples.map(abs).max() ?? 0
    }

    public init(samples: [Float]) {
        self.samples = samples
    }
}

public enum TickSoundRenderer {
    public static func render(
        beatAccent: BeatAccent,
        sampleRate: Double
    ) -> RenderedTick? {
        guard sampleRate > 0 else { return nil }

        let frequency: Double
        let amplitude: Double
        let duration: Double
        let decay: Double
        let harmonicLevel: Double
        switch beatAccent {
        case .heavy:
            frequency = 1_336
            amplitude = 0.42
            duration = 0.040
            decay = 0.0075
            harmonicLevel = 0.12
        case .light:
            frequency = 1_917
            amplitude = 0.24
            duration = 0.0136
            decay = 0.0065
            harmonicLevel = 0
        case .regular:
            frequency = 1_650
            amplitude = 0.30
            duration = 0.018
            decay = 0.0065
            harmonicLevel = 0.06
        }

        let frameCount = max(1, Int((sampleRate * duration).rounded()))
        let fadeOutFrames = min(
            frameCount,
            max(1, Int((sampleRate * 0.0015).rounded()))
        )
        let fadeOutStartFrame = frameCount - fadeOutFrames
        var samples = [Float](repeating: 0, count: frameCount)
        for frame in 0..<frameCount {
            let time = Double(frame) / sampleRate
            let attack = min(1, time / 0.0015)
            var envelope = attack * exp(-time / decay)
            if frame >= fadeOutStartFrame {
                let progress = fadeOutFrames > 1
                    ? Double(frame - fadeOutStartFrame) / Double(fadeOutFrames - 1)
                    : 1
                envelope *= 0.5 * (1 + cos(.pi * progress))
            }
            let phase = 2 * Double.pi * frequency * time
            let wave = sin(phase) + harmonicLevel * sin(phase * 2)
            samples[frame] = Float(amplitude * wave * envelope)
        }
        return RenderedTick(samples: samples)
    }
}
