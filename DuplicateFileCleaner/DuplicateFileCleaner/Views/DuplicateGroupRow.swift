import SwiftUI

struct DuplicateGroupRow: View {
    @Binding var group: DuplicateGroup
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("重复组 #\(index + 1)")
                    .font(.headline)
                Spacer()
                Text(group.formattedSize)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("×\(group.files.count)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.orange)
                Text("浪费 \(group.formattedWastedSpace)")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 8) {
                Button("保留最新") {
                    group.selectOldest()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("保留首个") {
                    group.selectAllExceptFirst()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("取消全选") {
                    group.deselectAll()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            ForEach(group.files) { file in
                HStack(spacing: 8) {
                    Image(systemName: group.selectedForDeletion.contains(file.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(group.selectedForDeletion.contains(file.id) ? .red : .gray)
                        .onTapGesture {
                            group.toggleSelection(file.id)
                        }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.fileName)
                            .font(.body)
                            .lineLimit(1)
                        Text(file.filePath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 12) {
                            Text(file.formattedSize)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let modified = file.modifiedAt {
                                Text(modified.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Spacer()

                    if group.selectedForDeletion.contains(file.id) {
                        Text("将删除")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.red.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else {
                        Text("保留")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.green.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .onTapGesture {
                    group.toggleSelection(file.id)
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.background)
                .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
        )
    }
}
