// SPDX-License-Identifier: GPL-3.0-only
//
//  PosterStore.swift
//  PosterBoard (.tendies) wallpaper engine, adapted from Mikasa-san/Samae
//  (GPL-3.0) for SharkTweaksRework.
//
//  Applies .tendies wallpaper packs to PosterBoard's descriptor store on
//  iOS 26/27. All protected I/O goes through PosterAccess (hotd0g).
//

import Foundation
import ZIPFoundation
import CryptoKit
import Darwin

enum PosterError: LocalizedError {
    case containerNotFound
    case notArchive(URL)
    case invalidArchive(URL, String)
    case noDescriptors(URL)

    var errorDescription: String? {
        switch self {
        case .containerNotFound:
            return "Не удалось найти контейнер PosterBoard. Проверьте, что hotd0g работает (Try → hotd0g)."
        case .notArchive(let url):
            return "\(url.lastPathComponent) не является корректным .tendies архивом."
        case .invalidArchive(let url, let reason):
            return "\(url.lastPathComponent): ошибка архива — \(reason)"
        case .noDescriptors(let url):
            return "В \(url.lastPathComponent) не найдено дескрипторов обоев."
        }
    }
}

enum PosterStore {
    struct Report { let written: Int }

    struct InstalledWallpaper: Identifiable, Codable, Equatable {
        let id: String
        let ext: String
        var name: String
        var date: Date
    }

    private static let fm = FileManager.default

    private static var manifestURL: URL {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("SharkTweaks", isDirectory: true)
                   .appendingPathComponent("poster-installed.json")
    }

    static func installedWallpapers() -> [InstalledWallpaper] {
        guard let data = try? Data(contentsOf: manifestURL),
              let list = try? JSONDecoder().decode([InstalledWallpaper].self, from: data)
        else { return [] }
        return list.sorted { $0.date > $1.date }
    }

    private static func saveManifest(_ list: [InstalledWallpaper]) {
        let dir = manifestURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }

    private static func recordInstalled(_ entries: [InstalledWallpaper]) {
        guard !entries.isEmpty else { return }
        var list = installedWallpapers()
        for e in entries {
            list.removeAll { $0.id == e.id }
            list.append(e)
        }
        saveManifest(list)
    }

    // PosterBoard provider extensions (same as Samae).
    static let collectionsExt = "com.apple.WallpaperKit.CollectionsPoster"
    static let collectionsModernExt = "com.apple.Posters.CollectionsPosterApp"
    static let photosExt = "com.apple.PhotosUIPrivate.PhotosPosterProvider"
    static let mercuryExt = "com.apple.MercuryPoster"
    private static let extVersion = "61"

    private static let containerRoots = [
        "/private/var/mobile/Containers/Data/Application",
        "/private/var/mobile/Containers/Data/InternalDaemon",
        "/private/var/mobile/Containers/Data/PluginKitPlugin",
    ]

    private static func dataStoreRoot(container: URL) -> URL {
        container.appendingPathComponent("Library")
            .appendingPathComponent("Application Support")
            .appendingPathComponent("PRBPosterExtensionDataStore")
    }

    private static func extensionsRoot(container: URL) -> URL {
        dataStoreRoot(container: container)
            .appendingPathComponent(extVersion)
            .appendingPathComponent("Extensions")
    }

    private static func resolvedExtensionsRoot(container: URL) -> URL {
        let store = dataStoreRoot(container: container)
        let preferred = store.appendingPathComponent(extVersion).appendingPathComponent("Extensions")
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: preferred.path, isDirectory: &isDir), isDir.boolValue {
            return preferred
        }
        if let entries = try? fm.contentsOfDirectory(at: store, includingPropertiesForKeys: [.isDirectoryKey], options: []) {
            let numeric = entries.filter {
                Int($0.lastPathComponent) != nil &&
                (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            for entry in numeric.reversed() {
                let ext = entry.appendingPathComponent("Extensions")
                if fm.fileExists(atPath: ext.path, isDirectory: &isDir), isDir.boolValue {
                    return ext
                }
            }
        }
        return preferred
    }

    private static func hasPosterDataStore(_ container: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: dataStoreRoot(container: container).path, isDirectory: &isDir) && isDir.boolValue
    }

