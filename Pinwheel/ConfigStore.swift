import Foundation
import Observation

// MARK: - Saved Setup

/// A set of trigger → action bindings. Triggers are SwipeDirection raw values
/// on iOS and single key characters on macOS.
struct SortConfig: Codable, Equatable, Identifiable {
    var id = UUID()
    var bindings: [String: SortAction]
    var savedAt = Date()

    var summary: String {
        Set(bindings.values.map(\.label)).sorted().joined(separator: ", ")
    }
}

// MARK: - Config Store

/// Keeps the current bindings across launches, plus a short list of earlier
/// setups that can be switched back to.
@Observable
final class ConfigStore {
    private(set) var bindings: [String: SortAction] = [:]
    private(set) var recent: [SortConfig] = []

    private struct State: Codable {
        var bindings: [String: SortAction]
        var recent: [SortConfig]
    }

    private let storageKey: String
    private let maxRecent = 8

    init(storageKey: String) {
        self.storageKey = storageKey
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let state = try? JSONDecoder().decode(State.self, from: data) {
            bindings = state.bindings
            recent = state.recent
        }
    }

    func set(_ action: SortAction?, for trigger: String) {
        bindings[trigger] = action
        save()
    }

    /// Moves the current bindings into the recent list and replaces them with
    /// `config`, or with an empty setup when `config` is nil.
    func switchTo(_ config: SortConfig?) {
        if !bindings.isEmpty {
            recent.removeAll { $0.bindings == bindings }
            recent.insert(SortConfig(bindings: bindings), at: 0)
        }
        if let config {
            recent.removeAll { $0.bindings == config.bindings }
        }
        recent = Array(recent.prefix(maxRecent))
        bindings = config?.bindings ?? [:]
        save()
    }

    func removeRecent(_ config: SortConfig) {
        recent.removeAll { $0.id == config.id }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(State(bindings: bindings, recent: recent)) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}
