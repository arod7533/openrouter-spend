import SwiftUI
import AppKit
import Darwin

// MARK: - Entry point

@main
struct OpenRouterSpendApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        let args = CommandLine.arguments
        if args.contains("--set-key") {
            exit(runSetKey() ? 0 : 1)
        }
        if args.contains("--once") {
            exit(runOnce() ? 0 : 1)
        }
        SingleInstance.acquireOrExit()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
        } label: {
            MenuBarLabelView()
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Store.shared.start()
    }
}

// MARK: - Single instance

enum SingleInstance {
    private static var fileDescriptor: Int32 = -1

    static func acquireOrExit() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let dir = base.appendingPathComponent("com.tonyrodriguez.openrouter-spend", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lockPath = dir.appendingPathComponent("app.lock").path

        let fd = open(lockPath, O_RDWR | O_CREAT, 0o644)
        if fd < 0 {
            return
        }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            exit(0)
        }
        fileDescriptor = fd
    }
}

// MARK: - CLI: --set-key

func runSetKey() -> Bool {
    guard let line = readSecretLine() else {
        FileHandle.standardError.write(Data("Could not read the key from stdin.\n".utf8))
        return false
    }
    let key = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else {
        FileHandle.standardError.write(Data("The key is empty.\n".utf8))
        return false
    }
    guard Keychain.save(key) else {
        FileHandle.standardError.write(Data("Could not save the key to the Keychain.\n".utf8))
        return false
    }
    print("OpenRouter key stored in the login Keychain.")
    print("Service: \(Keychain.service)  Account: \(Keychain.account)")
    return true
}

func readSecretLine() -> String? {
    var original = termios()
    let tty = tcgetattr(STDIN_FILENO, &original) == 0
    if tty {
        var noEcho = original
        noEcho.c_lflag &= ~UInt(ECHO)
        tcsetattr(STDIN_FILENO, TCSANOW, &noEcho)
    }
    defer {
        if tty {
            tcsetattr(STDIN_FILENO, TCSANOW, &original)
        }
    }

    var bytes: [UInt8] = []
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    defer { buffer.deallocate() }
    while true {
        let n = read(STDIN_FILENO, buffer, 1)
        if n <= 0 { break }
        let ch = buffer[0]
        if ch == UInt8(ascii: "\n") || ch == UInt8(ascii: "\r") { break }
        bytes.append(ch)
    }
    guard !bytes.isEmpty else { return nil }
    return String(decoding: bytes, as: UTF8.self)
}

// MARK: - CLI: --once

final class OnceResult: @unchecked Sendable {
    var snapshot: Snapshot?
    var error: Error?
}

func runOnce() -> Bool {
    guard let key = Keychain.read() else {
        FileHandle.standardError.write(Data("No OpenRouter key stored. Run with --set-key to add one.\n".utf8))
        return false
    }
    let client = OpenRouterClient()
    let result = OnceResult()
    let semaphore = DispatchSemaphore(value: 0)
    Task.detached {
        do {
            result.snapshot = try await client.fetchUsage(key: key)
        } catch {
            result.error = error
        }
        semaphore.signal()
    }
    semaphore.wait()

    if let error = result.error {
        FileHandle.standardError.write(Data("Fetch failed: \(describe(error))\n".utf8))
        return false
    }
    guard let snap = result.snapshot else {
        FileHandle.standardError.write(Data("Fetch failed: no data returned.\n".utf8))
        return false
    }

    print("OpenRouter spend — this month (UTC)")
    print("  Total:              $\(Store.format(snap.month))")
    print("  Scope:              \(snap.scope == .allKeys ? "all keys" : "this key only")")
    print("  Today:              $\(Store.format(snap.today))")
    print("  This week:          $\(Store.format(snap.week))")
    print("  All time:           $\(Store.format(snap.allTime))")
    if let credits = snap.creditsRemaining {
        print("  Credits remaining:  $\(Store.format(credits))")
    }
    return true
}

func describe(_ error: Error) -> String {
    if let clientError = error as? ClientError {
        switch clientError {
        case .noKey:
            return "no key stored"
        case .http(let status, let message):
            if let message { return "HTTP \(status): \(message)" }
            return "HTTP \(status)"
        case .network(let reason):
            return "network error: \(reason)"
        case .decoding(let what):
            return "could not parse \(what) response"
        }
    }
    return String(describing: error)
}