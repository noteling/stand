import Foundation

/// Speech can arrive several seconds ahead of the speakers. Keep only an amplitude envelope,
/// scheduled behind earlier audio, so the face follows what is playing rather than generation.
/// All times are from one monotonic clock supplied by the caller (and replaceable in tests).
public final class AvatarAudioTimeline: @unchecked Sendable {
    private struct Segment {
        let start: Double
        let end: Double
        let levels: [Double]
    }

    private let lock = NSLock()
    private let sampleRate: Double
    private let bucketFrames: Int
    private var segments: [Segment] = []
    private var queuedUntil: Double?

    public init(sampleRate: Double = 24_000) {
        precondition(sampleRate.isFinite && sampleRate >= 1000 && sampleRate <= 192_000)
        self.sampleRate = sampleRate
        self.bucketFrames = max(1, Int(sampleRate * 0.020))
    }

    /// Mono signed Int16 little-endian PCM. A trailing incomplete sample is ignored.
    /// Envelope storage is two orders of magnitude smaller than keeping the PCM itself.
    public func enqueue(_ pcm: Data, at now: Double) {
        guard now.isFinite, pcm.count >= 2 else { return }
        // Serialize envelope creation with flush too: an interruption must never clear
        // the queue and then have an older, still-computing callback restore stale speech.
        lock.lock()
        defer { lock.unlock() }
        let frames = pcm.count / 2
        var levels = [Double]()
        levels.reserveCapacity((frames + bucketFrames - 1) / bucketFrames)
        pcm.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for offset in stride(from: 0, to: frames, by: bucketFrames) {
                let count = min(bucketFrames, frames - offset)
                var energy = 0.0
                for frame in offset..<(offset + count) {
                    let sample = Double(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: frame * 2, as: Int16.self))) / 32768
                    energy += sample * sample
                }
                let rms = sqrt(energy / Double(count))
                levels.append(rms < 0.004 ? 0 : min(1, sqrt(rms) * 1.8))
            }
        }
        segments.removeAll { $0.end <= now }
        let start = max(now, queuedUntil ?? now)
        let end = start + Double(frames) / sampleRate
        segments.append(Segment(start: start, end: end, levels: levels))
        queuedUntil = end
    }

    public func mouthLevel(at now: Double) -> Double {
        guard now.isFinite else { return 0 }
        return lock.withLock {
            // This is a playback query, so expired envelopes no longer need to live in memory.
            segments.removeAll { $0.end <= now }
            guard let segment = segments.first(where: { $0.start <= now && now < $0.end }) else { return 0 }
            let index = min(segment.levels.count - 1, Int((now - segment.start) * sampleRate) / bucketFrames)
            return segment.levels[max(0, index)]
        }
    }

    /// Called on hush, interruption, failed start and close, alongside the audio player's flush.
    public func flush() {
        lock.withLock { segments.removeAll(); queuedUntil = nil }
    }
}
