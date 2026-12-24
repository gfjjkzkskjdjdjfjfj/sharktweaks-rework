// SPDX-License-Identifier: GPL-3.0-only
//
//  IconThemeRepoBrowser.swift
//  Adapted from Mikasa-san/Samae (GPL-3.0) for SharkTweaksRework.
//  Online Cowabunga-format icon theme repos (.zip) with a custom JSON URL,
//  grid/list views, and on-device saving of downloaded themes.
//

import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers
import ZIPFoundation

// MARK: - Model

struct IconTheme: Codable, Identifiable, Hashable {
    let name: String
    let description: String?
    let url: String
    let preview: String?
    let version: String?
    struct Contact: Codable, Hashable { let Twitter: String?; let GitHub: String? }
    let contact: Contact?

    var id: String { name }

    /// Developer handle to credit (Twitter preferred, then GitHub).
    var authorHandle: String? {
        if let t = contact?.Twitter, !t.trimmingCharacters(in: .whitespaces).isEmpty { return t }
        if let g = contact?.GitHub, !g.trimmingCharacters(in: .whitespaces).isEmpty { return g }
        return nil
    }
    var authorIsTwitter: Bool { !(contact?.Twitter ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    /// Tappable profile URL built from the handle (bare handle, @handle, or URL).
    var authorURL: URL? {
        func normalize(_ raw: String, host: String) -> URL? {
            let v = raw.trimmingCharacters(in: .whitespaces)
            if v.isEmpty { return nil }
            if v.hasPrefix("http://") || v.hasPrefix("https://") { return URL(string: v) }
            let handle = v.hasPrefix("@") ? String(v.dropFirst()) : v
            return URL(string: "https://\(host)/\(handle)")
        }
        if let t = contact?.Twitter, let u = normalize(t, host: "x.com") { return u }
        if let g = contact?.GitHub, let u = normalize(g, host: "github.com") { return u }
        return nil
    }
}

// MARK: - Saved themes on disk

enum ThemeStorage {
    static let defaultRepoURL = "https://raw.githubusercontent.com/sourcelocation/Cowabunga-theme-repo/refs/heads/main/icon-themes.json"

    static func dir() -> URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SharkTweaks/SavedThemes/icon", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func saved() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: dir(), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    @discardableResult
    static func save(_ src: URL, name: String) throws -> URL {
        let ext = src.pathExtension.isEmpty ? "zip" : src.pathExtension
        let safe = name.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        let dest = dir().appendingPathComponent("\(safe.isEmpty ? "theme" : safe).\(ext)")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: src, to: dest)
        return dest
    }

    static func delete(_ url: URL) { try? FileManager.default.removeItem(at: url) }
}

// MARK: - Repo service + theme reading

enum IconThemeRepo {
    static let defaultRepoURL = ThemeStorage.defaultRepoURL

    static func savedCustomURL() -> String {
        UserDefaults.standard.string(forKey: "sharktweaks.icon.repoURL") ?? ""
    }
    static func setCustomURL(_ value: String) {
        UserDefaults.standard.set(value, forKey: "sharktweaks.icon.repoURL")
    }

    static func fetch(from urlString: String) async throws -> (themes: [IconTheme], base: URL) {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw IconThemeError.invalidInput("Некорректный URL репозитория.")
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            throw IconThemeError.io("Не удалось загрузить репозиторий.")
        }
        let themes = try JSONDecoder().decode([IconTheme].self, from: data)
        return (themes, url.deletingLastPathComponent())
    }

    static func absoluteURL(_ relative: String, base: URL) -> URL? {
        if let direct = URL(string: relative), direct.scheme != nil { return direct }
        return URL(string: relative, relativeTo: base)?.absoluteURL
    }