    static func findContainer(log: (String) -> Void = { _ in }) throws -> URL {
        guard PosterAccess.connect() else {
            throw NSError(domain: "PosterAccess", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "hotd0g XPC connect failed. Включите «Использовать ИД пакета LiveContainer» и проверьте Try → hotd0g."
            ])
        }
        for root in containerRoots {
            guard PosterAccess.grant(root) else { continue }
            let rootURL = URL(fileURLWithPath: root, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(
                at: rootURL, includingPropertiesForKeys: [.isDirectoryKey], options: []
            ) else { continue }

            // Fast pass: if the root token covers descendants, no extra grants needed.
            for child in children {
                guard (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                if hasPosterDataStore(child) {
                    PosterAccess.grant(child.path)
                    log("found PosterBoard container: \(child.lastPathComponent)")
                    return child
                }
            }

            // Fallback pass: grant each child container individually (Photo traversal
            // into another app's container) in case the root token is not recursive.
            for child in children {
                guard (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                guard PosterAccess.grant(child.path) else { continue }
                if hasPosterDataStore(child) {
                    log("found PosterBoard container (per-container grant): \(child.lastPathComponent)")
                    return child
                }
            }
        }
        throw PosterError.containerNotFound
    }

    @discardableResult
    static func apply(at urls: [URL], log: (String) -> Void = { _ in }) throws -> Report {
        let container = try findContainer(log: log)
        var written = 0

        for url in urls {
            let packName = url.deletingPathExtension().lastPathComponent
            let unzipDir = try unzip(url, log: log)
            defer { try? fm.removeItem(at: unzipDir) }

            // Old .tendies packs need the Clownfish depth-layer fix before
            // PosterBoard will accept them on iOS 26/27 (same fix as Swiss Knife).
            // Like Swiss Knife, a depth-fix failure is non-fatal so unusual
            // collection packs can still be installed unchanged.
            do {
                let fixedLayers = try PosterDepthFix.apply(to: unzipDir)
                if fixedLayers > 0 { log("fixed \(fixedLayers) depth layer(s)") }
            } catch {
                log("depth fix skipped: \(error.localizedDescription)")
            }

            let descriptors = try findDescriptors(in: unzipDir)
            guard !descriptors.isEmpty else { throw PosterError.noDescriptors(url) }

            for (ext, folders) in descriptors {
                for folder in folders where !isJunk(folder) && isDirectory(folder) {
                    let name = ext == mercuryExt ? folder.lastPathComponent : stableName(for: folder)
                    if ext != mercuryExt { randomizeID(in: folder) }
                    // Write only to the provider selected by the pack type, like
                    // Swiss Knife. Mirroring legacy collections into the modern
                    // Posters.CollectionsPosterApp provider can break PosterBoard
                    // on iOS 27.2.
                    try writeDescriptor(at: folder, container: container, ext: ext, name: name)
                    log("wrote descriptor from \(folder.lastPathComponent) → \(ext) [\(name)]")
                    written += 1
                    let used = installedWallpapers().filter { $0.name.hasPrefix(packName) }.count
                    let label = used == 0 ? packName : "\(packName) (\(used + 1))"
                    // Persist each descriptor immediately so a failure later in
                    // the batch never leaves undeletable wallpapers behind.
                    recordInstalled([InstalledWallpaper(id: name, ext: ext, name: label, date: Date())])
                }
            }
        }
        return Report(written: written)
    }

    /// Removes one installed wallpaper from every provider it was written to.
    static func remove(_ item: InstalledWallpaper, log: (String) -> Void = { _ in }) throws {
        let container = try findContainer(log: log)
        var exts = [item.ext]
        if item.ext == collectionsExt { exts.append(collectionsModernExt) }
        if item.ext == collectionsModernExt { exts.append(collectionsExt) }
        for ext in Set(exts) {
            let dir = resolvedExtensionsRoot(container: container)
                .appendingPathComponent(ext)
                .appendingPathComponent("descriptors")
                .appendingPathComponent(item.id)
            _ = PosterAccess.grant(dir.path)
            if fm.fileExists(atPath: dir.path) { try removeTree(at: dir) }
        }
        var list = installedWallpapers()
        list.removeAll { $0.id == item.id }
        saveManifest(list)
        log("removed wallpaper \(item.name) [\(item.id)]")
    }

    /// Removes every wallpaper recorded in our manifest (does not touch stock or
    /// wallpapers installed by other tools).
    static func removeAllInstalled(log: (String) -> Void = { _ in }) throws {
        let items = installedWallpapers()
        guard !items.isEmpty else { return }
        let container = try findContainer(log: log)
        for item in items {
            var exts = [item.ext]
            if item.ext == collectionsExt { exts.append(collectionsModernExt) }
            if item.ext == collectionsModernExt { exts.append(collectionsExt) }
            for ext in Set(exts) {
                let dir = resolvedExtensionsRoot(container: container)
                    .appendingPathComponent(ext)
                    .appendingPathComponent("descriptors")
                    .appendingPathComponent(item.id)
                _ = PosterAccess.grant(dir.path)
                if fm.fileExists(atPath: dir.path) { try removeTree(at: dir) }
            }
            log("removed wallpaper \(item.name) [\(item.id)]")
        }
        saveManifest([])
    }

    // MARK: - Archive handling (sandbox temp dir)

    private static func unzip(_ url: URL, log: (String) -> Void) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count >= 4,
              data[0] == 0x50, data[1] == 0x4B else {
            throw PosterError.notArchive(url)
        }
        let dest = fm.temporaryDirectory.appendingPathComponent("Poster-\(UUID().uuidString)")
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        do {
    try fm.unzipItem(at: url, to: dest)

    // ZIP may contain directories with permissions 0600.
    // Restore directory traversal permissions after extraction.
    if let enumerator = fm.enumerator(
        at: dest,
        includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
        options: []
    ) {
        for case let item as URL in enumerator {
            let values = try item.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )

            guard values.isDirectory == true,
                  values.isSymbolicLink != true else {
                continue
            }

            guard chmod(item.path, 0o755) == 0 else {
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(errno),
                    userInfo: [
                        NSFilePathErrorKey: item.path,
                        NSLocalizedDescriptionKey:
                            "Не удалось исправить права каталога"
                    ]
                )
            }
        }
    }

    guard chmod(dest.path, 0o755) == 0 else {
        throw NSError(
            domain: NSPOSIXErrorDomain,
            code: Int(errno),
            userInfo: [NSFilePathErrorKey: dest.path]
        )
    }
} catch {
    try? fm.removeItem(at: dest)
    throw PosterError.invalidArchive(url, String(describing: error))
}
        let removed = purgeJunk(in: dest)
        log("unpacked \(url.lastPathComponent) (\(data.count) bytes)"
            + (removed > 0 ? ", removed \(removed) junk file(s)" : ""))
        return dest
    }

    static func isJunk(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        switch name.lowercased() {
        case ".ds_store", "__macosx", ".localized", "thumbs.db", "desktop.ini",
             ".spotlight-v100", ".trashes", ".fseventsd", ".apdisk":
            return true
        default:
            return name.hasPrefix("._")
        }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    @discardableResult
    private static func purgeJunk(in root: URL) -> Int {
        var junk: [URL] = []
        if let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: []) {
            for case let item as URL in walker where isJunk(item) {
                junk.append(item)
                if isDirectory(item) { walker.skipDescendants() }
            }
        }
        var removed = 0
        for item in junk where (try? fm.removeItem(at: item)) != nil { removed += 1 }
        return removed
    }

    private static func unwrap(_ root: URL) -> URL {
        var current = root
        for _ in 0..<4 {
            let items = ((try? fm.contentsOfDirectory(at: current, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? [])
                .filter { !isJunk($0) }
            guard items.count == 1, let only = items.first, isDirectory(only) else { break }
            let name = only.lastPathComponent.lowercased()
            if name == "container" || isDescriptorContainer(only) { break }
            current = only
        }
        return current
    }

    private static func findDescriptors(in unpacked: URL) throws -> [String: [URL]] {
        var result: [String: [URL]] = [:]
        let root = unwrap(unpacked)
        let top = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [])
            .filter { !isJunk($0) }

        if let container = top.first(where: { $0.lastPathComponent.lowercased() == "container" }) {
            let extDir = extensionsRoot(container: container)
            if fm.fileExists(atPath: extDir.path) {
                for ext in (try? fm.contentsOfDirectory(at: extDir, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
                where !isJunk(ext) && isDirectory(ext) {
                    let d = ext.appendingPathComponent("descriptors")
                    if fm.fileExists(atPath: d.path) {
                        result[ext.lastPathComponent, default: []].append(contentsOf: descriptorFolders(in: d))
                    }
                }
                return result
            }
            // Try resolving another version directory inside a pack container.
            let resolved = resolvedExtensionsRoot(container: container)
            if fm.fileExists(atPath: resolved.path) {
                for ext in (try? fm.contentsOfDirectory(at: resolved, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
                where !isJunk(ext) && isDirectory(ext) {
                    let d = ext.appendingPathComponent("descriptors")
                    if fm.fileExists(atPath: d.path) {
                        result[ext.lastPathComponent, default: []].append(contentsOf: descriptorFolders(in: d))
                    }
                }
                return result
            }
        }

        for dir in top {
            switch dir.lastPathComponent.lowercased() {
            case "video-descriptor", "video-descriptors":
                result[photosExt, default: []].append(contentsOf: descriptorFolders(in: dir))
            case "mercury", "mercury-descriptor", "mercury-descriptors":
                result[mercuryExt, default: []].append(contentsOf: descriptorFolders(in: dir))
            case "descriptor", "descriptors", "ordered-descriptor", "ordered-descriptors":
                result[collectionsExt, default: []].append(contentsOf: descriptorFolders(in: dir))
            default:
                continue
            }
        }
        if !result.isEmpty { return result }

        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let dir as URL in enumerator {
                guard !isJunk(dir), isDirectory(dir) else { continue }
                if isDescriptorContainer(dir) {
                    result[posterExtension(for: dir), default: []].append(contentsOf: descriptorFolders(in: dir))
                    enumerator.skipDescendants()
                } else if isDescriptor(dir) {
                    result[posterExtension(for: dir), default: []].append(dir)
                }
            }
        }
        return result
    }

    private static func descriptorFolders(in dir: URL) -> [URL] {
        ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? [])
            .filter { !isJunk($0) && isDirectory($0) }
    }

    private static func isDescriptorContainer(_ dir: URL) -> Bool {
        switch dir.lastPathComponent.lowercased() {
        case "descriptor", "descriptors", "ordered-descriptor", "ordered-descriptors",
             "video-descriptor", "video-descriptors",
             "mercury", "mercury-descriptor", "mercury-descriptors":
            return true
        default:
            return false
        }
    }

    private static func isDescriptor(_ dir: URL) -> Bool {
        ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [])) ?? [])
            .contains { $0.lastPathComponent == "com.apple.posterkit.provider.descriptor.identifier" }
    }

    private static func posterExtension(for dir: URL) -> String {
        let parent = dir.deletingLastPathComponent().lastPathComponent
        if dir.lastPathComponent.lowercased() == "descriptors", parent.hasPrefix("com.apple.") {
            return parent
        }
        let name = dir.lastPathComponent.lowercased()
        if name.hasPrefix("video") { return photosExt }
        if name.hasPrefix("mercury") { return mercuryExt }
        return collectionsExt
    }

    // MARK: - Writing (protected location — via hotd0g token)

    private static func writeDescriptor(at src: URL, container: URL, ext: String, name: String) throws {
        let destDir = resolvedExtensionsRoot(container: container)
            .appendingPathComponent(ext)
            .appendingPathComponent("descriptors")
        let dest = destDir.appendingPathComponent(name)

        _ = PosterAccess.grant(destDir.path)
        if fm.fileExists(atPath: dest.path) { try removeTree(at: dest) }
        try ensureDirectory(destDir)
        try copyTree(from: src, to: dest)
    }

    private static func stableName(for folder: URL) -> String {
        var hasher = SHA256()
        let base = folder.path
        var files: [(rel: String, url: URL)] = []
        if let en = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let f as URL in en where (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                let rel = f.path.hasPrefix(base) ? String(f.path.dropFirst(base.count)) : f.lastPathComponent
                files.append((rel, f))
            }
        }
        for entry in files.sorted(by: { $0.rel < $1.rel }) {
            hasher.update(data: Data(entry.rel.utf8))
            if let data = try? Data(contentsOf: entry.url) { hasher.update(data: data) }
        }
        let bytes = Array(hasher.finalize().prefix(16))
        let h = bytes.map { String(format: "%02X", $0) }.joined()
        func seg(_ a: Int, _ b: Int) -> Substring {
            h[h.index(h.startIndex, offsetBy: a)..<h.index(h.startIndex, offsetBy: b)]
        }
        return "\(seg(0, 8))-\(seg(8, 12))-\(seg(12, 16))-\(seg(16, 20))-\(seg(20, 32))"
    }

    private static func copyTree(from src: URL, to dest: URL) throws {
        try ensureDirectory(dest)
        let items = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: [.isDirectoryKey], options: [])
        for item in items where !isJunk(item) {
            let target = dest.appendingPathComponent(item.lastPathComponent)
            if isDirectory(item) {
                try copyTree(from: item, to: target)
            } else {
                let data = try Data(contentsOf: item)
                try PosterAccess.writeFile(target.path, data: data)
            }
        }
    }

    private static func removeTree(at url: URL) throws {
        let path = url.path
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            for child in (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])) ?? [] {
                try removeTree(at: child)
            }
            if rmdir(path) != 0 {
                try? fm.removeItem(at: url)
            }
        } else {
            if unlink(path) != 0 {
                try? fm.removeItem(at: url)
            }
        }
    }

    private static func ensureDirectory(_ url: URL) throws {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return }
        _ = PosterAccess.grant(url.deletingLastPathComponent().path)
        _ = PosterAccess.grant(url.path)
        do {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            // Fallback to POSIX mkdir chain if Foundation reports a permission error
            // after the sandbox extension was consumed.
            let path = url.path
            var parent = (path as NSString).deletingLastPathComponent
            var chain: [String] = []
            while parent.count > 1 && !fm.fileExists(atPath: parent) {
                chain.append(parent)
                parent = (parent as NSString).deletingLastPathComponent
            }
            for dir in chain.reversed() { _ = mkdir(dir, 0o755) }
            if mkdir(path, 0o755) != 0 && errno != EEXIST {
                throw error
            }
        }
    }

    private static func randomizeID(in url: URL) {
        let id = Int.random(in: 9999...99999)
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return }
        for case let file as URL in enumerator {
            switch file.lastPathComponent {
            case "com.apple.posterkit.provider.descriptor.identifier":
                try? String(id).data(using: .utf8)?.write(to: file)
            case "com.apple.posterkit.provider.contents.userInfo":
                setPlistValue(key: "wallpaperRepresentingIdentifier", value: id, at: file)
            case "Wallpaper.plist":
                setPlistValue(key: "identifier", value: id, at: file)
            default:
                break
            }
        }
    }

    private static func setPlistValue(key: String, value: Any, at file: URL) {
        guard let data = fm.contents(atPath: file.path),
              var plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        else { return }
        plist[key] = value
        guard let updated = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        else { return }
        try? updated.write(to: file)
    }
}
