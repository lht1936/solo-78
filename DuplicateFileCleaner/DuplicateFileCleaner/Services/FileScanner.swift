import Foundation
import CryptoKit

@MainActor
class FileScanner: ObservableObject {
    @Published var isScanning = false
    @Published var progress: Double = 0
    @Published var scannedFileCount: Int = 0
    @Published var totalFileCount: Int = 0
    @Published var currentScanningPath: String = ""
    @Published var duplicateGroups: [DuplicateGroup] = []
    @Published var errorMessage: String?

    private var scanTask: Task<Void, Never>?

    func startScan(directory: URL) {
        cancelScan()
        scanTask = Task {
            await performScan(directory: directory)
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    private func performScan(directory: URL) async {
        isScanning = true
        progress = 0
        scannedFileCount = 0
        totalFileCount = 0
        currentScanningPath = ""
        duplicateGroups = []
        errorMessage = nil

        defer {
            isScanning = false
        }

        let accessing = directory.startAccessingSecurityScopedResource()
        defer {
            if accessing { directory.stopAccessingSecurityScopedResource() }
        }

        let fileURLs = collectFiles(in: directory)
        totalFileCount = fileURLs.count

        if totalFileCount == 0 {
            errorMessage = "未找到任何文件"
            return
        }

        var sizeMap: [Int64: [URL]] = [:]

        for url in fileURLs {
            guard !Task.isCancelled else { return }
            do {
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                if let size = attrs[.size] as? Int64 {
                    sizeMap[size, default: []].append(url)
                }
            } catch {}
        }

        let potentialDuplicates = sizeMap.filter { $0.value.count > 1 }
        var hashMap: [String: [FileItem]] = [:]

        for (_, urls) in potentialDuplicates {
            for url in urls {
                guard !Task.isCancelled else { return }
                currentScanningPath = url.path

                if let fileItem = computeHash(for: url) {
                    hashMap[fileItem.hashValue, default: []].append(fileItem)
                }

                scannedFileCount += 1
                progress = Double(scannedFileCount) / Double(totalFileCount)
            }
        }

        var groups: [DuplicateGroup] = []
        for (hash, files) in hashMap where files.count > 1 {
            guard let firstSize = files.first?.size else { continue }
            var group = DuplicateGroup(
                hashValue: hash,
                fileSize: firstSize,
                files: files
            )
            group.selectAllExceptFirst()
            groups.append(group)
        }

        groups.sort { $0.fileSize > $1.fileSize }

        duplicateGroups = groups
        currentScanningPath = ""
    }

    private func collectFiles(in directory: URL) -> [URL] {
        var files: [URL] = []
        let fm = FileManager.default

        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return files }

        for case let url as URL in enumerator {
            guard !Task.isCancelled else { return files }
            do {
                let resourceValues = try url.resourceValues(forKeys: [.isRegularFileKey])
                if resourceValues.isRegularFile == true {
                    files.append(url)
                }
            } catch {}
        }

        return files
    }

    private func computeHash(for url: URL) -> FileItem? {
        do {
            let data = try Data(contentsOf: url)
            let sha256 = SHA256.hash(data: data)
            let hashString = sha256.compactMap { String(format: "%02x", $0) }.joined()

            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let size = attrs[.size] as? Int64 ?? 0
            let createdAt = attrs[.creationDate] as? Date
            let modifiedAt = attrs[.modificationDate] as? Date

            return FileItem(
                url: url,
                size: size,
                hashValue: hashString,
                createdAt: createdAt,
                modifiedAt: modifiedAt
            )
        } catch {
            return nil
        }
    }

    func deleteSelectedFiles() -> (deleted: Int, freed: Int64) {
        var deletedCount = 0
        var freedSpace: Int64 = 0
        let fm = FileManager.default

        for i in duplicateGroups.indices {
            let group = duplicateGroups[i]
            for fileId in group.selectedForDeletion {
                if let file = group.files.first(where: { $0.id == fileId }) {
                    do {
                        try fm.trashItem(at: file.url, resultingItemURL: nil)
                        deletedCount += 1
                        freedSpace += group.fileSize
                    } catch {
                        errorMessage = "删除失败: \(file.fileName) - \(error.localizedDescription)"
                    }
                }
            }
            duplicateGroups[i].files.removeAll { group.selectedForDeletion.contains($0.id) }
            duplicateGroups[i].selectedForDeletion.removeAll()
        }

        duplicateGroups.removeAll { $0.files.count <= 1 }

        return (deletedCount, freedSpace)
    }

    func selectAllDuplicates() {
        for i in duplicateGroups.indices {
            duplicateGroups[i].selectAllExceptFirst()
        }
    }

    func deselectAll() {
        for i in duplicateGroups.indices {
            duplicateGroups[i].deselectAll()
        }
    }

    func sortBySize(ascending: Bool) {
        if ascending {
            duplicateGroups.sort { $0.fileSize < $1.fileSize }
        } else {
            duplicateGroups.sort { $0.fileSize > $1.fileSize }
        }
    }

    func sortByCount(ascending: Bool) {
        if ascending {
            duplicateGroups.sort { $0.files.count < $1.files.count }
        } else {
            duplicateGroups.sort { $0.files.count > $1.files.count }
        }
    }

    func sortByWastedSpace(ascending: Bool) {
        if ascending {
            duplicateGroups.sort { $0.wastedSpace < $1.wastedSpace }
        } else {
            duplicateGroups.sort { $0.wastedSpace > $1.wastedSpace }
        }
    }

    var totalWastedSpace: Int64 {
        duplicateGroups.reduce(0) { $0 + $1.wastedSpace }
    }

    var formattedTotalWastedSpace: String {
        ByteCountFormatter.string(fromByteCount: totalWastedSpace, countStyle: .file)
    }

    var totalSelectedSpace: Int64 {
        duplicateGroups.reduce(0) { result, group in
            let selectedCount = group.selectedForDeletion.count
            return result + Int64(selectedCount) * group.fileSize
        }
    }

    var formattedTotalSelectedSpace: String {
        ByteCountFormatter.string(fromByteCount: totalSelectedSpace, countStyle: .file)
    }
}
