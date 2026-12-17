import Darwin
import Foundation

struct LocalPortProcessIdentity: Equatable, Sendable {
    let uid: uid_t
    let startedSeconds: UInt64
    let startedMicroseconds: UInt64

    static func read(_ pid: pid_t) -> Self? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Self(uid: info.pbi_uid, startedSeconds: info.pbi_start_tvsec,
                    startedMicroseconds: info.pbi_start_tvusec)
    }
}

struct LocalPortEntry: Identifiable, Sendable {
    let port: LocalPort
    let identity: LocalPortProcessIdentity?
    var id: String { port.id }
}

enum LocalPortsProbe {
    static func snapshot() -> [LocalPortEntry]? {
        let result = KubernetesCommandRunner.run(
            executable: "/usr/sbin/lsof", arguments: ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"])
        guard case .success(let data) = result, let output = String(data: data, encoding: .utf8) else {
            return nil
        }
        return LocalPortsParser.parse(output).map {
            LocalPortEntry(port: $0, identity: LocalPortProcessIdentity.read($0.processID))
        }
    }

    static func terminate(_ entry: LocalPortEntry) -> Bool {
        let pid = entry.port.processID
        guard pid > 1, pid != getpid(), let identity = entry.identity,
            identity.uid == geteuid(), identity == LocalPortProcessIdentity.read(pid)
        else { return false }
        return kill(pid, SIGTERM) == 0
    }
}
