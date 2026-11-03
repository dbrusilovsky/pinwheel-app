import SwiftUI
import Photos

// MARK: - Album Picker Sheet

struct AlbumPickerView: View {
    var title: String = "Assign Action"
    /// Whether "Pick Action" is offered (it is when assigning a direction,
    /// not when it's the list Pick Action itself shows)
    var offersPick: Bool = true
    let onSelect: (SortAction) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var regularAlbums: [PHAssetCollection] = []
    @State private var userAlbums:    [PHAssetCollection] = []
    @State private var sharedAlbums:  [PHAssetCollection] = []
    @State private var hiddenIDs:     Set<String> = []

    @State private var addToAlbumExpanded: Bool = true
    @State private var regularExpanded:    Bool = true
    @State private var albumsExpanded:     Bool = true
    @State private var sharedExpanded:     Bool = true
    @State private var hiddenExpanded:     Bool = false

    private let hiddenKey = "pinwheel.hiddenAlbumIDs"

    private var visibleRegular: [PHAssetCollection] { regularAlbums.filter { !hiddenIDs.contains($0.localIdentifier) } }
    private var visibleUser:    [PHAssetCollection] { userAlbums.filter    { !hiddenIDs.contains($0.localIdentifier) } }
    private var visibleShared:  [PHAssetCollection] { sharedAlbums.filter  { !hiddenIDs.contains($0.localIdentifier) } }
    private var hiddenAlbums:   [PHAssetCollection] { (regularAlbums + userAlbums + sharedAlbums).filter { hiddenIDs.contains($0.localIdentifier) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    quickActionRow(.skip)
                    quickActionRow(.delete)
                    quickActionRow(.hide)
                    if offersPick { quickActionRow(.pick) }
                }

                DisclosureGroup(isExpanded: $addToAlbumExpanded) {
                    if !visibleRegular.isEmpty {
                        DisclosureGroup(isExpanded: $regularExpanded) {
                            ForEach(visibleRegular, id: \.localIdentifier) { albumRow($0) }
                        } label: {
                            Text("Regular Albums").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if !visibleUser.isEmpty {
                        DisclosureGroup(isExpanded: $albumsExpanded) {
                            ForEach(visibleUser, id: \.localIdentifier) { albumRow($0) }
                        } label: {
                            Text("Albums").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if !visibleShared.isEmpty {
                        DisclosureGroup(isExpanded: $sharedExpanded) {
                            ForEach(visibleShared, id: \.localIdentifier) { albumRow($0) }
                        } label: {
                            Text("Shared Albums").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    if visibleRegular.isEmpty && visibleUser.isEmpty && visibleShared.isEmpty {
                        Text("No albums found").foregroundColor(.secondary).font(.subheadline)
                    }
                } label: {
                    Label("Add to Album", systemImage: "photo.stack").font(.headline)
                }

                if !hiddenAlbums.isEmpty {
                    DisclosureGroup(isExpanded: $hiddenExpanded) {
                        ForEach(hiddenAlbums, id: \.localIdentifier) { albumRow($0, isHidden: true) }
                    } label: {
                        Label("Hidden Albums", systemImage: "eye.slash")
                            .font(.subheadline).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                hiddenIDs = Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? [])
                fetchAndGroup()
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 520)
        #endif
    }

    @ViewBuilder
    private func quickActionRow(_ action: SortAction) -> some View {
        Button {
            onSelect(action)
            dismiss()
        } label: {
            Label(action.label, systemImage: action.icon)
                .foregroundColor(.primary)
                // The whole row is clickable, not just the text
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func albumRow(_ album: PHAssetCollection, isHidden: Bool = false) -> some View {
        HStack {
            Button {
                onSelect(.addToAlbum(id: album.localIdentifier, title: album.localizedTitle ?? "Untitled"))
                dismiss()
            } label: {
                Text(album.localizedTitle ?? "Untitled")
                    .foregroundColor(.primary)
                    // Everything up to the hide button is clickable
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                var ids = hiddenIDs
                if isHidden { ids.remove(album.localIdentifier) }
                else        { ids.insert(album.localIdentifier) }
                hiddenIDs = ids
                UserDefaults.standard.set(Array(ids), forKey: hiddenKey)
            } label: {
                Image(systemName: isHidden ? "eye" : "eye.slash")
                    .foregroundColor(.secondary)
                    .font(.system(size: 15))
            }
            .buttonStyle(.plain)
        }
    }

    private func fetchAndGroup() {
        var smart:  [PHAssetCollection] = []
        var user:   [PHAssetCollection] = []
        var shared: [PHAssetCollection] = []

        PHAssetCollection
            .fetchAssetCollections(with: .smartAlbum, subtype: .any, options: nil)
            .enumerateObjects { col, _, _ in
                guard !(col.localizedTitle ?? "").isEmpty else { return }
                if regularSmartAlbumSubtypes.contains(col.assetCollectionSubtype) { smart.append(col) }
            }

        PHAssetCollection
            .fetchAssetCollections(with: .album, subtype: .any, options: nil)
            .enumerateObjects { col, _, _ in
                let title = col.localizedTitle ?? ""
                guard !title.isEmpty, title != PhotoSorter.forDeletionTitle else { return }
                if col.assetCollectionSubtype == .albumCloudShared { return }  // handled separately
                user.append(col)
            }

        PHAssetCollection
            .fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil)
            .enumerateObjects { col, _, _ in
                guard !(col.localizedTitle ?? "").isEmpty else { return }
                shared.append(col)
            }

        regularAlbums = smart.sorted  { ($0.localizedTitle ?? "") < ($1.localizedTitle ?? "") }
        userAlbums    = user.sorted   { ($0.localizedTitle ?? "") < ($1.localizedTitle ?? "") }
        sharedAlbums  = shared.sorted { ($0.localizedTitle ?? "") < ($1.localizedTitle ?? "") }
    }
}
