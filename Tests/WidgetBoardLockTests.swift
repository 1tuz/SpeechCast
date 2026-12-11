import Foundation

@main
struct WidgetBoardLockTests {
    static func main() throws {
        if CommandLine.arguments.count == 3 {
            try worker(URL(fileURLWithPath: CommandLine.arguments[1]), field: CommandLine.arguments[2])
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let boardURL = directory.appendingPathComponent("board.json")
        try JSONEncoder().encode(WidgetBoard.standard).write(to: boardURL, options: .atomic)
        let workers = try ["scroll", "profile"].map { field -> Process in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            process.arguments = [boardURL.path, field]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            return process
        }
        for process in workers {
            process.waitUntilExit()
            precondition(process.terminationStatus == 0)
        }
        let board = try JSONDecoder().decode(WidgetBoard.self, from: Data(contentsOf: boardURL))
        precondition(board.scrollOffset == 100)
        precondition(board.slots[0].settings.focusMinutes == 125)
        print("Concurrent board updates: passed")
    }

    private static func worker(_ boardURL: URL, field: String) throws {
        for _ in 0..<100 {
            guard let lock = WidgetBoardFileLock.acquire(for: boardURL) else { preconditionFailure("lock failed") }
            defer { WidgetBoardFileLock.release(lock) }
            var board = try JSONDecoder().decode(WidgetBoard.self, from: Data(contentsOf: boardURL))
            if field == "scroll" { board.scrollOffset += 1 }
            else { board.slots[0].settings.focusMinutes += 1 }
            try JSONEncoder().encode(board).write(to: boardURL, options: .atomic)
        }
    }
}
