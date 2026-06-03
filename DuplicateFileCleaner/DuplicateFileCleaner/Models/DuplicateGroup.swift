import Foundation

struct DuplicateGroup: Identifiable {
    let id = UUID()
    let hashValue: String
    let fileSize: Int64
    var files: [FileItem]

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var wastedSpace: Int64 {
        Int64(files.count - 1) * fileSize
    }

    var formattedWastedSpace: String {
        ByteCountFormatter.string(fromByteCount: wastedSpace, countStyle: .file)
    }

    var selectedForDeletion: Set<UUID> = []

    mutating func toggleSelection(_ fileId: UUID) {
        if selectedForDeletion.contains(fileId) {
            selectedForDeletion.remove(fileId)
        } else {
            if selectedForDeletion.count < files.count - 1 {
                selectedForDeletion.insert(fileId)
            }
        }
    }

    mutating func selectAllExceptFirst() {
        selectedForDeletion = Set(files.dropFirst().map { $0.id })
    }

    mutating func selectOldest() {
        guard files.count > 1 else { return }
        let sorted = files.sorted { ($0.modifiedAt ?? .distantPast) < ($1.modifiedAt ?? .distantPast) }
        selectedForDeletion = Set(sorted.dropFirst().map { $0.id })
    }

    mutating func deselectAll() {
        selectedForDeletion.removeAll()
    }
}
