import SwiftUI
import AppKit

struct MenuBarLabelView: View {
    @ObservedObject var store = Store.shared

    var body: some View {
        Text(store.menuBarLabel)
            .font(.system(size: 13, weight: .medium, design: .monospaced))
            .foregroundStyle(store.isStale || store.authError ? Color.secondary : Color.primary)
    }
}

struct MenuBarView: View {
    @ObservedObject var store = Store.shared
    @State private var keyInput: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.showKeyEntry || !store.hasKey {
                keyEntrySection
            } else if store.authError {
                authErrorSection
            } else {
                usageSection
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    // MARK: - Key entry

    private var keyEntrySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.hasKey ? "Update API key" : "Enter your OpenRouter key")
                .font(.headline)
            Text("A management key tracks spend across all your keys. A normal API key tracks this key only.")
                .font(.caption)
                .foregroundStyle(.secondary)
            SecureField("sk-or-…", text: $keyInput)
                .textFieldStyle(.roundedBorder)
            if let error = store.keyEntryError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Button("Save") {
                    store.saveKey(keyInput)
                    keyInput = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(keyInput.isEmpty)
                if store.hasKey {
                    Button("Cancel") {
                        store.showKeyEntry = false
                        store.keyEntryError = nil
                        keyInput = ""
                    }
                }
            }
        }
    }

    // MARK: - Auth error

    private var authErrorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Key invalid or expired", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("OpenRouter rejected the stored key. Update it to resume tracking.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Update key…") {
                store.showKeyEntry = true
                store.keyEntryError = nil
                keyInput = ""
            }
        }
    }

    // MARK: - Usage

    private var usageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let snap = store.snapshot {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This month (UTC)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("$\(Store.format(snap.month))")
                        .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    Text(scopeLine(snap.scope))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Divider()

                row("Today", snap.today)
                row("This week", snap.week)
                row("All time", snap.allTime)
                if let credits = snap.creditsRemaining {
                    row("Credits remaining", credits)
                }

                Divider()
            } else {
                Text("No usage data yet.")
                    .foregroundStyle(.secondary)
                Divider()
            }

            HStack {
                Text(updatedLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.secondary)
                Button("Refresh now") {
                    Task { await store.refresh(trigger: .manual) }
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            Link("View activity on openrouter.ai",
                 destination: URL(string: "https://openrouter.ai/activity")!)
                .font(.caption)

            Divider()

            HStack {
                Button("Update key…") {
                    store.showKeyEntry = true
                    store.keyEntryError = nil
                    keyInput = ""
                }
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .font(.caption)
        }
    }

    private func scopeLine(_ scope: Scope) -> String {
        switch scope {
        case .allKeys: return "all keys"
        case .thisKeyOnly: return "this key only"
        }
    }

    private var updatedLine: String {
        if let date = store.updatedAt {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            let suffix = store.isStale ? " (last successful)" : ""
            return "Updated \(formatter.string(from: date))\(suffix)"
        }
        return "Not updated yet"
    }

    private func row(_ label: String, _ value: Double) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text("$\(Store.format(value))")
                .monospacedDigit()
        }
        .font(.callout)
    }
}