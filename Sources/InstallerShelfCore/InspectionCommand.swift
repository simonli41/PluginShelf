import Darwin
import Foundation

/// Reads a bounded amount of stdout. The inspector invokes only system metadata readers.
enum InspectionCommand {
    static func output(_ executable: String, _ arguments: [String], limit: Int,
                       deadline: ContinuousClock.Instant, destination: FileHandle? = nil, cleanup: Bool = false) -> Data? {
        guard ContinuousClock.now < deadline, cleanup || !Task.isCancelled else { return nil }
        let process = Process()
        let pipe = Pipe()
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let fd = pipe.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return nil }
        do { try process.run() } catch { return nil }
        defer {
            if process.isRunning {
                process.terminate()
                if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
            }
            process.waitUntilExit()
        }

        var data = Data()
        var total = 0
        var buffer = [UInt8](repeating: 0, count: 32_768)
        var eof = false
        while ContinuousClock.now < deadline, cleanup || !Task.isCancelled {
            if eof {
                if !process.isRunning { return process.terminationStatus == 0 ? data : nil }
                if ended.wait(timeout: .now() + .milliseconds(5)) == .success {
                    return process.terminationStatus == 0 ? data : nil
                }
                continue
            }
            var watch = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&watch, 1, 30)
            if ready < 0 && errno != EINTR { return nil }
            if ready <= 0 { continue }
            let count = read(fd, &buffer, buffer.count)
            if count == 0 { eof = true }
            else if count > 0 {
                guard count <= limit - total else { return nil }
                total += count
                if let destination {
                    do { try destination.write(contentsOf: buffer.prefix(count)) } catch { return nil }
                } else { data.append(contentsOf: buffer.prefix(count)) }
            } else if errno != EINTR && errno != EAGAIN { return nil }
        }
        return nil
    }
}
