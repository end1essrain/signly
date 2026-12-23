import SwiftUI
import UniformTypeIdentifiers

struct FilesView: View {
    @State private var items: [URL] = []
    @State private var importing = false
    @State private var creatingFolder = false
    @State private var folderName = ""
    @State private var errorMessage: String?
    private var root: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Files", isDirectory: true) }

    var body: some View {
        NavigationStack {
            List {
                ForEach(items, id: \.path) { url in
                    HStack {
                        Image(systemName: (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? "folder.fill" : "doc")
                            .foregroundStyle(.secondary)
                        Text(url.lastPathComponent)
                        Spacer()
                        if !((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false) {
                            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { delete(url) } label: { Label("删除", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle("文件")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("导入文件", systemImage: "square.and.arrow.down") { importing = true }
                        Button("新建文件夹", systemImage: "folder.badge.plus") { creatingFolder = true }
                    } label: { Image(systemName: "plus").fontWeight(.bold) }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                do {
                    for source in try result.get() {
                        let access = source.startAccessingSecurityScopedResource()
                        defer { if access { source.stopAccessingSecurityScopedResource() } }
                        let destination = uniqueURL(source.lastPathComponent)
                        try FileManager.default.copyItem(at: source, to: destination)
                    }
                    refresh()
                } catch { errorMessage = error.localizedDescription }
            }
            .alert("新建文件夹", isPresented: $creatingFolder) {
                TextField("文件夹名称", text: $folderName)
                Button("取消", role: .cancel) { folderName = "" }
                Button("创建") {
                    let name = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    do { try FileManager.default.createDirectory(at: root.appendingPathComponent(name, isDirectory: true), withIntermediateDirectories: false); refresh() }
                    catch { errorMessage = error.localizedDescription }
                    folderName = ""
                }
            }
            .alert("文件操作失败", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("好", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
            .onAppear(perform: refresh)
        }
    }
    private func refresh() {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            items = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        } catch { errorMessage = error.localizedDescription }
    }
    private func uniqueURL(_ name: String) -> URL {
        var candidate = root.appendingPathComponent(name)
        let ext = candidate.pathExtension
        let stem = candidate.deletingPathExtension().lastPathComponent
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = root.appendingPathComponent("\(stem) \(index)").appendingPathExtension(ext)
            index += 1
        }
        return candidate
    }
    private func delete(_ url: URL) {
        do { try FileManager.default.removeItem(at: url); refresh() }
        catch { errorMessage = error.localizedDescription }
    }
}