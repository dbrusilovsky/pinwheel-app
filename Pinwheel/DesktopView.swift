#if os(macOS)
import SwiftUI
import AppKit
import Photos

// MARK: - Desktop View

/// macOS counterpart to ContentView: keys are bound to actions instead of
/// swipe directions, and pressing a bound key sorts the current photo.
struct DesktopView: View {
    @State private var sorter = PhotoSorter(targetSize: CGSize(width: 2400, height: 2400), contentMode: .aspectFit)
    @State private var config = ConfigStore(storageKey: "pinwheel.keyConfig")
    @State private var hasAccess: Bool? = nil
    @State private var editing: BindingEdit? = nil
    @State private var flash: (action: SortAction, id: Int)? = nil
    @FocusState private var photoFocused: Bool

    // Temporary: remove when hiding sorted photos is implemented (matches iOS)
    private let showAlbumMembership = true

    enum BindingEdit: Identifiable, Equatable {
        case newKey
        case key(String)

        var id: String {
            switch self {
            case .newKey:     return "new"
            case .key(let k): return k
            }
        }
    }

    private var sortedKeys: [String] { config.bindings.keys.sorted() }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Undo", systemImage: "arrow.uturn.backward") { sorter.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!sorter.canUndo)
                    .help("Undo the last sort (⌘Z)")
                setupMenu
            }
        }
        .sheet(item: $editing) { edit in
            BindingEditor(edit: edit, existingKeys: Set(config.bindings.keys)) { key, action in
                config.set(action, for: key)
            }
        }
        .onChange(of: editing) { _, newValue in
            if newValue == nil { photoFocused = true }
        }
        .alert("Couldn't Sort Photo", isPresented: Binding(
            get: { sorter.lastError != nil },
            set: { if !$0 { sorter.clearError() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sorter.lastError ?? "")
        }
        .onAppear {
            PhotoSorter.requestAccess { granted in
                hasAccess = granted
                if granted { sorter.loadIfNeeded() }
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List {
            Section("Keys") {
                if sortedKeys.isEmpty {
                    Text("No keys yet. Add one to start sorting.")
                        .foregroundStyle(.secondary)
                }
                ForEach(sortedKeys, id: \.self) { key in
                    if let action = config.bindings[key] {
                        Button {
                            editing = .key(key)
                        } label: {
                            bindingRow(keyLabel: key.uppercased(), action: action)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Change Action…") { editing = .key(key) }
                            Button("Remove", role: .destructive) { config.set(nil, for: key) }
                        }
                    }
                }
                Button("Add Key…", systemImage: "plus") { editing = .newKey }
                    .buttonStyle(.borderless)
            }

            Section("Built In") {
                bindingRow(keyLabel: "→", action: .skip)
                bindingRow(keyLabel: "←", label: "Undo", icon: "arrow.uturn.backward")
            }
        }
    }

    private func bindingRow(keyLabel: String, action: SortAction) -> some View {
        bindingRow(keyLabel: keyLabel, label: action.label, icon: action.icon)
    }

    private func bindingRow(keyLabel: String, label: String, icon: String) -> some View {
        HStack(spacing: 10) {
            KeyCap(label: keyLabel)
            Label(label, systemImage: icon)
                .lineLimit(1)
            Spacer()
        }
        .contentShape(Rectangle())
    }

    // MARK: - Photo

    @ViewBuilder
    private var detail: some View {
        if hasAccess == false {
            ContentUnavailableView {
                Label("Photo Library Access Required", systemImage: "photo.badge.exclamationmark")
            } description: {
                Text("Allow Pinwheel to access your photos in System Settings › Privacy & Security › Photos.")
            } actions: {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        } else if sorter.isLoaded && sorter.count == 0 {
            ContentUnavailableView("No Photos", systemImage: "photo.on.rectangle")
        } else {
            photoPane
        }
    }

    private var photoPane: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.black.opacity(0.9)
                if let image = sorter.currentImage {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                } else {
                    ProgressView()
                }
                if let flash {
                    Label(flash.action.label, systemImage: flash.action.icon)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if showAlbumMembership && !sorter.currentAlbums.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(sorter.currentAlbums, id: \.self) { name in
                            Text(name)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    .padding(36)
                }
            }

            statusBar
        }
        .focusable()
        .focusEffectDisabled()
        .focused($photoFocused)
        .onKeyPress(phases: .down) { press in handleKey(press) }
        .onAppear { photoFocused = true }
        .onTapGesture { photoFocused = true }
    }

    private var statusBar: some View {
        HStack {
            if sorter.count > 0 {
                Text("Photo \(sorter.currentIndex + 1) of \(sorter.count)")
                    .monospacedDigit()
            }
            Spacer()
            Text(config.bindings.isEmpty
                 ? "Add a key in the sidebar to start sorting"
                 : "Press a key to sort · → skip · ← undo")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Keys

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        // Leave ⌘/⌃/⌥ shortcuts to the menus and toolbar
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        guard sorter.isLoaded, sorter.count > 0 else { return .ignored }

        switch press.key {
        case .rightArrow:
            sorter.apply(.skip)
            return .handled
        case .leftArrow:
            sorter.undo()
            return .handled
        default:
            break
        }

        let key = press.characters.lowercased()
        guard let action = config.bindings[key] else { return .ignored }
        sorter.apply(action)
        showFlash(action)
        return .handled
    }

    private func showFlash(_ action: SortAction) {
        let id = (flash?.id ?? 0) + 1
        withAnimation(.easeOut(duration: 0.1)) { flash = (action, id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            guard flash?.id == id else { return }
            withAnimation(.easeOut(duration: 0.25)) { flash = nil }
        }
    }

    // MARK: - Saved setups

    private var setupMenu: some View {
        Menu {
            Button("New Setup", systemImage: "plus") { config.switchTo(nil) }
                .disabled(config.bindings.isEmpty)
            if !config.recent.isEmpty {
                Section("Recent Setups") {
                    ForEach(config.recent) { saved in
                        Button(saved.summary) { config.switchTo(saved) }
                    }
                }
            }
        } label: {
            Label("Setups", systemImage: "clock.arrow.circlepath")
        }
        .help("Start a new setup or switch back to an earlier one")
    }
}

// MARK: - Key Cap

private struct KeyCap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .frame(minWidth: 22, minHeight: 22)
            .padding(.horizontal, 3)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.secondary.opacity(0.15))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
            )
    }
}

