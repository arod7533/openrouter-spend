import Foundation
import Combine
import AppKit

enum RefreshTrigger {
    case timer
    case menuOpen
    case wake
    case manual
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var menuBarLabel: String = "OR --"
    @Published var isStale: Bool = false
    @Published var authError: Bool = false
    @Published var hasKey: Bool = false
    @Published var snapshot: Snapshot?
    @Published var updatedAt: Date?
    @Published var showKeyEntry: Bool = false
    @Published var keyEntryError: String?

    private let client = OpenRouterClient()
    private var timer: Timer?
    private var backoffUntil: Date?
    private var failures: Int = 0
    private var lastAttempt: Date?
    private var observersInstalled = false

    private let minPollInterval: TimeInterval = 30
    private let backoffBase: TimeInterval = 60
    private let backoffMax: TimeInterval = 15 * 60

    private init() {}

    func start() {
        installObservers()
        hasKey = Keychain.hasKey()
        updateLabel()
        scheduleTimer()
        Task { await refresh(trigger: .timer) }
    }

    // MARK: - Observers (wake + menu open)

    private func installObservers() {
        guard !observersInstalled else { return }
        observersInstalled = true

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in await self.refresh(trigger: .wake) }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in await self.refresh(trigger: .menuOpen) }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in await self.refresh(trigger: .menuOpen) }
        }
    }

    // MARK: - Timer

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh(trigger: .timer) }
        }
    }

    // MARK: - Refresh

    func refresh(trigger: RefreshTrigger) async {
        let key = Keychain.read()
        hasKey = (key != nil)

        guard let key else {
            snapshot = nil
            authError = false
            isStale = false
            updatedAt = nil
            updateLabel()
            return
        }

        if let backoffUntil, Date() < backoffUntil {
            updateLabel()
            return
        }
        if trigger != .manual, let last = lastAttempt,
           Date().timeIntervalSince(last) < minPollInterval {
            return
        }

        lastAttempt = Date()
        do {
            let snap = try await client.fetchUsage(key: key)
            snapshot = snap
            updatedAt = Date()
            authError = false
            isStale = false
            failures = 0
            backoffUntil = nil
            updateLabel()
        } catch let error as ClientError {
            handle(error: error)
        } catch {
            handleTransient(hadSnapshot: snapshot != nil)
        }
    }

    private func handle(error: ClientError) {
        if error.isAuthError {
            authError = true
            isStale = false
            failures += 1
            updateLabel()
        } else if error.isTransient {
            failures += 1
            let delay = min(backoffBase * pow(2.0, Double(failures - 1)), backoffMax)
            backoffUntil = Date().addingTimeInterval(delay)
            if snapshot != nil { isStale = true }
            updateLabel()
        } else {
            handleTransient(hadSnapshot: snapshot != nil)
        }
    }

    private func handleTransient(hadSnapshot: Bool) {
        failures += 1
        let delay = min(backoffBase * pow(2.0, Double(failures - 1)), backoffMax)
        backoffUntil = Date().addingTimeInterval(delay)
        if hadSnapshot { isStale = true }
        updateLabel()
    }

    // MARK: - Key management

    func saveKey(_ secret: String) {
        if Keychain.save(secret) {
            keyEntryError = nil
            showKeyEntry = false
            hasKey = true
            failures = 0
            backoffUntil = nil
            lastAttempt = nil
            Task { await refresh(trigger: .manual) }
        } else {
            keyEntryError = "Could not save the key to the Keychain."
        }
    }

    // MARK: - Label

    private func updateLabel() {
        if !hasKey {
            menuBarLabel = "OR --"
            return
        }
        if authError {
            menuBarLabel = "OR ⚠"
            return
        }
        if let snap = snapshot {
            menuBarLabel = "OR $\(Self.format(snap.month))"
            return
        }
        menuBarLabel = "OR …"
    }

    nonisolated static func format(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: value))
            ?? String(format: "%.2f", value)
    }
}