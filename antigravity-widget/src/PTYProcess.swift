import Darwin
import Foundation

final class PTYProcess {
    private var masterFD: Int32 = -1
    private var childPID: pid_t = -1
    private var readSource: DispatchSourceRead?
    private let ioQueue = DispatchQueue(label: "com.antigravity.widget.pty.io", qos: .userInteractive)
    private let writeQueue = DispatchQueue(label: "com.antigravity.widget.pty.write", qos: .userInteractive)

    private var pendingBuffer = Data()
    private var flushScheduled = false
    private var isStopping = false

    var onOutput: ((Data) -> Void)?
    var onExit: ((Int32) -> Void)?

    var isRunning: Bool {
        childPID > 0 && masterFD >= 0 && !isStopping
    }

    deinit {
        terminate()
    }

    func start(
        cols: Int,
        rows: Int,
        continueConversation: Bool,
        attachExisting: Bool = false,
        workingDirectory: String = NSHomeDirectory()
    ) {
        terminate()
        isStopping = false

        let safeCols = max(cols, 40)
        let safeRows = max(rows, 24)

        var ws = winsize(
            ws_row: UInt16(safeRows),
            ws_col: UInt16(safeCols),
            ws_xpixel: 0,
            ws_ypixel: 0
        )

        var fd: Int32 = -1
        let pid = forkpty(&fd, nil, nil, &ws)

        if pid < 0 {
            let msg = "\r\n[Failed to create PTY (errno=\(errno))]\r\n"
            onOutput?(Data(msg.utf8))
            return
        }

        if pid == 0 {
            chdir(workingDirectory)

            setenv("TERM", "xterm-256color", 1)
            setenv("COLORTERM", "truecolor", 1)
            setenv("LANG", "en_US.UTF-8", 1)
            setenv("LC_ALL", "en_US.UTF-8", 1)
            setenv("COLUMNS", "\(safeCols)", 1)
            setenv("LINES", "\(safeRows)", 1)
            setenv("ANTIGRAVITY_WIDGET", "1", 1)
            setenv("HOME", NSHomeDirectory(), 1)

            let defaultPath = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:\(NSHomeDirectory())/.npm-global/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            setenv("PATH", defaultPath, 1)

            let launcher = "\(NSHomeDirectory())/.local/bin/agy-widget-chat.sh"
            var flags = ""
            if continueConversation { flags += " --continue" }
            if attachExisting { flags += " --attach-existing" }
            let shellCommand = "exec '\(launcher)'\(flags)"

            let args = ["/bin/zsh", "-l", "-c", shellCommand]
            var cArgs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
            cArgs.append(nil)

            execv("/bin/zsh", &cArgs)
            _exit(127)
        }

        masterFD = fd
        childPID = pid

        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: ioQueue)
        source.setEventHandler { [weak self] in
            self?.handleReadable()
        }
        source.setCancelHandler { [weak self] in
            guard let self = self else { return }
            if self.masterFD >= 0 {
                close(self.masterFD)
                self.masterFD = -1
            }
        }
        readSource = source
        source.resume()
    }

    private func handleReadable() {
        guard masterFD >= 0 else { return }
        var buf = [UInt8](repeating: 0, count: 16384)

        while true {
            let n = read(masterFD, &buf, buf.count)
            if n > 0 {
                pendingBuffer.append(buf, count: n)
                if pendingBuffer.count >= 32768 {
                    flushPendingBuffer()
                } else if !flushScheduled {
                    flushScheduled = true
                    ioQueue.asyncAfter(deadline: .now() + .milliseconds(16)) { [weak self] in
                        self?.flushPendingBuffer()
                    }
                }
            } else if n == 0 {
                flushPendingBuffer()
                handleChildEOF()
                break
            } else {
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    break
                }
                flushPendingBuffer()
                handleChildEOF()
                break
            }
        }
    }

    private func flushPendingBuffer() {
        flushScheduled = false
        guard !pendingBuffer.isEmpty else { return }
        let chunk = pendingBuffer
        pendingBuffer.removeAll(keepingCapacity: true)
        DispatchQueue.main.async { [weak self] in
            self?.onOutput?(chunk)
        }
    }

    private func handleChildEOF() {
        guard !isStopping else { return }
        isStopping = true

        let pid = childPID
        childPID = -1

        readSource?.cancel()
        readSource = nil

        var status: Int32 = 0
        if pid > 0 {
            _ = waitpid(pid, &status, 0)
        }

        let exitCode: Int32
        if (status & 0x7f) == 0 {
            exitCode = (status >> 8) & 0xff
        } else {
            exitCode = -1
        }

        DispatchQueue.main.async { [weak self] in
            self?.onExit?(exitCode)
        }
    }

    func write(_ data: Data) {
        guard masterFD >= 0, !data.isEmpty else { return }
        let fd = masterFD
        writeQueue.async {
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                var offset = 0
                let total = data.count
                while offset < total {
                    let written = Darwin.write(fd, base.advanced(by: offset), total - offset)
                    if written > 0 {
                        offset += written
                    } else if written < 0 && (errno == EAGAIN || errno == EINTR) {
                        usleep(1000)
                    } else {
                        break
                    }
                }
            }
        }
    }

    func write(_ string: String) {
        write(Data(string.utf8))
    }

    func resize(cols: Int, rows: Int) {
        guard masterFD >= 0, cols > 0, rows > 0 else { return }
        var ws = winsize(
            ws_row: UInt16(rows),
            ws_col: UInt16(cols),
            ws_xpixel: 0,
            ws_ypixel: 0
        )
        _ = ioctl(masterFD, TIOCSWINSZ, &ws)
    }

    func terminate() {
        isStopping = true
        let pid = childPID
        childPID = -1

        if let src = readSource {
            src.cancel()
            readSource = nil
        } else if masterFD >= 0 {
            close(masterFD)
            masterFD = -1
        }

        if pid > 0 {
            _ = kill(-pid, SIGHUP)
            _ = kill(pid, SIGHUP)
            usleep(20_000)
            var status: Int32 = 0
            if waitpid(pid, &status, WNOHANG) == 0 {
                _ = kill(-pid, SIGTERM)
                _ = kill(pid, SIGTERM)
            }
        }
    }
}
