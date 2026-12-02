import CryptoKit
import Foundation

/// Regression: the workflow's stdin import must decode the export into a file still named `.p12`.
@main
@MainActor
struct SigningImportTest {
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            print("ok  \(message)")
        } else {
            print("FAIL \(message)")
            failures += 1
        }
    }

    static var failures = 0
    static let certificateName = "SpeechCast Release Signing"
    static let temporaryDirectory = FileManager.default.temporaryDirectory
    static let scratch = temporaryDirectory.appendingPathComponent(
        "signing-import-\(UUID().uuidString)", isDirectory: true)
    static var logs = 0
    static var keychains: [URL] = []

    /// A finished command: how it ended and what it wrote.
    struct Run {
        let status: Int32
        let output: String
        let errors: String
    }

    /// A one-day throwaway in the shape `create-signing-certificate.sh` emits.
    struct Identity {
        let export: URL
        let pin: String
    }

    static func main() {
        let failed = exercise()
        print(failed == 0 ? "signing import: passed" : "signing import: FAILED")
        if failed > 0 { exit(1) }
    }

    static func exercise() -> Int {
        defer {
            // Not removeItem: create-keychain also puts it on the search list.
            for keychain in keychains where FileManager.default.fileExists(atPath: keychain.path) {
                _ = try? command("/usr/bin/security", ["delete-keychain", keychain.path])
            }
            try? FileManager.default.removeItem(at: scratch)
        }
        do {
            try setUp()
            let password = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            let pinned = try identity(named: "pinned", password: password)
            let foreign = try identity(named: "foreign", password: password)
            let conf = scratch.appendingPathComponent("Config/signing.conf")
            try "SPEECHCAST_CERTIFICATE_SHA256=\(pinned.pin)\n"
                .write(to: conf, atomically: true, encoding: .utf8)
            let passwordFile = scratch.appendingPathComponent("p12-password.txt")
            try "\(password)\n".write(to: passwordFile, atomically: true, encoding: .utf8)

            let leftBehind = exportsUnderTemporaryDirectory
            let keychain = scratch.appendingPathComponent("stdin.keychain-db")
            let workflow = try importFromStdin(
                Data(contentsOf: pinned.export), password: password, keychain: keychain)
            expect(
                workflow.status == 0
                    && workflow.output.contains("Imported the pinned SpeechCast release certificate"),
                "the workflow's stdin path imports the pinned export")
            expect(
                identities(in: keychain) == [certificateName],
                "it leaves exactly one '\(certificateName)' identity in the keychain")
            expect(
                exportsUnderTemporaryDirectory == leftBehind,
                "it removes the decoded export afterwards")

            let fromFileKeychain = scratch.appendingPathComponent("file.keychain-db")
            keychains.append(fromFileKeychain)
            let fromFile = try command(
                "/bin/bash", [importer.path, pinned.export.path, passwordFile.path, fromFileKeychain.path],
                environment: ["TMPDIR": temporaryDirectory.path])
            expect(fromFile.status == 0, "the maintainer's file path imports the same export")

            let wrongKeychain = scratch.appendingPathComponent("foreign.keychain-db")
            let wrong = try importFromStdin(
                Data(contentsOf: foreign.export), password: password, keychain: wrongKeychain)
            expect(
                wrong.status != 0 && wrong.errors.contains("Refusing to sign with the wrong identity"),
                "an export of another certificate is refused by the pin")

            let garbageKeychain = scratch.appendingPathComponent("garbage.keychain-db")
            let garbage = try importFromStdin(
                Data("not a PKCS#12 export".utf8), password: password, keychain: garbageKeychain)
            let garbageIdentities = identities(in: garbageKeychain)
            expect(
                garbage.status != 0 && garbageIdentities.isEmpty,
                "bytes that are not an export are refused")
        } catch {
            expect(false, "the harness could not run: \(error)")
        }
        return failures
    }

    static let importer = scratch.appendingPathComponent("Scripts/import-signing-certificate.sh")

    static func setUp() throws {
        let fm = FileManager.default
        let script = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Scripts/import-signing-certificate.sh")
        for part in ["Scripts", "Config"] {
            try fm.createDirectory(
                at: scratch.appendingPathComponent(part), withIntermediateDirectories: true)
        }
        try fm.copyItem(at: script, to: importer)
    }

    static func identity(named name: String, password: String) throws -> Identity {
        let directory = scratch.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try """
        [req]
        distinguished_name=dn
        x509_extensions=signing
        prompt=no
        [dn]
        CN=\(certificateName)
        [signing]
        basicConstraints=critical,CA:FALSE
        keyUsage=critical,digitalSignature
        extendedKeyUsage=critical,codeSigning

        """
        .write(to: directory.appendingPathComponent("openssl.cnf"), atomically: true, encoding: .utf8)
        let openssl = "/usr/bin/openssl"
        _ = try command(
            openssl,
            ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1", "-keyout", "key.pem",
             "-out", "cert.pem", "-config", "openssl.cnf"],
            directory: directory)
        _ = try command(
            openssl, ["x509", "-in", "cert.pem", "-outform", "DER", "-out", "cert.der"], directory: directory)
        _ = try command(
            openssl,
            ["pkcs12", "-export", "-inkey", "key.pem", "-in", "cert.pem", "-name", certificateName,
             "-out", "SpeechCast.p12", "-passout", "pass:\(password)"],
            directory: directory)
        let der = try Data(contentsOf: directory.appendingPathComponent("cert.der"))
        let pin = SHA256.hash(data: der).map { String(format: "%02X", $0) }.joined()
        return Identity(export: directory.appendingPathComponent("SpeechCast.p12"), pin: pin)
    }

    /// The workflow's shape: one base64 line on stdin, the password from the environment.
    static func importFromStdin(_ data: Data, password: String, keychain: URL) throws -> Run {
        logs += 1
        let input = scratch.appendingPathComponent("stdin-\(logs).txt")
        try data.base64EncodedString().write(to: input, atomically: true, encoding: .utf8)
        keychains.append(keychain)
        return try command(
            "/bin/bash", [importer.path, "-", "-", keychain.path], stdin: input,
            environment: [
                "SPEECHCAST_SIGNING_P12_PASSWORD": password,
                "TMPDIR": temporaryDirectory.path,
            ])
    }

    /// What the importer leaves under TMPDIR: a decoded export must not outlive the import.
    static var exportsUnderTemporaryDirectory: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: temporaryDirectory.path)) ?? []
        return names.filter { $0.hasPrefix("speechcast-cert") }.sorted()
    }

    /// The code-signing identities a keychain holds, by name.
    static func identities(in keychain: URL) -> [String] {
        let found = try? command("/usr/bin/security", ["find-identity", "-p", "codesigning", keychain.path])
        guard let found else { return [] }
        return found.output.split(separator: "\n").compactMap { line in
            guard let open = line.firstIndex(of: "\""), let close = line.lastIndex(of: "\""), open < close
            else { return nil }
            return String(line[line.index(after: open)..<close])
        }
    }

    /// Stderr goes to a file: a pipe nobody drains until stdout closes would wedge the child.
    static func command(
        _ executable: String, _ arguments: [String], directory: URL? = nil, stdin: URL? = nil,
        environment: [String: String] = [:]
    ) throws -> Run {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }
        if let handle = stdin.flatMap({ FileHandle(forReadingAtPath: $0.path) }) {
            process.standardInput = handle
        } else {
            process.standardInput = FileHandle.nullDevice
        }
        logs += 1
        let log = scratch.appendingPathComponent("stderr-\(logs).txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        if let handle = FileHandle(forWritingAtPath: log.path) { process.standardError = handle }
        let out = Pipe()
        process.standardOutput = out
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let errors = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return Run(
            status: process.terminationStatus,
            output: String(bytes: data, encoding: .utf8) ?? "",
            errors: errors)
    }
}
