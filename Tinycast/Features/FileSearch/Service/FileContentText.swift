import Darwin
import Foundation

enum FileContentText {
    static let maximumFileBytes: Int64 = 32_000_000
    static let maximumTextBytes = 1_048_576

    static func fingerprint(_ path: String) -> FileContentFingerprint? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        guard String(cString: resolved) == path else { return nil }
        var attributes = stat()
        guard lstat(path, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
            attributes.st_flags & UInt32(SF_DATALESS) == 0, attributes.st_size >= 0,
            attributes.st_size <= maximumFileBytes else { return nil }
        return FileContentFingerprint(
            modified: Int64(attributes.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(attributes.st_mtimespec.tv_nsec),
            changed: Int64(attributes.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(attributes.st_ctimespec.tv_nsec),
            size: attributes.st_size, device: Int64(attributes.st_dev), inode: Int64(bitPattern: attributes.st_ino))
    }

    static func read(_ url: URL) -> String? {
        let policy = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES
        let previous = getiopolicy_np(policy, IOPOL_SCOPE_THREAD)
        guard setiopolicy_np(policy, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0 else {
            return nil
        }
        defer { if previous >= 0 { setiopolicy_np(policy, IOPOL_SCOPE_THREAD, previous) } }
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var attributes = stat()
        guard fstat(descriptor, &attributes) == 0, attributes.st_mode & S_IFMT == S_IFREG,
            attributes.st_flags & UInt32(SF_DATALESS) == 0, attributes.st_size >= 0,
            attributes.st_size <= maximumFileBytes else { return nil }
        var data = Data(count: min(maximumTextBytes, Int(attributes.st_size)))
        let length = data.withUnsafeMutableBytes { bytes -> Int in
            guard let base = bytes.baseAddress else { return 0 }
            var count = 0
            while count < bytes.count {
                let result = Darwin.read(descriptor, base.advanced(by: count), bytes.count - count)
                if result > 0 {
                    count += result
                } else if result < 0 && errno == EINTR {
                    continue
                } else if result < 0 {
                    return -1
                } else {
                    break
                }
            }
            return count
        }
        guard length > 0 else { return nil }
        data.count = length
        if data.starts(with: [0xff, 0xfe]) { return String(data: data.dropFirst(2), encoding: .utf16LittleEndian) }
        if data.starts(with: [0xfe, 0xff]) { return String(data: data.dropFirst(2), encoding: .utf16BigEndian) }
        guard !data.contains(0) else { return nil }
        for removed in 0...min(3, data.count) {
            if let text = String(data: data.dropLast(removed), encoding: .utf8) { return text }
        }
        return nil
    }
}
