import Foundation

/// Runs a child process without the two classic ways of hanging forever.
///
/// The previous helper did `waitUntilExit()` and only then read the output pipe.
/// A child that writes more than the pipe buffer (~64 KB) blocks in `write`,
/// the parent blocks in `wait`, and the refresh thread is gone for good. It also
/// attached a stderr pipe it never drained, which fails the same way.
///
/// Here both pipes are drained concurrently, `waitUntilExit` runs after the
/// readers are underway, and a watchdog terminates a child that overstays.
public enum ProcessRunner {
    public struct Result: Sendable {
        public var status: Int32
        public var standardOutput: Data
        public var standardError: Data
        public var timedOut: Bool

        public var outputText: String { String(data: standardOutput, encoding: .utf8) ?? "" }
        public var errorText: String { String(data: standardError, encoding: .utf8) ?? "" }
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = Data()

        func append(_ data: Data) {
            lock.lock(); storage.append(data); lock.unlock()
        }

        var value: Data {
            lock.lock(); defer { lock.unlock() }
            return storage
        }
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false

        func set() { lock.lock(); value = true; lock.unlock() }
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    }

    /// - Parameters:
    ///   - input: written to stdin, which is then closed. Pass nil for no stdin.
    ///   - timeout: the child is terminated, then killed, once this elapses.
    public static func run(_ executable: URL,
                           arguments: [String] = [],
                           input: Data? = nil,
                           timeout: TimeInterval = 15) -> Result? {
        let task = Process()
        task.executableURL = executable
        task.arguments = arguments

        let outPipe = Pipe(), errPipe = Pipe(), inPipe = Pipe()
        task.standardOutput = outPipe
        task.standardError = errPipe
        task.standardInput = inPipe

        do { try task.run() } catch { return nil }

        let outBox = Box(), errBox = Box()
        let group = DispatchGroup()
        for (pipe, box) in [(outPipe, outBox), (errPipe, errBox)] {
            DispatchQueue.global(qos: .utility).async(group: group) {
                // Read to EOF *while* the child still runs. This is the whole point.
                let handle = pipe.fileHandleForReading
                while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
                    box.append(chunk)
                }
            }
        }

        if let input {
            try? inPipe.fileHandleForWriting.write(contentsOf: input)
        }
        try? inPipe.fileHandleForWriting.close()

        let timedOut = Flag()
        let watchdog = DispatchWorkItem {
            guard task.isRunning else { return }
            timedOut.set()
            task.terminate()
            // A child ignoring SIGTERM still must not own this thread.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if task.isRunning { kill(task.processIdentifier, SIGKILL) }
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

        task.waitUntilExit()
        watchdog.cancel()
        group.wait()

        return Result(status: task.terminationStatus,
                      standardOutput: outBox.value,
                      standardError: errBox.value,
                      timedOut: timedOut.isSet)
    }
}
