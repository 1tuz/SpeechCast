import Foundation

@main
struct SSHConfigTests {
    static func main() throws {
        let parsed = SSHConfigParser.parse("""
            Host alpha beta *.example !blocked
            Host=staging # note
            Host = "work-host"
            Include "config.d/*.conf" extras/*
            Host -invalid valid_name
            """)
        precondition(parsed == [
            .hosts(["alpha", "beta"]), .hosts(["staging"]), .hosts(["work-host"]),
            .includes(["config.d/*.conf", "extras/*"]), .hosts(["valid_name"])
        ])
        precondition(SSHConfigParser.parse("Host \"unterminated").isEmpty)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let directory = home.appendingPathComponent(".ssh/config.d")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let config = home.appendingPathComponent(".ssh/config")
        try Data("Host main\nInclude config.d/*.conf\n".utf8).write(to: config)
        try Data("Host included MAIN *.invalid\nInclude config\n".utf8)
            .write(to: directory.appendingPathComponent("hosts.conf"))
        precondition(SSHConfigReader.hosts(config: config, home: home) == ["main", "included"])
    }
}
