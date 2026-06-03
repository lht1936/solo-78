import SwiftUI

enum SortOption: String, CaseIterable {
    case sizeDesc = "大小 ↓"
    case sizeAsc = "大小 ↑"
    case countDesc = "数量 ↓"
    case countAsc = "数量 ↑"
    case wastedDesc = "浪费空间 ↓"
    case wastedAsc = "浪费空间 ↑"
}

struct ContentView: View {
    @StateObject private var scanner = FileScanner()
    @State private var selectedDirectory: URL?
    @State private var sortOption: SortOption = .sizeDesc
    @State private var showDeleteConfirmation = false
    @State private var deleteResult: (deleted: Int, freed: Int64)?
    @State private var showDeleteResult = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if scanner.isScanning {
                scanningView
            } else if scanner.duplicateGroups.isEmpty {
                emptyStateView
            } else {
                resultsView
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .alert("确认删除", isPresented: $showDeleteConfirmation) {
            Button("取消", role: .cancel) {}
            Button("移到废纸篓", role: .destructive) {
                let result = scanner.deleteSelectedFiles()
                deleteResult = result
                showDeleteResult = true
            }
        } message: {
            let selectedCount = scanner.duplicateGroups.reduce(0) { $0 + $1.selectedForDeletion.count }
            Text("将把 \(selectedCount) 个文件移到废纸篓，释放 \(scanner.formattedTotalSelectedSpace) 空间。此操作可以恢复。")
        }
        .alert("删除完成", isPresented: $showDeleteResult) {
            Button("好") { deleteResult = nil }
        } message: {
            if let result = deleteResult {
                Text("已移到废纸篓 \(result.deleted) 个文件，释放 \(ByteCountFormatter.string(fromByteCount: result.freed, countStyle: .file)) 空间。")
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 16) {
            Button {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                panel.allowsMultipleSelection = false
                panel.prompt = "选择目录"
                if panel.runModal() == .OK, let url = panel.url {
                    _ = url.startAccessingSecurityScopedResource()
                    selectedDirectory = url
                }
            } label: {
                Label("选择目录", systemImage: "folder.badge.plus")
            }
            .buttonStyle(.borderedProminent)

            if let dir = selectedDirectory {
                Text(dir.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if selectedDirectory != nil {
                if scanner.isScanning {
                    Button("取消") {
                        scanner.cancelScan()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                } else {
                    Button("开始扫描") {
                        if let dir = selectedDirectory {
                            scanner.startScan(directory: dir)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding()
        .background(.bar)
    }

    private var scanningView: some View {
        VStack(spacing: 16) {
            ProgressView(value: scanner.progress) {
                Text("正在扫描...")
                    .font(.headline)
            } currentValueLabel: {
                VStack(spacing: 4) {
                    Text("\(scanner.scannedFileCount) / \(scanner.totalFileCount) 个文件")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !scanner.currentScanningPath.isEmpty {
                        Text(scanner.currentScanningPath)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 400)
                    }
                }
            }
            .progressViewStyle(.linear)
            .frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            if let error = scanner.errorMessage {
                Text(error)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            } else {
                Text("选择一个目录开始扫描重复文件")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultsView: some View {
        VStack(spacing: 0) {
            statsBar
            Divider()
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(scanner.duplicateGroups.enumerated()), id: \.element.id) { index, _ in
                        DuplicateGroupRow(
                            group: $scanner.duplicateGroups[index],
                            index: index
                        )
                    }
                }
                .padding()
            }
        }
    }

    private var statsBar: some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 16) {
                        Label("\(scanner.duplicateGroups.count) 组重复", systemImage: "doc.on.doc")
                        Label("浪费 \(scanner.formattedTotalWastedSpace)", systemImage: "externaldrive.badge.minus")
                            .foregroundStyle(.red)
                    }
                    .font(.subheadline)
                }

                Spacer()

                HStack(spacing: 8) {
                    Text("排序:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $sortOption) {
                        ForEach(SortOption.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: sortOption) { _, newValue in
                        applySort(newValue)
                    }

                    Divider()
                        .frame(height: 20)

                    Button("全选重复项") {
                        scanner.selectAllDuplicates()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("取消全选") {
                        scanner.deselectAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        showDeleteConfirmation = true
                    } label: {
                        Label("删除选中", systemImage: "trash")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                    .disabled(scanner.duplicateGroups.allSatisfy { $0.selectedForDeletion.isEmpty })
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func applySort(_ option: SortOption) {
        switch option {
        case .sizeDesc: scanner.sortBySize(ascending: false)
        case .sizeAsc: scanner.sortBySize(ascending: true)
        case .countDesc: scanner.sortByCount(ascending: false)
        case .countAsc: scanner.sortByCount(ascending: true)
        case .wastedDesc: scanner.sortByWastedSpace(ascending: false)
        case .wastedAsc: scanner.sortByWastedSpace(ascending: true)
        }
    }
}
