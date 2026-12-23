import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct FilesView: View {
    private var root: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Files", isDirectory: true)
    }

    var body: some View {
        NavigationStack {
            FilesDirectoryView(directory: root, isRoot: true)
        }
    }
}

private struct FilesDirectoryView: View {
    let directory: URL
    var isRoot = false

    @State private var items: [URL] = []
    @State private var searchText = ""
    @State private var importing = false
    @State private var creating = false
    @State private var isFolder = false
    @State private var newName = ""
    @State private var newContents = ""
    @State private var errorMessage: String?

    private var filteredItems: [URL] {
        items.filter { searchText.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        List {
            if filteredItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "folder")
                        .font(.system(size: 38, weight: .regular))
                        .foregroundStyle(.secondary)
                    Text(searchText.isEmpty ? "文件夹为空" : "没有找到文件")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                    if searchText.isEmpty {
                        Text("点击右上角 + 号导入文件 或新建文件和文件夹")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 44)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                ForEach(filteredItems, id: \.path) { url in
                    let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    Group {
                        if isDirectory {
                            NavigationLink {
                                FilesDirectoryView(directory: url)
                            } label: {
                                Label(url.lastPathComponent, systemImage: "folder.fill")
                            }
                        } else {
                            HStack {
                                Label(url.lastPathComponent, systemImage: fileIcon(for: url))
                                Spacer()
                                ShareLink(item: url) {
                                    Image(systemName: "square.and.arrow.up")
                                }
                            }
                        }
                    }
                    .contextMenu {
                        if !isDirectory {
                            ShareLink(item: url) { Label("分享", systemImage: "square.and.arrow.up") }
                        }
                        Button("删除", systemImage: "trash", role: .destructive) { remove(url) }
                    }
                    .swipeActions {
                        Button(role: .destructive) { remove(url) } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .navigationTitle(isRoot ? "文件" : directory.lastPathComponent)
        .searchable(text: $searchText, prompt: "搜索文件")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("导入文件", systemImage: "square.and.arrow.down") { importing = true }
                    Button("新建文件", systemImage: "doc.badge.plus") {
                        isFolder = false
                        newName = ""
                        newContents = ""
                        creating = true
                    }
                    Button("新建文件夹", systemImage: "folder.badge.plus") {
                        isFolder = true
                        newName = ""
                        newContents = ""
                        creating = true
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .bold))
                }
            }
        }
        // UIDocumentPicker creates an app-owned copy before returning URLs.
        // This avoids the security-scoped URL access failure seen with fileImporter.
        .sheet(isPresented: $importing) {
            SignlyDocumentPicker { urls in
                importing = false
                importFiles(urls)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                Form {
                    TextField(isFolder ? "文件夹名称" : "文件名称", text: $newName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !isFolder {
                        Section("文件内容") {
                            TextEditor(text: $newContents).frame(minHeight: 160)
                        }
                    }
                }
                .navigationTitle(isFolder ? "新建文件夹" : "新建文件")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { creating = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("创建") { createItem() }
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents(isFolder ? [.medium] : [.medium, .large])
        }
        .alert("文件操作失败", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear(perform: refresh)
    }

    private func importFiles(_ urls: [URL]) {
        var failures: [String] = []
        for source in urls {
            do {
                let destination = uniqueURL(source.lastPathComponent)
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        refresh()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n") }
    }

    private func refresh() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            items = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ).sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func uniqueURL(_ name: String) -> URL {
        var candidate = directory.appendingPathComponent(name)
        let ext = candidate.pathExtension
        let stem = candidate.deletingPathExtension().lastPathComponent
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            candidate = directory.appendingPathComponent(next)
            index += 1
        }
        return candidate
    }

    private func createItem() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\") else { return }
        do {
            let url = uniqueURL(name)
            if isFolder {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            } else {
                try Data(newContents.utf8).write(to: url, options: .atomic)
            }
            creating = false
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func fileIcon(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "ipa", "zip": return "doc.zipper"
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "heic", "gif": return "photo"
        case "mp4", "mov": return "video"
        case "txt", "md", "rtf": return "doc.text"
        default: return "doc"
        }
    }
}

private struct SignlyDocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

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

        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !urls.isEmpty else { return }
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick([])
        }
    }
}