    /// Downloads a theme file to a temporary location.
    static func download(from url: URL) async throws -> URL {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            throw IconThemeError.io("Не удалось скачать тему.")
        }
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension.isEmpty ? "dat" : url.pathExtension)
        try data.write(to: dest, options: .atomic)
        return dest
    }

    // MARK: Icon extraction (.zip / theme folder)

    static func icons(fromZipAt zipURL: URL) throws -> [IconImport] {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: out) }
        do { try FileManager.default.unzipItem(at: zipURL, to: out) }
        catch { throw IconThemeError.io("Не удалось открыть архив темы.") }
        return try icons(fromFolder: out, scoped: false)
    }

    static func icons(fromFolder folder: URL, scoped: Bool = true) throws -> [IconImport] {
        let stop = scoped ? folder.startAccessingSecurityScopedResource() : false
        defer { if stop { folder.stopAccessingSecurityScopedResource() } }

        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            throw IconThemeError.io("Не удалось прочитать папку.")
        }
        var seen = Set<String>()
        var result: [IconImport] = []
        for case let file as URL in walker {
            guard file.pathExtension.lowercased() == "png",
                  let bundleID = bundleID(fromFileName: file.lastPathComponent),
                  seen.insert(bundleID.lowercased()).inserted,
                  let png = render(file) else { continue }
            result.append(IconImport(id: bundleID, title: IconThemeStore.friendlyName(for: bundleID), png: png))
        }
        guard !result.isEmpty else {
            throw IconThemeError.invalidInput("В папке не найдено иконок с именами Bundle ID.")
        }
        return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func bundleID(fromFileName name: String) -> String? {
        var base = (name as NSString).deletingPathExtension.trimmingCharacters(in: .whitespaces)
        for suffix in ["-large", "@3x", "@2x"] where base.hasSuffix(suffix) {
            base = String(base.dropLast(suffix.count)); break
        }
        base = base.trimmingCharacters(in: .whitespaces)
        return IconLayout.validBundleID(base) ? base : nil
    }

    static func render(_ fileURL: URL) -> Data? {
        autoreleasepool {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 512,
            ]
            guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return IconImage.png(from: UIImage(cgImage: cg), size: CGSize(width: 256, height: 256))
        }
    }
}

// MARK: - Theme browser (grid / list + saved)

struct ThemeRepoBrowser: View {
    let onIcons: ([IconImport]) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("sharktweaks.icon.repoGrid") private var gridMode = true
    @State private var repoURL: String
    @State private var themes: [IconTheme] = []
    @State private var base: URL?
    @State private var loading = false
    @State private var working: String?
    @State private var error: String?
    @State private var savedURLs: [URL] = []

