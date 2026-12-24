// SPDX-License-Identifier: GPL-3.0-only
//
//  IconThemeStore.swift
//  Adapted from Mikasa-san/Samae (GPL-3.0) for SharkTweaksRework.
//  Custom app icons via WebClips (`ApplicationBundleIdentifier`) + automatic
//  in-place swap in SpringBoard's `IconState.plist` so the original app icon
//  moves to the App Library automatically on NeoSpring respring.
//

import Foundation
import Darwin

enum IconThemeError: LocalizedError {
    case invalidInput(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput(let s): return s
        case .io(let s): return "Ошибка чтения/записи: " + s
        }
    }
}

struct HomeScreenApp: Identifiable, Hashable {
    let bundleID: String
    let displayName: String

    var id: String { bundleID }
}

struct ThemedIconRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let bundleID: String
    let webclipID: String
    let title: String
    let hideOriginal: Bool
    let createdAt: Date
    // Older records only saved the requested mode, not what each layout contained.
    var replacedLayouts: [String]? = nil
}

final class IconThemeStore {
    static let shared = IconThemeStore()

    private let fm = FileManager.default
    private let libraryRoot = "/private/var/mobile/Library"
    private let webClipsDir = "/private/var/mobile/Library/WebClips"
    private let iconStatePath = "/private/var/mobile/Library/SpringBoard/IconState.plist"
    private let desiredIconStatePath = "/private/var/mobile/Library/SpringBoard/DesiredIconState.plist"

