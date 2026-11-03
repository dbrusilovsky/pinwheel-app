#if os(macOS)
import SwiftUI
import Observation

extension SwipeDirection: Identifiable {
    var id: String { rawValue }
}

// MARK: - Key Map

/// Which key fires each wedge. The defaults circle the S key, so the
/// keyboard layout mirrors the pinwheel: Q W E / A · D / Z X C.
@Observable
final class KeyMap {
    private(set) var keys: [SwipeDirection: String]

    static let defaults: [SwipeDirection: String] = [
        .northWest: "q", .north: "w", .northEast: "e",
        .west:      "a",              .east:      "d",
        .southWest: "z", .south: "x", .southEast: "c",
    ]

    private let storageKey = "pinwheel.keyMap"

    init() {
        var loaded = KeyMap.defaults
        if let stored = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String] {
            loaded = [:]
            for (raw, key) in stored {
                if let dir = SwipeDirection(rawValue: raw) { loaded[dir] = key }
            }
        }
        keys = loaded
    }

    func key(for dir: SwipeDirection) -> String? { keys[dir] }

    func direction(for key: String) -> SwipeDirection? {
        keys.first { $0.value == key }?.key
    }

    /// Binds `key` to `dir`, taking it away from any other wedge that had it.
    func set(_ key: String, for dir: SwipeDirection) {
        for (other, existing) in keys where existing == key { keys[other] = nil }
        keys[dir] = key
        save()
    }

    func clear(_ dir: SwipeDirection) {
        keys[dir] = nil
        save()
    }

    func resetToDefaults() {
        keys = KeyMap.defaults
        save()
    }

    private func save() {
        let stored = Dictionary(uniqueKeysWithValues: keys.map { ($0.key.rawValue, $0.value) })
        UserDefaults.standard.set(stored, forKey: storageKey)
    }
}

// MARK: - Key Cap

struct KeyCap: View {
    let label: String

    var body: some View {
        Text(label.uppercased())
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundColor(.white)
            .frame(minWidth: 20, minHeight: 20)
            .padding(.horizontal, 2)
            .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(.white.opacity(0.45), lineWidth: 1)
            )
    }
}

// MARK: - Key Capture Sheet

/// Waits for a single key press and hands it back.
struct KeyCaptureSheet: View {
    let direction: SwipeDirection
    let currentKey: String?
    let onCapture: (String) -> Void
    let onClear: () -> Void

    @State private var rejected = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Circle()
                .fill(direction.color)
                .frame(width: 34, height: 34)
                .overlay(
                    Text(direction.rawValue)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                )
            Text("Press a key for \(direction.fullName)")
                .font(.title3.weight(.semibold))
            Text(rejected
                 ? "That key can't be used. Try a letter, number or punctuation key."
                 : "Letters, numbers and punctuation work. Space and the arrow keys are built in.")
                .font(.callout)
                .foregroundStyle(rejected ? Color.red : Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if currentKey != nil {
                    Button("Remove Key") {
                        onClear()
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 360)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            let text = press.characters.lowercased()
            guard text.count == 1, let ch = text.first,
                  ch.isLetter || ch.isNumber || ch.isPunctuation || ch.isSymbol else {
                rejected = true
                return .handled
            }
            onCapture(text)
            dismiss()
            return .handled
        }
    }
}

// MARK: - Key Monitor

/// The keys the sorter cares about besides the letter keys.
enum PressedKey {
    case up, down, left, right, space, enter, delete, escape, other

    init(keyCode: UInt16) {
        switch keyCode {
        case 126:     self = .up
        case 125:     self = .down
        case 123:     self = .left
        case 124:     self = .right
        case 49:      self = .space
        case 36, 76:  self = .enter
        case 51, 117: self = .delete
        case 53:      self = .escape
        default:      self = .other
        }
    }
}

extension View {
    /// Hands key presses in this view's window to `handler`, whichever control
    /// has focus. A press the handler returns true for goes no further. Sheets
    /// and text fields keep their keys.
    func onWindowKeyDown(_ handler: @escaping (NSEvent) -> Bool) -> some View {
        modifier(WindowKeyMonitor(handler: handler))
    }
}

private struct WindowKeyMonitor: ViewModifier {
    let handler: (NSEvent) -> Bool
    @State private var monitor: Any? = nil

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard let window = event.window,
                          window.sheetParent == nil, window.attachedSheet == nil,
                          !(window.firstResponder is NSText) else { return event }
                    return handler(event) ? nil : event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}
#endif
