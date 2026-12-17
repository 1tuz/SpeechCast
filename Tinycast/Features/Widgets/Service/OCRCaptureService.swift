import Foundation

nonisolated enum OCRCaptureService {
    enum Failure: Error { case captureFailed }
    private static let queue = DispatchQueue(label: "com.tinycast.ocr-capture", qos: .userInitiated)

    static func captureText() async throws -> String? {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = directory.appendingPathComponent("capture.png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-s", "-x", "-t", "png", image.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try Task.checkCancellation()
        let exit = try process.runObservingExit()
        if Task.isCancelled, process.isRunning { process.terminate() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    exit.wait()
                    continuation.resume()
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: image.path) else {
            if process.terminationStatus != 0 { throw Failure.captureFailed }
            return nil
        }
        guard process.terminationStatus == 0 else { throw Failure.captureFailed }
        return try await ClipboardTextWorker.extract(
            at: image, isPDF: false, executable: ClipboardTextWorker.executable)
    }
}
