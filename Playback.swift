import AppKit

struct Playback: Sendable, Equatable {
    let url: URL
    let offset: Int64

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
            // NUL-separated descriptor, read-only access, decimal offset and name.
            // A game being played writes to its recording, so skip writable files.
            guard let match = files.firstMatch(of: #/f\d+\x00ar\x00o0t(\d+)\x00n([^\x00]+\.aoe2record)\x00/#),
                let offset = Int64(match.1)
            else { return nil }
            return Playback(url: URL(fileURLWithPath: String(match.2)), offset: offset)
        } catch {
            return nil
        }
    }
}
