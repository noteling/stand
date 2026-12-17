import Foundation
import StandCore

/// App-lifetime, single owner. One small JSON request through write EOF,
/// one fixed status line. Never wait for the peer on the UI thread.
final class SessionListener {
    private let source: DispatchSourceRead

    init?(directory: URL, handle: @escaping @MainActor (SessionRequest) -> String) {
        let path = directory.appendingPathComponent("control.sock").path
        var address = sockaddr_un()
        let bytes = Array(path.utf8) + [UInt8(0)]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }

        var info = stat()
        guard mkdir(directory.path, 0o700) == 0 || errno == EEXIST,
              lstat(directory.path, &info) == 0, info.st_uid == geteuid(),
              info.st_mode == S_IFDIR | 0o700 else { return nil }
        let lock = open(directory.appendingPathComponent("lock").path,
                        O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_EXLOCK | O_NONBLOCK, 0o600)
        guard lock >= 0 else { return nil }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var installed = false
        defer {
            if !installed {
                if fd >= 0 { close(fd) }
                close(lock)
            }
        }
        guard fd >= 0, fcntl(fd, F_SETFD, FD_CLOEXEC) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return nil }
        if lstat(path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFSOCK, unlink(path) == 0 else { return nil }
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t($0.pointee.sa_len)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 4) == 0 else { return nil }
        let queue = DispatchQueue(label: "stand.session")
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setCancelHandler { close(fd); unlink(path); close(lock) }
        source.setEventHandler {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            defer { close(client) }
            var on: Int32 = 1
            guard fcntl(client, F_SETFD, FD_CLOEXEC) == 0,
                  setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, 4) == 0 else { return }
            let result: String
            if let request = Self.readRequest(client) {
                result = DispatchQueue.main.sync { handle(request) }
            } else {
                result = "invalid"
            }
            if result != "accepted" { NSLog("Stand session refused: %@", result) }
            let reply = result + "\n"
            _ = reply.withCString { send(client, $0, reply.utf8.count, MSG_DONTWAIT) }
        }
        installed = true
        source.resume()
    }

    deinit { source.cancel() }

    private static func readRequest(_ fd: Int32) -> SessionRequest? {
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while data.count <= 4096 {
            let left = Int32((deadline - ProcessInfo.processInfo.systemUptime) * 1000)
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard left > 0, poll(&descriptor, 1, left) > 0 else { return nil }
            let count = recv(fd, &buffer, 1024, MSG_DONTWAIT)
            if count == 0 { return SessionRequest(data) }
            if count < 0 { return nil }
            data.append(contentsOf: buffer.prefix(count))
        }
        return nil
    }
}