    private var baseDir: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SharkTweaks/IconTheme", isDirectory: true)
    }

    private var backupsDir: URL {
        baseDir.appendingPathComponent("Backups", isDirectory: true)
    }

    private var thumbnailsDir: URL {
        baseDir.appendingPathComponent("Thumbnails", isDirectory: true)
    }

    private var recordsURL: URL {
        baseDir.appendingPathComponent("records.json")
    }

    private var iconStateBackupURL: URL {
        backupsDir.appendingPathComponent("IconState.plist")
    }

    private var desiredIconStateBackupURL: URL {
        backupsDir.appendingPathComponent("DesiredIconState.plist")
    }

    var hasLayoutBackup: Bool {
        fm.fileExists(atPath: iconStateBackupURL.path)
    }

    // MARK: - Records & Thumbnails

    func loadRecords() -> [ThemedIconRecord] {
        (try? readRecords()) ?? []
    }

    /// A failed read must never turn into an empty list during a mutation.
    fileprivate func readRecords() throws -> [ThemedIconRecord] {
        guard let data = try StoredFile.readIfPresent(recordsURL) else {
            return []
        }
        let list = try JSONDecoder().decode([ThemedIconRecord].self, from: data)
        guard list.allSatisfy({ !$0.webclipID.isEmpty && !$0.webclipID.contains("/") }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    private func saveRecords(_ records: [ThemedIconRecord]) throws {
        try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(records)
        try data.write(to: recordsURL, options: .atomic)
    }

    func thumbnailData(for record: ThemedIconRecord) -> Data? {
        let url = thumbnailsDir.appendingPathComponent("\(record.webclipID).png")
        return try? Data(contentsOf: url)
    }

    private func saveThumbnail(_ pngData: Data, webclipID: String) {
        try? fm.createDirectory(at: thumbnailsDir, withIntermediateDirectories: true)
        let url = thumbnailsDir.appendingPathComponent("\(webclipID).png")
        try? pngData.write(to: url, options: .atomic)
    }

    private func removeThumbnail(webclipID: String) {
        let url = thumbnailsDir.appendingPathComponent("\(webclipID).png")
        try? fm.removeItem(at: url)
    }

    // MARK: - Scan Home Screen Apps from IconState.plist

    func scanHomeScreenApps() throws -> [HomeScreenApp] {
        try IconAccess.require(libraryRoot)
        guard let data = fm.contents(atPath: iconStatePath),
              let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = obj as? [String: Any] else {
            throw IconThemeError.io("Не удалось прочитать IconState.plist")
        }
        var found: [String] = []
        var seen = Set<String>()

        func collect(_ value: Any?) {
            if let str = value as? String {
                // Skip WebClip 32-hex IDs; keep standard reverse-DNS bundle IDs.
                if str.contains("."), seen.insert(str).inserted {
                    found.append(str)
                }
            } else if let arr = value as? [Any] {
                for item in arr { collect(item) }
            } else if let d = value as? [String: Any] {
                if let sub = d["iconLists"] { collect(sub) }
            }
        }

        collect(dict["buttonBar"])
        collect(dict["iconLists"])

        return found.map { id in
            HomeScreenApp(bundleID: id, displayName: Self.friendlyName(for: id))
        }
    }

    // MARK: - Apply Custom Icon

    /// UserDefaults key for the "hide themed icon labels" option.
    static let hideLabelsDefaultsKey = "sharktweaks.icon.hideLabels"

    func apply(bundleID: String, title: String, iconPNG: Data, hideOriginal: Bool,
               hideLabel: Bool = false, log: (String) -> Void) throws -> ThemedIconRecord {
        let cleanID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, cleanID.contains(".") else {
            throw IconThemeError.invalidInput("Введи корректный Bundle ID (например com.apple.Maps).")
        }
        guard !cleanTitle.isEmpty else {
            throw IconThemeError.invalidInput("Введи название для иконки.")
        }

        try IconAccess.require(libraryRoot)
        try backupIconStateIfNeeded(log)

        // Reuse existing webclip if this bundleID was already themed.
        var records = try readRecords()
        let existingIndex = records.firstIndex { $0.bundleID == cleanID }
        let webclipID = existingIndex.map { records[$0].webclipID }
            ?? UUID().uuidString.replacingOccurrences(of: "-", with: "")

        // 1. Grant /private/var/mobile/Library/WebClips directly (if it exists) before mkdir
        try ensureDirectory(webClipsDir)
        do {
            try IconAccess.require(webClipsDir)
            log("granted \(webClipsDir)")
        } catch {
            log("direct WebClips grant failed (\(error.localizedDescription)), using Library lease")
        }
        let clipDir = "\(webClipsDir)/\(webclipID).webclip"
        let existed = fm.fileExists(atPath: clipDir)
        let iconPath = "\(clipDir)/icon.png"
        let infoPath = "\(clipDir)/Info.plist"
        let originalIcon = try StoredFile.readIfPresent(URL(fileURLWithPath: iconPath))
        let originalInfo = try StoredFile.readIfPresent(URL(fileURLWithPath: infoPath))
        do {
            try ensureDirectory(clipDir)
        } catch {
            var st = stat()
            if stat(webClipsDir, &st) == 0 {
                log(String(format: "WebClips stat: uid=%d gid=%d mode=%o flags=0x%x",
                           st.st_uid, st.st_gid, st.st_mode & 0o7777, st.st_flags))
            }
            throw error
        }

        // Each batch item commits independently. If a later step fails, undo
        // this item's assets without removing a previously installed theme.
        var committed = false
        defer {
            if !committed {
                do {
                    if existed {
                        for (path, original) in [(iconPath, originalIcon), (infoPath, originalInfo)] {
                            if let original {
                                try writeRawFile(path, data: original)
                            } else if fm.fileExists(atPath: path) {
                                try fm.removeItem(atPath: path)
                            }
                        }
                    } else {
                        try removeWebClipDirectory(clipDir)
                    }
                } catch {
                    log("WebClip rollback failed: \(error.localizedDescription)")
                }
            }
        }

        try writeRawFile(iconPath, data: iconPNG)
        log("wrote \(webclipID).webclip/icon.png (\(iconPNG.count)B)")

        // 3. Write Info.plist the CowabungaLite way: ApplicationBundleIdentifier
        //    launches the app directly, and omitting the URL key entirely (not an
        //    empty string) is what stops iOS from opening a web link/redirect.
        //    A blank Title hides the icon label.
        let info: [String: Any] = [
            "ApplicationBundleIdentifier": cleanID,
            "IsAppClip": false,
            "FullScreen": true,
            "ContentMode": "UIWebClipContentModeRecommended",
            "Title": hideLabel ? "" : cleanTitle,
            "IconIsPrecomposed": true,
            "RemovalDisallowed": false,
        ]
        guard let infoData = try? PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0) else {
            throw IconThemeError.io("Не удалось закодировать Info.plist веб-клипа")
        }
        try writeRawFile(infoPath, data: infoData)
        log("wrote \(webclipID).webclip/Info.plist → \(cleanID)")

        let previous = existingIndex.map { records[$0] }
        var record = ThemedIconRecord(
            id: previous?.id ?? UUID(),
            bundleID: cleanID,
            webclipID: webclipID,
            title: cleanTitle,
            hideOriginal: hideOriginal,
            createdAt: Date()
        )
        try updateLayouts(bundle: cleanID, clip: webclipID, previous: previous, hide: hideOriginal) { replaced in
            record.replacedLayouts = replaced
            if let idx = existingIndex {
                records[idx] = record
            } else {
                records.insert(record, at: 0)
            }
            try saveRecords(records)
        }
        committed = true
        saveThumbnail(iconPNG, webclipID: webclipID)
        return record
    }

    // MARK: - Stock Icon Pack (atomic, original positions)

    /// Applies a bundled stock icon pack in one pass. The layout is rebuilt from
    /// the untouched first backup (never from the live file), every target is
    /// swapped in place, and apps that are not actually on the Home Screen /
    /// Dock are skipped. This keeps the exact original icon positions instead
    /// of letting SpringBoard re-flow partially edited layouts.
    @discardableResult
    func applyStockPack(_ icons: [IconImport], hideLabel: Bool = false,
                        log: (String) -> Void) throws -> (applied: Int, skipped: Int) {
        try IconAccess.require(libraryRoot)
        try backupIconStateIfNeeded(log)

        guard let primaryBackupData = try StoredFile.readIfPresent(iconStateBackupURL) else {
            throw IconThemeError.io("Нет бэкапа IconState для применения пака.")
        }
        let primaryOriginal = try StoredFile.dictionary(primaryBackupData, at: iconStateBackupURL)
        let desiredBackupData = try StoredFile.readIfPresent(desiredIconStateBackupURL)
        let desiredOriginal = try desiredBackupData.map {
            try StoredFile.dictionary($0, at: desiredIconStateBackupURL)
        }

        try ensureDirectory(webClipsDir)
        do {
            try IconAccess.require(webClipsDir)
        } catch {
            log("direct WebClips grant failed (\(error.localizedDescription)), using Library lease")
        }

        var records = try readRecords()
        let packIDs = Set(icons.map(\.id))
        var appliedRecords: [ThemedIconRecord] = []
        var skipped = 0
        var usedClipIDs = Set<String>()

        for icon in icons {
            let bundle = icon.id
            guard IconLayout.contains(bundle, in: primaryOriginal) else {
                skipped += 1
                log("skipped \(bundle): not on Home Screen")
                continue
            }
            let existingIndex = records.firstIndex { $0.bundleID == bundle }
            let previous = existingIndex.map { records[$0] }
            let clip = previous?.webclipID ?? UUID().uuidString.replacingOccurrences(of: "-", with: "")
            let clipDir = "\(webClipsDir)/\(clip).webclip"
            let iconPath = "\(clipDir)/icon.png"
            let infoPath = "\(clipDir)/Info.plist"

            try ensureDirectory(clipDir)
            try writeRawFile(iconPath, data: icon.png)

            let info: [String: Any] = [
                "ApplicationBundleIdentifier": bundle,
                "IsAppClip": false,
                "FullScreen": true,
                "ContentMode": "UIWebClipContentModeRecommended",
                "Title": hideLabel ? "" : icon.title,
                "IconIsPrecomposed": true,
                "RemovalDisallowed": false
            ]
            guard let infoData = try? PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0) else {
                throw IconThemeError.io("Не удалось закодировать Info.plist веб-клипа")
            }
            try writeRawFile(infoPath, data: infoData)

            var record = ThemedIconRecord(
                id: previous?.id ?? UUID(),
                bundleID: bundle,
                webclipID: clip,
                title: icon.title,
                hideOriginal: true,
                createdAt: Date(),
                replacedLayouts: []
            )
            appliedRecords.append(record)
            usedClipIDs.insert(clip)
            saveThumbnail(icon.png, webclipID: clip)
            log("prepared \(clip).webclip → \(bundle)")
        }

        // Rebuild both layouts from the original backup snapshot. Apply the new
        // stock records in place, then re-apply any unrelated themed records so
        // custom icons from the "Иконки" screen are not lost.
        var editedPrimary = primaryOriginal
        var editedDesired = desiredOriginal

        for index in appliedRecords.indices {
            let rec = appliedRecords[index]
            var names: [String] = []
            if IconLayout.update(&editedPrimary, bundle: rec.bundleID, clip: rec.webclipID,
                                 wasReplaced: false, hideOriginal: true) {
                names.append("IconState.plist")
            }
            if editedDesired != nil,
               IconLayout.update(&editedDesired!, bundle: rec.bundleID, clip: rec.webclipID,
                                 wasReplaced: false, hideOriginal: true) {
                names.append("DesiredIconState.plist")
            }
            appliedRecords[index].replacedLayouts = names
        }

        let appliedBundleIDs = Set(appliedRecords.map(\.bundleID))
        var keptOtherRecords: [ThemedIconRecord] = []
        for var rec in records where !packIDs.contains(rec.bundleID) {
            var names: [String] = []
            if IconLayout.update(&editedPrimary, bundle: rec.bundleID, clip: rec.webclipID,
                                 wasReplaced: false, hideOriginal: rec.hideOriginal) {
                names.append("IconState.plist")
            }
            if editedDesired != nil,
               IconLayout.update(&editedDesired!, bundle: rec.bundleID, clip: rec.webclipID,
                                 wasReplaced: false, hideOriginal: rec.hideOriginal) {
                names.append("DesiredIconState.plist")
            }
            rec.replacedLayouts = names
            keptOtherRecords.append(rec)
        }

        let primaryOut = try PropertyListSerialization.data(fromPropertyList: editedPrimary, format: .binary, options: 0)
        try writeRawFile(iconStatePath, data: primaryOut)
        log("wrote IconState.plist from original backup")

        if let desired = editedDesired {
            let desiredOut = try PropertyListSerialization.data(fromPropertyList: desired, format: .binary, options: 0)
            try writeRawFile(desiredIconStatePath, data: desiredOut)
            log("wrote DesiredIconState.plist from original backup")
        }

        // Remove pack WebClips that were skipped this time (e.g. app moved off
        // the Home Screen); unrelated custom icons are kept.
        for rec in records where packIDs.contains(rec.bundleID) && !appliedBundleIDs.contains(rec.bundleID) {
            try? removeWebClipDirectory("\(webClipsDir)/\(rec.webclipID).webclip")
            removeThumbnail(webclipID: rec.webclipID)
        }

        let merged = appliedRecords + keptOtherRecords
        try saveRecords(merged)
        return (appliedRecords.count, skipped)
    }

    // MARK: - Restore Single / All

    func restore(_ record: ThemedIconRecord, log: (String) -> Void) throws {
        try IconAccess.require(libraryRoot)
        let clipDir = "\(webClipsDir)/\(record.webclipID).webclip"
        var records = try readRecords()
        guard let current = records.first(where: { $0.id == record.id && $0.webclipID == record.webclipID }) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        try updateLayouts(bundle: current.bundleID, clip: current.webclipID,
                          previous: current, hide: nil)

        try removeWebClipDirectory(clipDir)
        log("removed \(record.webclipID).webclip")
        records.removeAll { $0.id == record.id }
        try saveRecords(records)
        removeThumbnail(webclipID: record.webclipID)
    }

    func restoreAll(log: (String) -> Void) throws {
        try IconAccess.require(libraryRoot)
        let records = try readRecords()
        // Validate both snapshots before deleting any clips or their recovery records.
        let primary = try Data(contentsOf: iconStateBackupURL)
        let desired = try StoredFile.readIfPresent(desiredIconStateBackupURL)
        _ = try StoredFile.dictionary(primary, at: iconStateBackupURL)
        if let desired {
            _ = try StoredFile.dictionary(desired, at: desiredIconStateBackupURL)
        }
        try writeRawFile(iconStatePath, data: primary)
        log("restored original IconState.plist")
        if let desired {
            try writeRawFile(desiredIconStatePath, data: desired)
            log("restored original DesiredIconState.plist")
        }

        for rec in records {
            try removeWebClipDirectory("\(webClipsDir)/\(rec.webclipID).webclip")
            removeThumbnail(webclipID: rec.webclipID)
        }
        log("removed \(records.count) WebClip(s)")
        try saveRecords([])
    }

    /// Writes the backed-up IconState.plist (and DesiredIconState.plist) straight
    /// back to disk, independent of the themed-icon records. Use this to recover
    /// when the normal restore leaves the Home Screen in a bad state.
    func forceRestoreIconState(log: (String) -> Void) throws {
        try IconAccess.require(libraryRoot)
        guard let primary = try StoredFile.readIfPresent(iconStateBackupURL) else {
            throw IconThemeError.io("Нет бэкапа IconState для восстановления.")
        }
        _ = try StoredFile.dictionary(primary, at: iconStateBackupURL)
        try writeRawFile(iconStatePath, data: primary)
        log("force-restored IconState.plist")
        if let desired = try StoredFile.readIfPresent(desiredIconStateBackupURL) {
            _ = try StoredFile.dictionary(desired, at: desiredIconStateBackupURL)
            try writeRawFile(desiredIconStatePath, data: desired)
            log("force-restored DesiredIconState.plist")
        }
    }

    // MARK: - Home Screen Presets

    private var presetsDir: URL { baseDir.appendingPathComponent("Presets", isDirectory: true) }

    struct HomePreset: Identifiable, Hashable {
        let name: String
        let date: Date
        var id: String { name }
    }

    func listPresets() -> [HomePreset] {
        let dirs = (try? fm.contentsOfDirectory(
            at: presetsDir, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles])) ?? []
        return dirs.compactMap { url -> HomePreset? in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return HomePreset(name: url.lastPathComponent, date: date)
        }.sorted { $0.date > $1.date }
    }

    /// Snapshots the current IconState.plist + DesiredIconState.plist (and the
    /// themed-icon records) under a name, so the whole Home Screen — including
    /// whichever theme is applied — can be restored later.
    @discardableResult
    func savePreset(name: String, log: (String) -> Void = { _ in }) throws -> HomePreset {
        try IconAccess.require(libraryRoot)
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw IconThemeError.invalidInput("Введи имя для домашнего экрана.") }
        let safe = clean.replacingOccurrences(of: "/", with: "-")
        let dir = presetsDir.appendingPathComponent(safe, isDirectory: true)
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var saved = 0
        for (path, file) in [(iconStatePath, "IconState.plist"), (desiredIconStatePath, "DesiredIconState.plist")] {
            if let data = fm.contents(atPath: path) {
                try data.write(to: dir.appendingPathComponent(file), options: .atomic)
                saved += 1
            }
        }
        guard saved > 0 else { throw IconThemeError.io("Не удалось прочитать текущее состояние домашнего экрана.") }
        if let recs = try? Data(contentsOf: recordsURL) {
            try? recs.write(to: dir.appendingPathComponent("records.json"), options: .atomic)
        }
        log("saved Home Screen preset \(safe) (\(saved) layout file(s))")
        return HomePreset(name: safe, date: Date())
    }

    /// Writes a saved preset's IconState back to the device via hotd0g.
    func restorePreset(name: String, log: (String) -> Void = { _ in }) throws {
        try IconAccess.require(libraryRoot)
        let dir = presetsDir.appendingPathComponent(name, isDirectory: true)
        guard fm.fileExists(atPath: dir.path) else { throw IconThemeError.io("Бэкап домашнего экрана не найден.") }
        var wrote = 0
        for (path, file) in [(iconStatePath, "IconState.plist"), (desiredIconStatePath, "DesiredIconState.plist")] {
            let src = dir.appendingPathComponent(file)
            guard let data = try? Data(contentsOf: src) else { continue }
            _ = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            try writeRawFile(path, data: data)
            wrote += 1
            log("restored \(file)")
        }
        guard wrote > 0 else { throw IconThemeError.io("Бэкап домашнего экрана пуст.") }
        let recSrc = dir.appendingPathComponent("records.json")
        if let recs = try? Data(contentsOf: recSrc) {
            try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
            try? recs.write(to: recordsURL, options: .atomic)
        }
    }

    func deletePreset(name: String) {
        try? fm.removeItem(at: presetsDir.appendingPathComponent(name, isDirectory: true))
    }

    // MARK: - IconState.plist Helpers

    private func backupIconStateIfNeeded(_ log: (String) -> Void) throws {
        try fm.createDirectory(at: backupsDir, withIntermediateDirectories: true)
        for (path, data, _) in try layouts() {
            let url = path == iconStatePath ? iconStateBackupURL : desiredIconStateBackupURL
            if let saved = try StoredFile.readIfPresent(url) {
                _ = try StoredFile.dictionary(saved, at: url)
                continue
            }
            try data.write(to: url, options: .atomic)
            log("backed up \(url.lastPathComponent) (\(data.count)B)")
        }
    }

    /// Only the secondary layout may be absent. Decode both before any edits.
    private func layouts() throws -> [(String, Data, [String: Any])] {
        var result: [(String, Data, [String: Any])] = []
        for path in [iconStatePath, desiredIconStatePath] {
            let url = URL(fileURLWithPath: path)
            guard let data = try StoredFile.readIfPresent(url) else {
                if path == iconStatePath {
                    throw CocoaError(.fileReadNoSuchFile)
                }
                continue
            }
            result.append((path, data, try StoredFile.dictionary(data, at: url)))
        }
        return result
    }

    /// A nil mode removes only the managed clip, preserving later user edits.
    private func updateLayouts(
        bundle: String, clip: String, previous: ThemedIconRecord?, hide: Bool?,
        commit: ([String]) throws -> Void = { _ in }
    ) throws {
        var replaced: [String] = []
        var writes: [(path: String, original: Data, edited: Data)] = []
        for (path, original, layout) in try layouts() {
            let name = (path as NSString).lastPathComponent
            let displaced: Bool
            if let known = previous?.replacedLayouts {
                displaced = known.contains(name)
            } else if previous?.hideOriginal == true {
                // Infer legacy placement from the snapshot only if it exists.
                let url = backupsDir.appendingPathComponent(name)
                if let bytes = try StoredFile.readIfPresent(url) {
                    displaced = IconLayout.contains(bundle, in: try StoredFile.dictionary(bytes, at: url))
                } else {
                    displaced = true
                }
            } else {
                displaced = false
            }
            var edited = layout
            if IconLayout.update(&edited, bundle: bundle, clip: clip,
                                 wasReplaced: displaced, hideOriginal: hide) {
                replaced.append(name)
            }
            let bytes = try PropertyListSerialization.data(fromPropertyList: edited, format: .binary, options: 0)
            writes.append((path, original, bytes))
        }
        // Keep both layouts recoverable until the record has also been saved.
        var attempted = 0
        do {
            for write in writes {
                attempted += 1
                try writeRawFile(write.path, data: write.edited)
            }
            try commit(replaced)
        } catch {
            for write in writes.prefix(attempted).reversed() {
                try? writeRawFile(write.path, data: write.original)
            }
            throw error
        }
    }

    // MARK: - Low-level File Helpers

    private func ensureDirectory(_ path: String) throws {
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue { return }
        if mkdir(path, 0o755) != 0, errno != EEXIST {
            throw IconThemeError.io("mkdir \(path): \(String(cString: strerror(errno)))")
        }
    }

    private func writeRawFile(_ path: String, data: Data) throws {
        let fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        guard fd >= 0 else {
            throw IconThemeError.io("\((path as NSString).lastPathComponent): \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }
        var ok = true
        data.withUnsafeBytes { raw in
            var remaining = raw.count
            var base = raw.baseAddress
            while remaining > 0 {
                let n = Darwin.write(fd, base, remaining)
                if n <= 0 { ok = false; break }
                remaining -= n
                base = base?.advanced(by: n)
            }
        }
        if !ok || fsync(fd) != 0 {
            throw IconThemeError.io("write \((path as NSString).lastPathComponent): \(String(cString: strerror(errno)))")
        }
    }

    private func removeWebClipDirectory(_ dir: String) throws {
        guard fm.fileExists(atPath: dir) else { return }
        // Make sure the sandbox lease covers both the parent and the clip itself,
        // otherwise the delete silently fails on iOS 27.
        _ = IconAccess.grant(webClipsDir)
        _ = IconAccess.grant(dir)
        do {
            try fm.removeItem(atPath: dir)
            return
        } catch CocoaError.fileNoSuchFile {
            // A prior attempt may have removed this clip before saving the records.
            return
        } catch {
            // FileManager deletes through the app sandbox, which the WebClips
            // grant does not always cover, so it fails with a permission error.
            // Empty the clip through unlink/rmdir (the consumed sandbox extension
            // is process-wide, so direct syscalls see the access FileManager lacks).
            if let subs = try? fm.subpathsOfDirectory(atPath: dir) {
                for sub in subs.sorted(by: >) {
                    let full = dir + "/" + sub
                    var st = stat()
                    if lstat(full, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR {
                        _ = rmdir(full)
                    } else {
                        _ = unlink(full)
                    }
                }
            }
            _ = IconAccess.grant(webClipsDir)
            if rmdir(dir) == 0 || !fm.fileExists(atPath: dir) { return }
            // Last resort through FileManager.
            try? fm.removeItem(atPath: dir)
            if fm.fileExists(atPath: dir) {
                throw IconThemeError.io("Не удалось удалить WebClip. Перезагрузи устройство и повтори восстановление.")
            }
        }
    }

    // MARK: - Friendly App Name Lookup

    /// Bundle IDs of apps installed on this device: the home-screen scan plus the
    /// LaunchServices-style scan of app bundles. Empty-tolerant — callers skip
    /// filtering rather than block every icon when nothing is found.
    static func installedBundleIDs() -> Set<String> {
        var ids = Set<String>()

        // Primary, always-available source: the real app bundle IDs already on
        // this device, read from IconState.plist (home screens, folders, dock)
        // through the same hotd0g access the icon tool uses.
        if let apps = try? shared.scanHomeScreenApps() {
            for app in apps where app.bundleID.contains(".") {
                ids.insert(app.bundleID)
            }
        }

        // Union with app bundles found on disk: adds installed apps that aren't
        // currently on a home screen.
        for bid in displayNameMap().keys where bid.contains(".") { ids.insert(bid) }
        return ids
    }

    static func friendlyName(for bundleID: String) -> String {
        let known: [String: String] = [
            "com.tencent.xin": "WeChat",
            "com.tencent.mqq": "QQ",
            "com.alipay.iphoneclient": "Alipay",
            "com.ss.iphone.ugc.Aweme": "Douyin",
            "com.zhiliaoapp.musically": "TikTok",
            "com.xingin.discover": "Xiaohongshu",
            "tv.danmaku.bilianime": "Bilibili",
            "com.taobao.taobao4iphone": "Taobao",
            "com.360buy.jdmobile": "JD",
            "com.sina.weibo": "Weibo",
            "com.netease.cloudmusic": "NetEase Music",
            "com.tencent.QQMusic": "QQ Music",
            "com.autonavi.amap": "Amap",
            "com.baidu.map": "Baidu Maps",
            "ph.telegra.Telegraph": "Telegram",
            "com.atebits.Tweetie2": "X",
            "com.burbn.instagram": "Instagram",
            "com.google.ios.youtube": "YouTube",
            "com.apple.Preferences": "Settings",
            "com.apple.mobilephone": "Phone",
            "com.apple.MobileSMS": "Messages",
            "com.apple.mobilesafari": "Safari",
            "com.apple.mobileslideshow": "Photos",
            "com.apple.camera": "Camera",
            "com.apple.Music": "Music",
            "com.apple.AppStore": "App Store",
            "com.apple.Passbook": "Wallet",
            "com.apple.mobilemail": "Mail",
            "com.apple.mobilenotes": "Notes",
            "com.apple.mobilecal": "Calendar",
            "com.apple.mobiletimer": "Clock",
            "com.apple.weather": "Weather",
            "com.apple.Maps": "Maps",
            "com.apple.DocumentsApp": "Files",
            "com.apple.shortcuts": "Shortcuts",
            "com.apple.calculator": "Calculator",
            "com.apple.Health": "Health",
            "com.apple.facetime": "FaceTime",
            "com.apple.MobileAddressBook": "Contacts",
            "com.google.Tachyon": "Google Meet",
        ]
        // 0) Corrections for apps whose system/bundle name is wrong or ugly.
        let overrides: [String: String] = [
            "com.apple.MobileStore": "iTunes Store",
        ]
        if let fixed = overrides[bundleID] { return fixed }
        // 1) The real name read from the app's bundle Info.plist.
        if let real = displayNameMap()[bundleID], !real.isEmpty { return real }
        // 2) Small curated list, for the few apps whose raw bundle name is ugly.
        if let name = known[bundleID] {
            if let dot = name.range(of: " · ") { return String(name[..<dot.lowerBound]) }
            return name
        }
        // 3) Last resort: prettify the final bundle-id component.
        let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        return last.isEmpty ? bundleID : last.prefix(1).uppercased() + last.dropFirst()
    }

    /// bundleID → real display name, read once from every app bundle's
    /// Info.plist and cached for the session. Scans the system app folder and
    /// the user-app containers, reading each `<App>.app/Info.plist` through the
    /// same hotd0g access the icon tool already uses.
    private static var displayNameCache: [String: String]?
    static func displayNameMap() -> [String: String] {
        if let cached = displayNameCache { return cached }
        let fm = FileManager.default
        var map: [String: String] = [:]

        func scanApp(_ appDir: String) {
            let infoPath = appDir + "/Info.plist"
            _ = IconAccess.grant(appDir)
            let data: Data? = fm.contents(atPath: infoPath)
                ?? (try? Data(contentsOf: URL(fileURLWithPath: infoPath)))
            guard let data,
                  let info = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                  let bid = info["CFBundleIdentifier"] as? String, map[bid] == nil
            else { return }
            let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String)
            if let name, !name.isEmpty { map[bid] = name }
        }

        for root in ["/Applications", "/private/var/containers/Bundle/Application"] {
            _ = IconAccess.grant(root)
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for entry in entries {
                let base = root + "/" + entry
                if entry.hasSuffix(".app") { scanApp(base); continue }
                // User-app container (a UUID folder): find the .app inside it.
                _ = IconAccess.grant(base)
                if let inner = try? fm.contentsOfDirectory(atPath: base) {
                    for i in inner where i.hasSuffix(".app") { scanApp(base + "/" + i) }
                }
            }
        }
        displayNameCache = map
        return map
    }

    /// Bundle IDs the user excluded from theming. Clock and Calendar are
    /// excluded by default because their icons animate (seconds hand, date).
    static let clockBundleID = "com.apple.mobiletimer"
    static let calendarBundleID = "com.apple.mobilecal"

    static func isThemeSkipEnabled(_ key: String) -> Bool {
        let d = UserDefaults.standard
        return d.object(forKey: key) == nil ? true : d.bool(forKey: key)
    }

    static var themeSkippedBundleIDs: Set<String> {
        var set = Set<String>()
        if isThemeSkipEnabled("sharktweaks.icon.skipClock") { set.insert(clockBundleID) }
        if isThemeSkipEnabled("sharktweaks.icon.skipCalendar") { set.insert(calendarBundleID) }
        return set
    }
}

final class IconThemeModel: ObservableObject {
    @Published var records: [ThemedIconRecord] = []
    @Published var homeApps: [HomeScreenApp] = []
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?
    @Published var offerRespring = false
    @Published var presets: [IconThemeStore.HomePreset] = []

    var hasLayoutBackup: Bool { IconThemeStore.shared.hasLayoutBackup }

    init() {
        records = IconThemeStore.shared.loadRecords()
    }

    func refreshApps() async {
        let apps: [HomeScreenApp] = await Task.detached(priority: .userInitiated) {
            (try? IconThemeStore.shared.scanHomeScreenApps()) ?? []
        }.value
        homeApps = apps
        records = IconThemeStore.shared.loadRecords()
        presets = IconThemeStore.shared.listPresets()
    }

    func refreshPresets() { presets = IconThemeStore.shared.listPresets() }

    func savePreset(name: String) async {
        guard !busy else { return }
        busy = true; busyTitle = "Сохранение домашнего экрана…"; log = []; offerRespring = false
        let collector = LineCollector(tag: "preset")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try IconThemeStore.shared.savePreset(name: name, log: { collector.add($0) }); return .success(()) }
            catch { return .failure(error) }
        }.value
        presets = IconThemeStore.shared.listPresets()
        busy = false; log = collector.snapshot
        switch result {
        case .success: alertMessage = "Домашний экран сохранён."
        case .failure(let e): alertMessage = "Не удалось сохранить: " + e.localizedDescription
        }
    }

    func restorePreset(_ preset: IconThemeStore.HomePreset) async {
        guard !busy else { return }
        busy = true; busyTitle = "Восстановление домашнего экрана…"; log = []; offerRespring = false
        let collector = LineCollector(tag: "preset")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try IconThemeStore.shared.restorePreset(name: preset.name, log: { collector.add($0) }); return .success(()) }
            catch { return .failure(error) }
        }.value
        await refreshApps()
        busy = false; log = collector.snapshot
        switch result {
        case .success:
            offerRespring = true
            alertMessage = "Домашний экран восстановлен. Обнови SpringBoard, чтобы увидеть изменения."
        case .failure(let e):
            alertMessage = "Не удалось восстановить: " + e.localizedDescription
        }
    }

    func deletePreset(_ preset: IconThemeStore.HomePreset) {
        IconThemeStore.shared.deletePreset(name: preset.name)
        presets = IconThemeStore.shared.listPresets()
    }

    func apply(bundleID: String, title: String, iconPNG: Data, hideOriginal: Bool) async {
        let icon = IconImport(id: bundleID, title: title, png: iconPNG)
        await applyBatch([icon], hideOriginal: hideOriginal)
    }

    /// Serialize writes to the same layouts. Stop on failure and keep earlier records restorable.
    func applyBatch(_ icons: [IconImport], hideOriginal: Bool, requireInstalled: Bool = false) async {
        guard !busy, !icons.isEmpty else { return }
        busy = true
        log = []
        offerRespring = false
        let collector = LineCollector(tag: "icons")

        // Only theme apps that are actually installed, so a large theme does not
        // create WebClips for apps the user does not own. If the install list is
        // unavailable, fall open and apply everything (unless the caller requires
        // an installed-only result, e.g. the bundled iOS 18 stock icon pack).
        let installed = await Task.detached(priority: .userInitiated) {
            IconThemeStore.installedBundleIDs()
        }.value
        var targets: [IconImport]
        var skipped = 0
        if installed.isEmpty {
            if requireInstalled {
                busy = false
                log = collector.snapshot
                alertMessage = "Не удалось определить установленные приложения (нужен доступ hotd0g к IconState.plist). Ничего не применено."
                return
            }
            targets = icons
        } else {
            targets = icons.filter { installed.contains($0.id) }
            skipped = icons.count - targets.count
            if skipped > 0 { collector.add("skipped \(skipped) icon(s) for apps not installed") }
        }
        // Apps the user chose to leave untouched (Clock/Calendar update their
        // icons live, so a themed WebClip would freeze them).
        let excluded = IconThemeStore.themeSkippedBundleIDs
        if !excluded.isEmpty {
            let before = targets.count
            targets = targets.filter { !excluded.contains($0.id) }
            let n = before - targets.count
            if n > 0 {
                skipped += n
                collector.add("skipped \(n) excluded app icon(s)")
            }
        }
        guard !targets.isEmpty else {
            busy = false
            log = collector.snapshot
            alertMessage = "Ни одна иконка из темы не совпала с установленными приложениями."
            return
        }

        var completed = 0
        for icon in targets {
            busyTitle = "Применение иконки… \(completed + 1)/\(targets.count)"
            do {
                let hideLabel = UserDefaults.standard.bool(forKey: IconThemeStore.hideLabelsDefaultsKey)
                _ = try await Task.detached(priority: .userInitiated) {
                    try IconThemeStore.shared.apply(
                        bundleID: icon.id, title: icon.title, iconPNG: icon.png,
                        hideOriginal: hideOriginal, hideLabel: hideLabel, log: { collector.add($0) }
                    )
                }.value
                completed += 1
            } catch {
                let message = "Ошибка: " + icon.id + " · " + error.localizedDescription
                collector.add(message)
                alertMessage = "\(completed)/\(targets.count) · " + message
                break
            }
        }
        await refreshApps()
        busy = false
        log = collector.snapshot
        if completed == targets.count {
            offerRespring = true
            let note = skipped > 0 ? "Применено иконок: \(completed); пропущено неустановленных: \(skipped). " : ""
            alertMessage = note + "Пользовательские иконки применены. Обнови SpringBoard, чтобы увидеть их на домашнем экране."
        }
    }

    func applyStockPack(_ icons: [IconImport]) async {
        guard !busy, !icons.isEmpty else { return }
        busy = true
        log = []
        offerRespring = false
        let collector = LineCollector(tag: "icons18")
        let hideLabel = UserDefaults.standard.bool(forKey: IconThemeStore.hideLabelsDefaultsKey)
        let result: Result<(applied: Int, skipped: Int), Error> = await Task.detached(priority: .userInitiated) {
            do {
                let outcome = try IconThemeStore.shared.applyStockPack(
                    icons, hideLabel: hideLabel, log: { collector.add($0) }
                )
                return .success(outcome)
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        await refreshApps()
        busy = false
        log = collector.snapshot
        switch result {
        case .success(let outcome):
            offerRespring = true
            alertMessage = "Иконки iOS 18 применены: \(outcome.applied). Пропущено (нет на домашнем экране): \(outcome.skipped). Обнови SpringBoard, чтобы увидеть результат."
        case .failure(let error):
            offerRespring = false
            alertMessage = "Ошибка: " + error.localizedDescription
        }
    }

    func restore(_ record: ThemedIconRecord) async {
        guard !busy else { return }
        busy = true
        busyTitle = "Восстановление…"
        log = []
        let collector = LineCollector(tag: "icons")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                try IconThemeStore.shared.restore(record, log: { collector.add($0) })
                return .success(())
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        records = IconThemeStore.shared.loadRecords()
        switch result {
        case .success:
            offerRespring = true
            alertMessage = "Оригинальная иконка восстановлена. Обнови SpringBoard, чтобы применить."
        case .failure(let error):
            offerRespring = false
            alertMessage = "Ошибка: " + error.localizedDescription
        }
    }

    func forceRestoreIconState() async {
        guard !busy else { return }
        busy = true
        busyTitle = "Восстановление…"
        log = []
        let collector = LineCollector(tag: "icons")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do { try IconThemeStore.shared.forceRestoreIconState(log: { collector.add($0) }); return .success(()) }
            catch { collector.add("❌ \(error.localizedDescription)"); return .failure(error) }
        }.value
        busy = false
        log = collector.snapshot
        records = IconThemeStore.shared.loadRecords()
        switch result {
        case .success:
            offerRespring = true
            alertMessage = "Раскладка иконок восстановлена из бэкапа. Обнови SpringBoard или перезагрузи устройство."
        case .failure(let error):
            offerRespring = false
            alertMessage = "Ошибка: " + error.localizedDescription
        }
    }

    func restoreAll(originalLayout: Bool) async {
        guard !busy else { return }
        busy = true
        busyTitle = "Восстановление…"
        log = []
        let collector = LineCollector(tag: "icons")
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let store = IconThemeStore.shared
                if originalLayout {
                    try store.restoreAll(log: { collector.add($0) })
                } else {
                    for record in try store.readRecords() {
                        try store.restore(record, log: { collector.add($0) })
                    }
                }
                return .success(())
            } catch {
                collector.add("❌ \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        records = IconThemeStore.shared.loadRecords()
        switch result {
        case .success:
            offerRespring = true
            if originalLayout {
                alertMessage = "Все пользовательские иконки удалены, оригинальная раскладка восстановлена. Обнови SpringBoard."
            } else {
                alertMessage = "Пользовательские иконки удалены. Обнови SpringBoard, чтобы применить."
            }
        case .failure(let error):
            offerRespring = false
            alertMessage = "Ошибка: " + error.localizedDescription
        }
    }
}
