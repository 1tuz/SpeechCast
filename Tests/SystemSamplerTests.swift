import Foundation

@main
struct SystemSamplerTests {
    static func main() {
        let old = NetworkCounters(time: 10, links: [
            1: .init(received: 100, sent: 200), 2: .init(received: 900, sent: 900),
        ])
        let current = NetworkCounters(time: 12, links: [
            1: .init(received: 300, sent: 300), 2: .init(received: 10, sent: 10),
            3: .init(received: 500, sent: 500),
        ])
        let rates = current.rates(since: old)
        precondition(rates?.down == 100 && rates?.up == 50)
        precondition(old.rates(since: current) == nil)
        let stale = NetworkCounters(time: 25, links: current.links)
        precondition(stale.rates(since: current) == nil)
        let oldTicks = CPUTicks(user: UInt32.max - 1, system: 0, idle: 0, nice: 0)
        let newTicks = CPUTicks(user: 1, system: 0, idle: 3, nice: 0)
        precondition(SystemSampler.cpuFraction(from: oldTicks, to: newTicks) == 0.5)
    }
}
