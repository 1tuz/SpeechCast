import Foundation

/// What a stored session may reconnect to: the recorded grants that are still eligible today.
struct AgentReconnectOffer: Equatable {
    var servers: [AgentMCPServer]
    var computerUse: AgentMCPServer?
}

/// One rule for the Resume choice: nothing is re-granted that the session no longer qualifies for.
enum AgentReconnectPolicy {
    /// Nil when the record granted nothing or none of it is still eligible; otherwise the recorded
    /// servers still present, matched by name AND command, and the Computer Use server when available.
    static func offer(
        for record: AgentSessionRecord?, availableServers: [AgentMCPServer],
        availableComputerUse: [AgentMCPServer]
    ) -> AgentReconnectOffer? {
        guard let record else { return nil }
        let granted = record.servers ?? []
        let servers = granted.compactMap { server in
            availableServers.first { $0.name == server.name && $0.command == server.command }
        }
        // The record stores the backend by name; its full entry lives in the recorded grants.
        let computerUse = record.computerUseServer.flatMap { name in
            granted.first { $0.name == name }
        }.flatMap { recorded in
            availableComputerUse.first { $0.name == recorded.name && $0.command == recorded.command }
        }
        guard !servers.isEmpty || computerUse != nil else { return nil }
        return AgentReconnectOffer(servers: servers, computerUse: computerUse)
    }

    /// The offer basis only grows: a run's grants merge into everything the task has ever been
    /// granted, matched by name and command, so one tool-less run never withdraws the offer.
    static func merging(_ received: [AgentMCPServer], into basis: [AgentMCPServer]) -> [AgentMCPServer] {
        basis + received.filter { server in
            !basis.contains { $0.name == server.name && $0.command == server.command }
        }
    }
}
