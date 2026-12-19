import Foundation

@main
struct LiveBargeInTests {
    static func main() {
        var detector = LiveBargeInDetector()
        for _ in 0..<20 {
            expect(!detector.observe(samples(0, count: 3_200), speaking: true, sensitivity: 0.5))
        }
        detector = LiveBargeInDetector()
        expect(!detector.observe(samples(0.5, count: 3_200), speaking: true, sensitivity: 0.5))
        expect(!detector.observe(samples(0.5, count: 3_200), speaking: true, sensitivity: 0.5))
        expect(detector.observe(samples(0.5, count: 3_200), speaking: true, sensitivity: 0.5))
        detector = LiveBargeInDetector()
        expect(!detector.observe(samples(0.5, count: 3_200), speaking: true, sensitivity: 0.5))
        expect(!detector.observe(samples(0, count: 3_200), speaking: true, sensitivity: 0.5))
        expect(!detector.observe(samples(0.5, count: 3_200), speaking: true, sensitivity: 0.5))
        expect(!detector.observe(samples(0.5, count: 3_200), speaking: true, sensitivity: 0.5))
        expect(detector.observe(samples(0.5, count: 3_200), speaking: true, sensitivity: 0.5))
        detector = LiveBargeInDetector()
        for _ in 0..<10 {
            expect(!detector.observe(samples(0.5, count: 3_200), speaking: false, sensitivity: 0.5))
        }
        print("LiveBargeIn: passed")
    }

    private static func samples(_ amplitude: Float, count: Int) -> Data {
        var data = Data()
        data.reserveCapacity(count * MemoryLayout<Float>.size)
        for _ in 0..<count {
            withUnsafeBytes(of: amplitude.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    private static func expect(_ condition: @autoclosure () -> Bool, line: Int = #line) {
        guard condition() else { fatalError("LiveBargeInTests failed at line \(line)") }
    }
}
