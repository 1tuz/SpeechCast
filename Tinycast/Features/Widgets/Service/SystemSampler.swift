import Darwin
import Foundation
import IOKit.ps

struct CPUTicks: Sendable, Equatable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32
}

enum SystemSampler {
    static func swap() -> Double? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0, usage.xsu_total > 0 else { return nil }
        return Double(usage.xsu_used) / Double(usage.xsu_total)
    }

    static func battery() -> Double? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let current = description[kIOPSCurrentCapacityKey] as? Double,
                  let maximum = description[kIOPSMaxCapacityKey] as? Double, maximum > 0 else { continue }
            return current / maximum
        }
        return nil
    }

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics(host, HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return CPUTicks(
            user: info.cpu_ticks.0, system: info.cpu_ticks.1,
            idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
    }

    static func cpuFraction(from previous: CPUTicks, to next: CPUTicks) -> Double {
        let user = Double(next.user &- previous.user)
        let system = Double(next.system &- previous.system)
        let nice = Double(next.nice &- previous.nice)
        let idle = Double(next.idle &- previous.idle)
        let total = user + system + nice + idle
        guard total > 0 else { return 0 }
        return min(1, max(0, (user + system + nice) / total))
    }

    static func memory() -> (used: Double, total: Double) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(host, HOST_VM_INFO64, rebound, &count)
            }
        }
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = Double(sysconf(_SC_PAGESIZE))
        let app = stats.internal_page_count - min(stats.purgeable_count, stats.internal_page_count)
        let used = (Double(app) + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        return (min(used, total), total)
    }
}

struct NetworkCounters: Sendable {
    struct Link: Sendable {
        let received: UInt64
        let sent: UInt64
    }

    let time: Double
    let links: [UInt16: Link]

    func rates(since previous: Self) -> (down: Double, up: Double)? {
        let elapsed = time - previous.time
        guard elapsed > 0, elapsed < 10 else { return nil }
        var down = 0.0
        var up = 0.0
        var measured = false
        for (id, link) in links {
            guard let old = previous.links[id], link.received >= old.received, link.sent >= old.sent else {
                continue
            }
            measured = true
            down += Double(link.received - old.received)
            up += Double(link.sent - old.sent)
        }
        return measured ? (down / elapsed, up / elapsed) : nil
    }
}

extension SystemSampler {
    static func network() -> NetworkCounters? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &bytes, &length, nil, 0) == 0 else { return nil }
        let links: [UInt16: NetworkCounters.Link]? = bytes.withUnsafeBytes { buffer in
            var result: [UInt16: NetworkCounters.Link] = [:]
            let header = MemoryLayout<if_msghdr2>.size
            var offset = 0
            while offset + header <= length {
                let message = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                let size = Int(message.ifm_msglen)
                guard size > 0, offset + size <= length else { return nil }
                defer { offset += size }
                guard Int32(message.ifm_type) == RTM_IFINFO2, size >= header + MemoryLayout<sockaddr_dl>.size
                else { continue }
                let address = buffer.loadUnaligned(fromByteOffset: offset + header, as: sockaddr_dl.self)
                guard Int32(address.sdl_family) == AF_LINK, address.sdl_nlen >= 2,
                    address.sdl_data.0 == 101, address.sdl_data.1 == 110 else { continue }
                result[message.ifm_index] = .init(
                    received: message.ifm_data.ifi_ibytes, sent: message.ifm_data.ifi_obytes)
            }
            return result
        }
        return links.map { NetworkCounters(time: ProcessInfo.processInfo.systemUptime, links: $0) }
    }
}
