import Foundation
import CryptoKit
import Combine

class FileScanner: ObservableObject {
    @Published var isScanning = false
    @Published var progress: Double = 0
    @Published var scannedFileCount: Int = 0
    @Published var totalFileCount: Int = 0
    @Published var currentScanningPath: String = ""
    @Published var duplicateGroups: [DuplicateGroup] = []
    @Published var errorMessage: String?

    private var scanTask: Task<Void, Never>?
    private let progressQueue = DispatchQueue(label: "com.dupcleaner.progress")
    private var lastProgressUpdate: TimeInterval = 0
    private let progressThrottle: TimeInterval = 0.1

    func startScan(directory: URL) {
        cancelScan()
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            await self?.performScan(directory: directory)
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        Task { @MainActor in
            isScanning = false
        }
    }

    private func performScan(directory: URL) async {
        await MainActor.run {
            isScanning = true
            progress = 0
            scannedFileCount = 0
            totalFileCount = 0
            currentScanningPath = ""
            duplicateGroups = []
            errorMessage = nil
        }

        defer {
            Task { @MainActor in
                isScanning = false
            }
        }

        let accessing = directory.startAccessingSecurityScopedResource()
        defer {
            if accessing { directory.stopAccessingSecurityScopedResource() }
        }

        let fileURLs = collectFiles(in: directory)

        await MainActor.run {
            totalFileCount = fileURLs.count
        }

        if fileURLs.isEmpty {
            await MainActor.run {
                errorMessage = "未找到任何文件"
            }
            return
        }

        var sizeMap: [Int64: [URL]] = [:]

        for url in fileURLs {
            if Task.isCancelled { return }
            do {
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                if let size = attrs[.size] as? Int64 {
                    sizeMap[size, default: []].append(url)
                }
            } catch {}
        }

        let potentialDuplicates = sizeMap.filter { $0.value.count > 1 }
        var hashMap: [String: [FileItem]] = [:]
        var localScannedCount = 0
        let totalToScan = potentialDuplicates.values.flatMap { $0 }.count

        for (_, urls) in potentialDuplicates {
            for url in urls {
                if Task.isCancelled { return }

                updateProgress(path: url.path, count: localScannedCount, total: totalToScan)

                if let fileItem = computeHash(for: url) {
                    hashMap[fileItem.hashValue, default: []].append(fileItem)
                }

                localScannedCount += 1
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

        await MainActor.run {
            duplicateGroups = groups
            currentScanningPath = ""
            progress = 1.0
        }
    }

    private func updateProgress(path: String, count: Int, total: Int) {
        let now = Date.timeIntervalSinceReferenceDate
        progressQueue.sync {
            guard now - lastProgressUpdate >= progressThrottle else { return }
            lastProgressUpdate = now

            Task { @MainActor in
                currentScanningPath = path
                scannedFileCount = count
                if total > 0 {
                    progress = Double(count) / Double(total)
                }
            }
        }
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
            if Task.isCancelled { return files }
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
            let fileHandle = try FileHandle(forReadingFrom: url)
            defer { try? fileHandle.close() }

            var hasher = SHA256()
            let bufferSize = 1024 * 1024
            var autoreleaseCounter = 0

            while true {
                if Task.isCancelled { return nil }
                autoreleaseCounter += 1
                if autoreleaseCounter % 10 == 0 {
                    autoreleasepool {}
                }
                let data = fileHandle.readData(ofLength: bufferSize)
                if data.isEmpty { break }
                hasher.update(data: data)
            }

            let digest = hasher.finalize()
            let hashString = digest.compactMap { String(format: "%02x", $0) }.joined()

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

    @MainActor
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

    @MainActor
    func selectAllDuplicates() {
        for i in duplicateGroups.indices {
            duplicateGroups[i].selectAllExceptFirst()
        }
    }

    @MainActor
    func deselectAll() {
        for i in duplicateGroups.indices {
            duplicateGroups[i].deselectAll()
        }
    }

    @MainActor
    func sortBySize(ascending: Bool) {
        if ascending {
            duplicateGroups.sort { $0.fileSize < $1.fileSize }
        } else {
            duplicateGroups.sort { $0.fileSize > $1.fileSize }
        }
    }

    @MainActor
    func sortByCount(ascending: Bool) {
        if ascending {
            duplicateGroups.sort { $0.files.count < $1.files.count }
        } else {
            duplicateGroups.sort { $0.files.count > $1.files.count }
        }
    }

    @MainActor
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
