import Foundation

@main
struct LocalPortsTests {
    static func main() {
        let rows = LocalPortsParser.parse("""
            p42
            cserver
            f4
            n*:8080
            f5
            n*:8080
            p99
            cother
            f7
            n[::1]:3000
            n*:bad
            """)
        precondition(rows.count == 2)
        precondition(rows[0].processID == 99 && rows[0].port == 3000)
        precondition(rows[0].browserURL?.host == "[::1]" || rows[0].browserURL?.host == "::1")
        precondition(rows[1].browserURL?.absoluteString == "http://localhost:8080")
        precondition(LocalPortsParser.parse("p0\ncserver\nn*:1234\n").isEmpty)
    }
}