// MARK: - Binding Editor

/// Sheet for binding a key: captures a key press (for a new binding), then
/// shows the shared album picker to choose its action.
private struct BindingEditor: View {
    let edit: DesktopView.BindingEdit
    let existingKeys: Set<String>
    let onSave: (String, SortAction) -> Void

    @State private var capturedKey: String? = nil
    @State private var rejected: String? = nil
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var key: String? {
        if case .key(let k) = edit { return k }
        return capturedKey
    }

    var body: some View {
        if let key {
            AlbumPickerView(title: "Key \(key.uppercased())") { action in
                onSave(key, action)
            }
        } else {
            keyCapture
        }
    }

    private var keyCapture: some View {
        VStack(spacing: 14) {
            Image(systemName: "keyboard")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("Press a key to bind")
                .font(.title3.weight(.semibold))
            Text(rejected ?? "Letters, numbers and punctuation work. Arrow keys are built in.")
                .font(.callout)
                .foregroundStyle(rejected == nil ? Color.secondary : Color.red)
                .multilineTextAlignment(.center)
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(28)
        .frame(width: 340)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            let text = press.characters.lowercased()
            guard text.count == 1, let ch = text.first,
                  ch.isLetter || ch.isNumber || ch.isPunctuation || ch.isSymbol else {
                rejected = "That key can't be bound. Try a letter, number or punctuation key."
                return .handled
            }
            capturedKey = text
            return .handled
        }
    }
}
#endif
