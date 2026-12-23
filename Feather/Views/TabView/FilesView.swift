import SwiftUI
import UniformTypeIdentifiers
import UIKit
import QuickLook
import Zip

/// Signly's local file workspace, adapted from APP's FilesView implementation.
struct FilesView: View {
    @State private var navigationPath: [URL] = []
    @StateObject private var transferState = SignlyFilesTransferState()

    private var workspace: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Files", isDirectory: true)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            FilesDirectoryView(
                transferState: transferState,
                directory: workspace,
                isRoot: true,
                onOpenDirectory: { navigationPath.append($0) }
            )
            .navigationDestination(for: URL.self) { directory in
                FilesDirectoryView(
                    transferState: transferState,
                    directory: directory,
                    onOpenDirectory: { navigationPath.append($0) }
                )
            }
        }
    }
}

private struct FilesDirectoryView: View {
    @ObservedObject var transferState: SignlyFilesTransferState
    let directory: URL
    var isRoot = false
    let onOpenDirectory: (URL) -> Void

    @State private var items: [URL] = []
    @State private var searchText = ""
    @State private var sortMode: SignlyFileSortMode = .name
    @State private var showsHiddenFiles = false
    @State private var showImporter = false
    @State private var creation: SignlyFileCreation?
    @State private var renameTarget: URL?
    @State private var renameName = ""
    @State private var deleteTarget: URL?
    @State private var actionTarget: URL?
    @State private var selectionMode = false
    @State private var selectedPaths: Set<String> = []
    @State private var message: String?
    @State private var pendingTransferSources: [URL] = []
    @State private var transferConflict: URL?
    @State private var showTransferConflict = false
    @State private var previewURL: URL?

