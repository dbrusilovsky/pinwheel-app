import Foundation

// MARK: - Sort Action

/// What happens to a photo when a swipe direction (iOS) or key (macOS) fires.
/// Albums are stored by localIdentifier so a setup can be saved and restored.
enum SortAction: Codable, Hashable {
    case addToAlbum(id: String, title: String)
    case delete
    case hide
    case skip
    /// Asks which action to take, from the full list, each time it fires
    case pick

    var label: String {
        switch self {
        case .addToAlbum(_, let title): return title
        case .delete:                   return "Delete"
        case .hide:                     return "Hide"
        case .skip:                     return "Do Nothing"
        case .pick:                     return "Pick Action"
        }
    }

    var icon: String {
        switch self {
        case .addToAlbum: return "photo.stack"
        case .delete:     return "trash"
        case .hide:       return "eye.slash"
        case .skip:       return "forward"
        case .pick:       return "list.bullet"
        }
    }
}