    init(onIcons: @escaping ([IconImport]) -> Void) {
        self.onIcons = onIcons
        let saved = IconThemeRepo.savedCustomURL()
        _repoURL = State(initialValue: saved.isEmpty ? ThemeStorage.defaultRepoURL : saved)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "link")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                        TextField("URL JSON репозитория", text: $repoURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 13, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if !repoURL.isEmpty {
                            Button {
                                repoURL = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task { await load() }
                        } label: {
                            HStack(spacing: 6) {
                                if loading {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "arrow.down.circle.fill")
                                }
                                Text("Загрузить").fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(loading || repoURL.trimmingCharacters(in: .whitespaces).isEmpty)

                        Button {
                            if let s = UIPasteboard.general.string {
                                repoURL = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Вставить")
                    }

                    Button {
                        repoURL = ThemeStorage.defaultRepoURL
                        IconThemeRepo.setCustomURL("")
                        Task { await load() }
                    } label: {
                        Label("Сбросить на встроенный источник", systemImage: "arrow.uturn.backward")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Label("Источник тем", systemImage: "shippingbox")
                } footer: {
                    Text("Вставь URL JSON в формате Cowabunga или используй встроенный репозиторий.")
                }
        .oceanSection()

                if let error { Text(error).foregroundStyle(.red) }

                if !savedURLs.isEmpty {
                    Section {
                        ForEach(savedURLs, id: \.self) { url in
                            Button { Task { await useSaved(url) } } label: {
                                Label(url.deletingPathExtension().lastPathComponent, systemImage: "arrow.down.doc")
                            }
                            .disabled(working != nil)
                        }
                        .onDelete { idx in
                            for i in idx { ThemeStorage.delete(savedURLs[i]) }
                            savedURLs = ThemeStorage.saved()
                        }
                    } header: {
                        Label("Сохранённые", systemImage: "tray.full")
                    }
        .oceanSection()
                }

                Section {
                    if loading && themes.isEmpty {
                        HStack { ProgressView(); Text("Загрузка тем…") }
                    } else if gridMode {
                        gridContent
                    } else {
                        listContent
                    }
                } header: {
                    Text("Онлайн")
                }
        .oceanSection()
            }
        .oceanScreen()
            .navigationTitle("Темы иконок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation { gridMode.toggle() }
                    } label: {
                        Image(systemName: gridMode ? "list.bullet" : "square.grid.2x2")
                    }
                }
            }
            .overlay {
                if let working {
                    VStack(spacing: 10) { ProgressView(); Text(working).font(.footnote).foregroundStyle(.secondary) }
                        .padding(20).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .task {
                savedURLs = ThemeStorage.saved()
                if themes.isEmpty { await load() }
            }
        }
    }

    private var gridContent: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(themes) { theme in
                VStack(alignment: .leading, spacing: 6) {
                    Button { Task { await pick(theme) } } label: {
                        preview(theme).frame(height: 150).frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .disabled(working != nil)
                    Text(theme.name).font(.subheadline).lineLimit(1).foregroundStyle(.primary)
                    authorCredit(theme)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var listContent: some View {
        ForEach(themes) { theme in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    preview(theme).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(theme.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                        if let d = theme.description, !d.isEmpty {
                            Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.tint).imageScale(.large)
                }
                .contentShape(Rectangle())
                .onTapGesture { if working == nil { Task { await pick(theme) } } }
                authorCredit(theme)
            }
        }
    }

    @ViewBuilder
    private func authorCredit(_ theme: IconTheme) -> some View {
        if let handle = theme.authorHandle, let url = theme.authorURL {
            let shown = theme.authorIsTwitter
                ? (handle.hasPrefix("@") ? handle : "@\(handle)")
                : handle
            Link(destination: url) {
                Label(shown, systemImage: theme.authorIsTwitter ? "at" : "chevron.left.forwardslash.chevron.right")
                    .font(.caption2).foregroundStyle(.tint).lineLimit(1)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func preview(_ theme: IconTheme) -> some View {
        if let p = theme.preview, let b = base, let url = IconThemeRepo.absoluteURL(p, base: b) {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { Color(.secondarySystemFill) }
            }
        } else {
            ZStack { Color(.secondarySystemFill); Image(systemName: "paintpalette").foregroundStyle(.secondary) }
        }
    }

    // MARK: Actions

    private func load() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let trimmed = repoURL.trimmingCharacters(in: .whitespaces)
            let (list, baseURL) = try await IconThemeRepo.fetch(from: trimmed)
            themes = list; base = baseURL
            IconThemeRepo.setCustomURL(trimmed == ThemeStorage.defaultRepoURL ? "" : trimmed)
        } catch { self.error = error.localizedDescription }
    }

    private func pick(_ theme: IconTheme) async {
        guard let b = base, let url = IconThemeRepo.absoluteURL(theme.url, base: b) else {
            error = "У этой темы нет корректной ссылки для скачивания."; return
        }
        working = "Скачивание \(theme.name)…"
        defer { working = nil }
        do {
            let tmp = try await IconThemeRepo.download(from: url)
            let saved = try ThemeStorage.save(tmp, name: theme.name)
            try? FileManager.default.removeItem(at: tmp)
            savedURLs = ThemeStorage.saved()
            try await handle(saved)
        } catch { self.error = error.localizedDescription }
    }

    private func useSaved(_ url: URL) async {
        working = "Загрузка…"
        defer { working = nil }
        do { try await handle(url) }
        catch { self.error = error.localizedDescription }
    }

    private func handle(_ fileURL: URL) async throws {
        let icons = try await Task.detached(priority: .userInitiated) {
            try IconThemeRepo.icons(fromZipAt: fileURL)
        }.value
        onIcons(icons)
        dismiss()
    }
}
