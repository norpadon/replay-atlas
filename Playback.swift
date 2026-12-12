import AppKit

enum Playback: Sendable, Equatable {
    case replay(URL, offset: Int64)
    case recording(URL, offset: Int64)

    static func current() -> Playback? {
        let game = NSRunningApplication.runningApplications(withBundleIdentifier: "com.feralinteractive.ageofempires2")
        guard let pid = game.first?.processIdentifier else { return nil }

        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nPo", "-o0", "-p", String(pid), "-a", "-d", "^txt,^cwd", "-F0faon"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let files = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return descriptor(in: files)
        } catch {
            return nil
        }
    }

    static func descriptor(in files: String) -> Playback? {
        // lsof's NUL-separated access, offset and filename fields. Feral opens
        // saved games read-only and a growing multiplayer recording read/write.
        for file in files.matches(of: #/f\d+\x00a([ru])\x00o0t(\d+)\x00n([^\x00]+\.aoe2record)\x00/#) {
            guard let offset = Int64(file.2) else { continue }
            let url = URL(fileURLWithPath: String(file.3))
            if file.1 == "r" { return .replay(url, offset: offset) }
            if url.lastPathComponent.hasPrefix("MP Replay ") { return .recording(url, offset: offset) }
        }
        return nil
    }
}
