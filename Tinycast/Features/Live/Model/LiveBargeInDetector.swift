import Foundation

struct LiveBargeInDetector {
    private var noise: Float = 0.005
    private var voicedFrames = 0

    mutating func reset() { voicedFrames = 0 }

    mutating func observe(_ data: Data, speaking: Bool, sensitivity: Float) -> Bool {
        let count = data.count / MemoryLayout<Float>.size
        guard count > 0 else { return false }
        let energy: Float = data.withUnsafeBytes { bytes in
            var sum: Float = 0
            for index in 0..<count {
                let sample = bytes.loadUnaligned(fromByteOffset: index * 4, as: Float.self)
                if sample.isFinite { sum += min(sample * sample, 1) }
            }
            return sqrt(sum / Float(count))
        }
        if !speaking {
            if energy < max(0.025, noise * 2) { noise = noise * 0.98 + energy * 0.02 }
            reset()
            return false
        }
        let threshold = max(0.035 - sensitivity * 0.015, noise * 3)
        voicedFrames = energy >= threshold ? voicedFrames + count : 0
        return voicedFrames >= 7_200
    }
}