    private var filteredItems: [URL] {
        let filtered = items.filter { url in
            let name = url.lastPathComponent
            let matches = searchText.isEmpty || name.localizedCaseInsensitiveContains(searchText)
            return matches && (showsHiddenFiles || !name.hasPrefix("."))
        }
        return filtered.sorted { lhs, rhs in
            let leftIsDirectory = isDirectory(lhs)
            let rightIsDirectory = isDirectory(rhs)
            if leftIsDirectory != rightIsDirectory { return leftIsDirectory }
            switch sortMode {
            case .name:
                return lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
            case .date:
                let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left > right
            case .size:
                let left = (try? lhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let right = (try? rhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return left > right
            }
        }
    }

    private var actionBarActive: Bool {
        selectionMode || !transferState.urls.isEmpty
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索文件", text: $searchText)
                        .font(.system(size: 15))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Color.secondary.opacity(0.10), in: Capsule())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
            }

            if filteredItems.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "folder")
                            .font(.system(size: 38))
                            .foregroundStyle(.secondary.opacity(0.7))
                        Text(searchText.isEmpty ? "文件夹为空" : "没有找到文件")
                            .font(.system(size: 16, weight: .semibold))
                        Text(searchText.isEmpty ? "点击右上角 + 号导入文件，或新建文件和文件夹。" : "尝试其他文件名。")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 42)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(filteredItems, id: \.path) { url in
                        fileRow(url)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                } header: {
                    Text("\(filteredItems.count) 个项目")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .navigationTitle(isRoot ? "文件" : directory.lastPathComponent)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("导入文件", systemImage: "square.and.arrow.down") { showImporter = true }
                    Divider()
                    Button("新建文件", systemImage: "doc.badge.plus") { creation = .file }
                    Button("新建文件夹", systemImage: "folder.badge.plus") { creation = .folder }
                } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .bold))
                }
                .accessibilityLabel("导入或新建")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("排序", selection: $sortMode) {
                        ForEach(SignlyFileSortMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    Toggle("显示隐藏文件", isOn: $showsHiddenFiles)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .semibold))
                }
                .accessibilityLabel("更多文件选项")
            }
            if selectionMode {
                ToolbarItem(placement: .topBarLeading) {
                    Button("全选") { selectedPaths = Set(filteredItems.map(\.path)) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        selectionMode = false
                        selectedPaths.removeAll()
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selectionMode {
                selectionActionBar
            } else if !transferState.urls.isEmpty {
                transferActionBar
            }
        }
        .sheet(isPresented: $showImporter) {
            SignlyDocumentPicker { urls in
                showImporter = false
                importFiles(urls)
            }
            .ignoresSafeArea()
        }
        .sheet(item: $creation) { mode in
            SignlyFileCreateSheet(mode: mode) { name, text in
                createItem(name: name, text: text, mode: mode)
            }
            .presentationDetents(mode == .folder ? [.medium] : [.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .alert("重命名", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("名称", text: $renameName)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("保存") { renameItem() }
        }
        .confirmationDialog(
            "文件操作",
            isPresented: Binding(get: { actionTarget != nil }, set: { if !$0 { actionTarget = nil } }),
            titleVisibility: .visible
        ) {
            if let url = actionTarget {
                if isDirectory(url) {
                    Button("打开文件夹", systemImage: "folder") {
                        actionTarget = nil
                        onOpenDirectory(url)
                    }
                } else {
                    Button("预览", systemImage: "eye") {
                        actionTarget = nil
                        previewURL = url
                    }
                    ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
                    if url.pathExtension.lowercased() == "ipa" {
                        Button("导入应用", systemImage: "square.and.arrow.down") {
                            importIPAIntoLibrary(url)
                            actionTarget = nil
                        }
                        Button("解压", systemImage: "archivebox") {
                            extractArchive(url)
                            actionTarget = nil
                        }
                    }
                }
                Button("选择", systemImage: "checkmark.circle") {
                    selectionMode = true
                    selectedPaths.insert(url.path)
                    actionTarget = nil
                }
                Button("复制", systemImage: "doc.on.doc") {
                    beginTransfer([url], mode: .copy)
                    actionTarget = nil
                }
                Button("移动", systemImage: "folder") {
                    beginTransfer([url], mode: .move)
                    actionTarget = nil
                }
                Button("压缩", systemImage: "archivebox") {
                    createArchive(for: [url], archiveName: url.lastPathComponent + ".zip")
                    actionTarget = nil
                }
                if url.pathExtension.lowercased() == "zip" {
                    Button("解压", systemImage: "archivebox") {
                        extractArchive(url)
                        actionTarget = nil
                    }
                }
                Button("重命名", systemImage: "pencil") {
                    renameTarget = url
                    renameName = url.lastPathComponent
                    actionTarget = nil
                }
                Button("删除", systemImage: "trash", role: .destructive) {
                    deleteTarget = url
                    actionTarget = nil
                }
            }
            Button("取消", role: .cancel) { actionTarget = nil }
        } message: {
            Text(actionTarget?.lastPathComponent ?? "")
        }
        .confirmationDialog(
            "删除此项目？",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) { deleteItem() }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text(deleteTarget?.lastPathComponent ?? "")
        }
        .alert("文件操作", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .confirmationDialog(
            "目标文件夹中已存在同名项目",
            isPresented: $showTransferConflict,
            titleVisibility: .visible
        ) {
            Button("覆盖") { resolveTransferConflict(.overwrite) }
            Button("重命名") { resolveTransferConflict(.rename) }
            Button("取消", role: .cancel) { resolveTransferConflict(.cancel) }
        } message: {
            Text(transferConflict?.lastPathComponent ?? "")
        }
        .quickLookPreview($previewURL)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in refresh() }
    }

    @ViewBuilder
    private func fileRow(_ url: URL) -> some View {
        let folder = isDirectory(url)
        Group {
            if selectionMode {
                Button { toggleSelection(url) } label: {
                    rowLabel(url, folder: folder)
                }
                .buttonStyle(.plain)
            } else if folder {
                Button { onOpenDirectory(url) } label: {
                    rowLabel(url, folder: true)
                }
                .buttonStyle(.plain)
            } else {
                Button { actionTarget = url } label: {
                    rowLabel(url, folder: false)
                }
                .buttonStyle(.plain)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { deleteTarget = url } label: {
                Label("删除", systemImage: "trash")
            }
            .tint(.red)
            Button { renameTarget = url; renameName = url.lastPathComponent } label: {
                Label("重命名", systemImage: "pencil")
            }
            .tint(.blue)
        }
        .contextMenu {
            if !folder {
                ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
            }
            Button("选择", systemImage: "checkmark.circle") {
                selectionMode = true
                selectedPaths.insert(url.path)
            }
            Button("复制", systemImage: "doc.on.doc") { beginTransfer([url], mode: .copy) }
            Button("移动", systemImage: "folder") { beginTransfer([url], mode: .move) }
            Button("压缩", systemImage: "archivebox") {
                createArchive(for: [url], archiveName: url.lastPathComponent + ".zip")
            }
            if url.pathExtension.lowercased() == "ipa" {
                Button("导入应用", systemImage: "square.and.arrow.down") {
                    importIPAIntoLibrary(url)
                }
            }
            if url.pathExtension.lowercased() == "zip" {
                Button("解压", systemImage: "archivebox") { extractArchive(url) }
            }
            Button("预览", systemImage: "eye") {
                previewURL = url
            }
            Button("重命名", systemImage: "pencil") {
                renameTarget = url
                renameName = url.lastPathComponent
            }
            Button("删除", systemImage: "trash", role: .destructive) { deleteTarget = url }
            Button("取消", systemImage: "xmark", role: .cancel) {}
        }
    }

    private func rowLabel(_ url: URL, folder: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: folder ? "folder.fill" : fileSymbol(url))
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(url.lastPathComponent)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(folder ? "文件夹" : fileSize(url))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if selectionMode {
                Image(systemName: selectedPaths.contains(url.path) ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(selectedPaths.contains(url.path) ? Color.accentColor : Color.secondary)
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var selectionActionBar: some View {
        HStack(spacing: 0) {
            actionBarButton("复制", systemImage: "doc.on.doc") { beginTransferForSelection(mode: .copy) }
            actionBarButton("移动", systemImage: "folder") { beginTransferForSelection(mode: .move) }
            actionBarButton("压缩", systemImage: "archivebox") {
                let selected = filteredItems.filter { selectedPaths.contains($0.path) }
                guard !selected.isEmpty else { return }
                createArchive(for: selected, archiveName: "压缩文件.zip")
                selectionMode = false
                selectedPaths.removeAll()
            }
            actionBarButton("删除", systemImage: "trash", tint: .red) { deleteSelectedItems() }
            actionBarButton("取消", systemImage: "xmark") {
                selectionMode = false
                selectedPaths.removeAll()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private var transferActionBar: some View {
        HStack(spacing: 12) {
            Text(transferState.mode == .copy ? "已复制 \(transferState.urls.count) 项" : "已选择移动 \(transferState.urls.count) 项")
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("取消") { transferState.urls.removeAll() }
                .font(.system(size: 14, weight: .medium))
            Button("粘贴") { performTransfer() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(Color.accentColor, in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial)
    }

    private func actionBarButton(_ title: String, systemImage: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.system(size: 17, weight: .medium))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(tint ?? Color.primary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func beginTransfer(_ urls: [URL], mode: SignlyFileTransferMode) {
        transferState.urls = urls
        transferState.mode = mode
    }

    private func beginTransferForSelection(mode: SignlyFileTransferMode) {
        let selected = filteredItems.filter { selectedPaths.contains($0.path) }
        guard !selected.isEmpty else { return }
        beginTransfer(selected, mode: mode)
        selectionMode = false
        selectedPaths.removeAll()
    }

    private func performTransfer() {
        guard !transferState.urls.isEmpty else { return }
        pendingTransferSources = transferState.urls
        processNextTransfer()
    }

    private func processNextTransfer() {
        while let source = pendingTransferSources.first {
            let destination = directory.appendingPathComponent(source.lastPathComponent)
            if source.standardizedFileURL == destination.standardizedFileURL {
                pendingTransferSources.removeFirst()
                transferState.urls = pendingTransferSources
                continue
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                transferConflict = source
                showTransferConflict = true
                return
            }
            do {
                try transferItem(source, to: destination)
                pendingTransferSources.removeFirst()
                transferState.urls = pendingTransferSources
            } catch {
                pendingTransferSources.removeAll()
                transferState.urls.removeAll()
                message = "操作失败：\(error.localizedDescription)"
                refresh()
                return
            }
        }
        transferState.urls.removeAll()
        refresh()
        message = transferState.mode == .copy ? "复制完成。" : "移动完成。"
    }

    private func resolveTransferConflict(_ choice: SignlyTransferConflictChoice) {
        guard let source = transferConflict else { return }
        transferConflict = nil
        showTransferConflict = false
        switch choice {
        case .cancel:
            pendingTransferSources.removeAll()
            transferState.urls.removeAll()
            message = "已取消剩余传输。"
            refresh()
        case .overwrite:
            let destination = directory.appendingPathComponent(source.lastPathComponent)
            do {
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try transferItem(source, to: destination)
                pendingTransferSources.removeFirst()
                transferState.urls = pendingTransferSources
                processNextTransfer()
            } catch {
                pendingTransferSources.removeAll()
                message = "操作失败：\(error.localizedDescription)"
                refresh()
            }
        case .rename:
            do {
                try transferItem(source, to: uniqueURL(for: source.lastPathComponent))
                pendingTransferSources.removeFirst()
                transferState.urls = pendingTransferSources
                processNextTransfer()
            } catch {
                pendingTransferSources.removeAll()
                message = "操作失败：\(error.localizedDescription)"
                refresh()
            }
        }
    }

    private func transferItem(_ source: URL, to destination: URL) throws {
        if transferState.mode == .copy {
            try FileManager.default.copyItem(at: source, to: destination)
        } else {
            try FileManager.default.moveItem(at: source, to: destination)
        }
    }

    private func deleteSelectedItems() {
        let targets = items.filter { selectedPaths.contains($0.path) }
        do {
            for url in targets { try FileManager.default.removeItem(at: url) }
            selectedPaths.removeAll()
            selectionMode = false
            refresh()
        } catch {
            message = "删除失败：\(error.localizedDescription)"
        }
    }

    private func toggleSelection(_ url: URL) {
        if selectedPaths.contains(url.path) { selectedPaths.remove(url.path) }
        else { selectedPaths.insert(url.path) }
    }

    /// Uses Signly's native package-import pipeline, matching the app-library import flow.
    private func importIPAIntoLibrary(_ url: URL) {
        let manager = DownloadManager.shared
        let id = "FeatherManualDownload_File_\(UUID().uuidString)"
        let download = manager.startArchive(from: url, id: id)
        do {
            try manager.handlePachageFile(url: url, dl: download)
            message = "已提交 IPA 导入：\(url.lastPathComponent)"
        } catch {
            manager.cancelDownload(download)
            message = "IPA 导入失败：\(error.localizedDescription)"
        }
    }

    private func importFiles(_ urls: [URL]) {
        var failures: [String] = []
        for source in urls {
            let accessed = source.startAccessingSecurityScopedResource()
            defer { if accessed { source.stopAccessingSecurityScopedResource() } }
            do {
                let destination = uniqueURL(for: source.lastPathComponent)
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        refresh()
        if !failures.isEmpty { message = failures.joined(separator: "\n") }
    }

    private func refresh() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            items = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsPackageDescendants]
            )
        } catch {
            message = "读取文件失败：\(error.localizedDescription)"
        }
    }

    private func uniqueURL(for name: String) -> URL {
        var candidate = directory.appendingPathComponent(name)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let base = candidate.deletingPathExtension().lastPathComponent
            let ext = candidate.pathExtension
            candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)")
            index += 1
        }
        return candidate
    }

    private func createItem(name rawName: String, text: String, mode: SignlyFileCreation) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\") else {
            message = "请输入有效名称。"
            return
        }
        let url = uniqueURL(for: name)
        do {
            switch mode {
            case .folder:
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            case .file:
                try Data(text.utf8).write(to: url, options: .atomic)
            }
            refresh()
        } catch {
            message = "新建失败：\(error.localizedDescription)"
        }
    }

    private func renameItem() {
        guard let source = renameTarget else { return }
        let name = renameName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\") else {
            message = "请输入有效名称。"
            return
        }
        let destination = directory.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            message = "同名文件或文件夹已存在。"
            return
        }
        do {
            try FileManager.default.moveItem(at: source, to: destination)
            renameTarget = nil
            refresh()
        } catch {
            message = "重命名失败：\(error.localizedDescription)"
        }
    }

    private func deleteItem() {
        guard let url = deleteTarget else { return }
        do {
            try FileManager.default.removeItem(at: url)
            deleteTarget = nil
            refresh()
        } catch {
            message = "删除失败：\(error.localizedDescription)"
        }
    }

    private func createArchive(for sources: [URL], archiveName: String) {
        guard !sources.isEmpty else { return }
        let output = uniqueURL(for: archiveName)
        do {
            try Zip.zipFiles(paths: sources, zipFilePath: output, password: nil, compression: ZipCompression.DefaultCompression, progress: nil)
            refresh()
            message = "压缩完成：\(output.lastPathComponent)"
        } catch {
            try? FileManager.default.removeItem(at: output)
            message = "压缩失败：\(error.localizedDescription)"
        }
    }

    private func extractArchive(_ source: URL) {
        let destination = uniqueURL(for: source.deletingPathExtension().lastPathComponent)
        do {
            try Zip.unzipFile(source, destination: destination, overwrite: false, password: nil)
            refresh()
            message = "解压完成：\(destination.lastPathComponent)"
        } catch {
            try? FileManager.default.removeItem(at: destination)
            message = "解压失败：\(error.localizedDescription)"
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private func fileSize(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func fileSymbol(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "zip", "ipa": return "doc.zipper"
        case "pdf": return "doc.richtext"
        case "jpg", "jpeg", "png", "heic", "gif": return "photo"
        case "mp4", "mov", "m4v": return "video"
        case "mp3", "m4a", "wav": return "waveform"
        case "txt", "md", "rtf": return "doc.text"
        case "json", "plist", "xml": return "curlybraces"
        default: return "doc"
        }
    }
}

private enum SignlyFileSortMode: String, CaseIterable, Identifiable {
    case name, date, size
    var id: String { rawValue }
    var title: String {
        switch self {
        case .name: return "名称"
        case .date: return "修改日期"
        case .size: return "大小"
        }
    }
}

private final class SignlyFilesTransferState: ObservableObject {
    @Published var urls: [URL] = []
    @Published var mode: SignlyFileTransferMode = .copy
}

private enum SignlyFileTransferMode {
    case copy, move
}

private enum SignlyTransferConflictChoice {
    case overwrite, rename, cancel
}

private enum SignlyFileCreation: String, Identifiable {
    case folder, file
    var id: String { rawValue }
    var title: String { self == .folder ? "新建文件夹" : "新建文件" }
}

private struct SignlyFileCreateSheet: View {
    @Environment(\.dismiss) private var dismiss
    let mode: SignlyFileCreation
    let onCreate: (String, String) -> Void
    @State private var name = ""
    @State private var contents = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField(mode == .folder ? "文件夹名称" : "文件名称（可包含扩展名）", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if mode == .file {
                    Section("文件内容") {
                        TextEditor(text: $contents).frame(minHeight: 120)
                    }
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        onCreate(name, contents)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct SignlyDocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            // Match APP: cancellation is not a completed import operation.
        }
    }
}
