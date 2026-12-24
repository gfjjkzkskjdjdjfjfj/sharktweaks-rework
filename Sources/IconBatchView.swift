// SPDX-License-Identifier: GPL-3.0-only
// Adapted from Mikasa-san/Samae (GPL-3.0) for SharkTweaksRework.
// Preview PNGs named after bundle identifiers before applying a theme.
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

struct IconImport: Identifiable {
    let id: String
    var title: String
    let png: Data

    /// Downsample while the picker URL is scoped. Keep only the rendered icon in memory.
    static func read(_ urls: [URL], titles: [String: String]) throws -> [IconImport] {
        var seen = Set<String>()
        var icons: [IconImport] = []
        for url in urls {
            try Task.checkCancellation()
            let id = url.deletingPathExtension().lastPathComponent
            guard IconLayout.validBundleID(id), seen.insert(id.lowercased()).inserted else {
                throw IconThemeError.invalidInput("Некорректный или повторяющийся Bundle ID · \(id)")
            }
            let png = try autoreleasepool {
                let scoped = url.startAccessingSecurityScopedResource()
                defer {
                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                ]
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      CGImageSourceGetType(source) as String? == UTType.png.identifier,
                      let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                      let data = IconImage.png(from: UIImage(cgImage: cg), size: CGSize(width: 256, height: 256)) else {
                    throw IconThemeError.invalidInput("Не удалось прочитать PNG · \(url.lastPathComponent)")
                }
                return data
            }
            let title = titles[id] ?? IconThemeStore.friendlyName(for: id)
            icons.append(IconImport(id: id, title: title, png: png))
        }
        return icons
    }
}

struct IconBatchView: View {
    @ObservedObject var model: IconThemeModel
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var pickingFolder = false
    @State private var showRepo = false
    @State private var reading = false
    @State private var icons: [IconImport] = []
    @State private var hideOriginal = true
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Обзор репозитория тем") {
                        showRepo = true
                    }
                    .disabled(reading)
                    Button("Импорт темы из папки") {
                        pickingFolder = true
                    }
                    .disabled(reading)
                    Button("Выбрать PNG-файлы") {
                        picking = true
                    }
                    .disabled(reading)
                    if reading {
                        ProgressView()
                    }
                    Toggle("Скрыть оригинал и заменить на месте", isOn: $hideOriginal)
                } footer: {
                    Text("Выбери онлайн-тему, папку с файлами по Bundle ID (например com.apple.Maps-large.png) или отдельные PNG. Проверь названия перед применением.")
                }
        .oceanSection()
                if let failure {
                    Text(failure).foregroundStyle(.red)
                }
                ForEach($icons) { $icon in
                    HStack {
                        IconThumb(data: icon.png)
                        VStack(alignment: .leading) {
                            TextField("Название", text: $icon.title)
                            Text(icon.id).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    icons.remove(atOffsets: offsets)
                }
            }
        .oceanScreen()
            .navigationTitle("Импорт темы иконок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить (\(icons.count))") {
                        let selected = icons
                        let hide = hideOriginal
                        dismiss()
                        Task {
                            await model.applyBatch(selected, hideOriginal: hide)
                        }
                    }
                    .disabled(reading || model.busy || icons.isEmpty || icons.contains {
                        $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    })
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.png], allowsMultipleSelection: true) { result in
                reading = true
                icons = []
                failure = nil
                var titles: [String: String] = [:]
                for record in model.records {
                    titles[record.bundleID] = record.title
                }
                let existing = titles
                Task {
                    defer { reading = false }
                    do {
                        let urls = try result.get()
                        icons = try await Task.detached(priority: .userInitiated) {
                            try IconImport.read(urls, titles: existing)
                        }.value
                    } catch {
                        failure = error.localizedDescription
                    }
                }
            }
            .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
                switch result {
                case .failure(let error):
                    failure = error.localizedDescription
                case .success(let urls):
                    guard let url = urls.first else { return }
                    readFolder(url)
                }
            }
            .sheet(isPresented: $showRepo) {
                ThemeRepoBrowser { imported in
                    icons = imported
                    failure = nil
                }
            }
        }
    }

    private func readFolder(_ url: URL) {
        reading = true
        icons = []
        failure = nil
        Task {
            defer { reading = false }
            do {
                icons = try await Task.detached(priority: .userInitiated) {
                    try IconThemeRepo.icons(fromFolder: url)
                }.value
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
