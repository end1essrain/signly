import SwiftUI
import UniformTypeIdentifiers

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
                Text(searchText.isEmpty ? "文件夹为空" : "没有找到文件").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 32)
            }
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
                            Label(url.lastPathComponent, systemImage: "doc")
                            Spacer()
                            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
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
            }
        }
        .listStyle(.insetGrouped)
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
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            do {
                for source in try result.get() {
                    let access = source.startAccessingSecurityScopedResource()
                    defer { if access { source.stopAccessingSecurityScopedResource() } }
                    try FileManager.default.copyItem(at: source, to: uniqueURL(source.lastPathComponent))
                }
                refresh()
            } catch { errorMessage = error.localizedDescription }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                Form {
                    TextField(isFolder ? "文件夹名称" : "文件名称", text: $newName)
                    if !isFolder {
                        TextEditor(text: $newContents).frame(minHeight: 180)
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

    private func refresh() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            items = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        } catch { errorMessage = error.localizedDescription }
    }

    private func uniqueURL(_ name: String) -> URL {
        var candidate = directory.appendingPathComponent(name)
        let ext = candidate.pathExtension
        let stem = candidate.deletingPathExtension().lastPathComponent
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stem) \(index)").appendingPathExtension(ext)
            index += 1
        }
        return candidate
    }

    private func createItem() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let url = uniqueURL(name)
        do {
            if isFolder {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            } else {
                try Data(newContents.utf8).write(to: url, options: .withoutOverwriting)
            }
            creating = false
            refresh()
        } catch { errorMessage = error.localizedDescription }
    }

    private func remove(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
            refresh()
        } catch { errorMessage = error.localizedDescription }
    }
}
