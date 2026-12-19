import Foundation

@main
struct AgentReconnectPolicyTests {
    static func main() {
        let folder = URL(fileURLWithPath: "/Users/adam/Projects/tinycast")
        let docs = AgentMCPServer(id: UUID(), name: "docs-search", command: "/usr/local/bin/docs-search",
                                  arguments: ["--stdio"])
        let renamed = AgentMCPServer(id: UUID(), name: "docs-search", command: "/opt/homebrew/bin/docs-search",
                                     arguments: ["--stdio"])
        let fetch = AgentMCPServer(id: UUID(), name: "fetch", command: "/usr/local/bin/fetch", arguments: [])
        let other = AgentMCPServer(id: UUID(), name: "other", command: "/usr/local/bin/other", arguments: [])
        let peekaboo = AgentMCPServer(id: UUID(), name: "peekaboo",
                                      command: "/opt/homebrew/bin/peekaboo",
                                      arguments: ["mcp", "serve", "--transport", "stdio"])
        let otherBackend = AgentMCPServer(id: UUID(), name: "peekaboo", command: "/usr/local/bin/peekaboo",
                                          arguments: ["mcp"])

        var record = AgentSessionRecord(id: UUID(), harness: "codex", folder: folder, sessionID: "s1")
        // The stored grants carry the backend entry itself, as `adopt` writes them.
        record.servers = [docs, fetch, peekaboo]
        record.computerUseServer = "peekaboo"

        // Every recorded grant still eligible: the offer restates them.
        let full = AgentReconnectPolicy.offer(
            for: record, availableServers: [docs, fetch, renamed],
            availableComputerUse: [peekaboo])
        tryExpect(full == AgentReconnectOffer(servers: [docs, fetch], computerUse: peekaboo),
                  "a full record offers its servers and backend", line: #line)

        let changedArgs = AgentMCPServer(id: peekaboo.id, name: peekaboo.name,
                                         command: peekaboo.command, arguments: ["different"])
        tryExpect(AgentReconnectPolicy.offer(
            for: record, availableServers: [peekaboo], availableComputerUse: [changedArgs]) == nil,
                  "a prior backend is never offered as ordinary or with changed arguments", line: #line)

        // A same-name server whose command moved is NOT offered; the rest are.
        let moved = AgentReconnectPolicy.offer(
            for: record, availableServers: [renamed], availableComputerUse: [peekaboo])
        tryExpect(moved == AgentReconnectOffer(servers: [], computerUse: peekaboo),
                  "a server matched by name but not command is not offered", line: #line)

        // The Computer Use backend only when still available, matched by name.
        let backendGone = AgentReconnectPolicy.offer(
            for: record, availableServers: [docs, fetch], availableComputerUse: [otherBackend])
        tryExpect(backendGone == AgentReconnectOffer(servers: [docs, fetch], computerUse: nil),
                  "an unavailable backend is left out of the offer", line: #line)

        // A same-name different-command backend is not the recorded one either.
        let backendMoved = AgentReconnectPolicy.offer(
            for: record, availableServers: [docs, fetch], availableComputerUse: [])
        tryExpect(backendMoved == AgentReconnectOffer(servers: [docs, fetch], computerUse: nil),
                  "an empty backend list offers no Mac control", line: #line)

        // Nothing granted: no offer even though servers are eligible.
        var plain = record
        plain.servers = nil
        plain.computerUseServer = nil
        tryExpect(AgentReconnectPolicy.offer(
            for: plain, availableServers: [docs, fetch], availableComputerUse: [peekaboo]) == nil,
                  "a record that granted nothing offers nothing", line: #line)

        // Nothing still eligible: no offer.
        tryExpect(AgentReconnectPolicy.offer(
            for: record, availableServers: [], availableComputerUse: []) == nil,
                  "a record with no eligible grants offers nothing", line: #line)

        // Only the backend remains eligible: still an offer, with no plain servers.
        let backendOnly = AgentReconnectPolicy.offer(
            for: record, availableServers: [renamed], availableComputerUse: [peekaboo])
        tryExpect(backendOnly == AgentReconnectOffer(servers: [], computerUse: peekaboo),
                  "a lone eligible backend is still an offer", line: #line)

        // No record: no offer.
        tryExpect(AgentReconnectPolicy.offer(
            for: nil, availableServers: [docs], availableComputerUse: [peekaboo]) == nil,
                  "a missing record offers nothing", line: #line)

        // The offer reads the basis, never the latest run: an empty run still offers.
        var basisOnly = record
        basisOnly.lastRunServers = []
        basisOnly.lastRunComputerUseServer = nil
        tryExpect(AgentReconnectPolicy.offer(
            for: basisOnly, availableServers: [docs, fetch], availableComputerUse: [peekaboo])
                == AgentReconnectOffer(servers: [docs, fetch], computerUse: peekaboo),
                  "the offer is built from the basis, not the latest run", line: #line)

        // The merge appends what a run received and skips name+command duplicates.
        tryExpect(AgentReconnectPolicy.merging([other], into: [docs, fetch]) == [docs, fetch, other],
                  "a new grant is appended to the basis", line: #line)
        tryExpect(AgentReconnectPolicy.merging([docs], into: [docs, fetch]) == [docs, fetch],
                  "a re-received grant does not duplicate the basis", line: #line)
        tryExpect(AgentReconnectPolicy.merging([renamed], into: [docs]) == [docs, renamed],
                  "a same-name different-command grant is a distinct entry", line: #line)
        tryExpect(AgentReconnectPolicy.merging([], into: [docs]) == [docs],
                  "a run without grants leaves the basis as it is", line: #line)

        // A backend named but absent from the stored grants is not evidenced, so never offered.
        var cleared = record
        cleared.servers = [docs, fetch]
        tryExpect(AgentReconnectPolicy.offer(
            for: cleared, availableServers: [docs, fetch], availableComputerUse: [peekaboo])
                == AgentReconnectOffer(servers: [docs, fetch], computerUse: nil),
                  "a backend with no recorded entry is not offered", line: #line)

        print("Agent reconnect policy: passed")
    }

    static func tryExpect(_ condition: Bool, _ message: String, line: UInt) {
        guard condition else { fatalError("Line \(line): \(message)") }
    }
}
