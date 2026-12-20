// SPDX-License-Identifier: GPL-3.0-only
// Device tweaks: Custom Device Name (MobileGestalt ArtworkDeviceProductDescription)
// and Lock Screen Footnote (SharedDeviceConfiguration.plist). Logic adapted from
// Mikasa-san/Samae and Erosion (GPL-3.0) for SharkTweaksRework.

import Foundation
import Darwin

enum DeviceTweaksError: LocalizedError {
    case access(String)
    case plist(String)
    case io(String)
    case invalidInput(String)
    case noBackup

    var errorDescription: String? {
        switch self {
        case .access(let detail): return detail
        case .plist(let detail): return detail
        case .io(let detail): return detail
        case .invalidInput(let detail): return detail
        case .noBackup: return "Сохранённого бэкапа оригинала нет."
        }
    }
}

private enum DeviceFileIO {
    static func readData(_ path: String) throws -> Data? {
        let fd = open(path, O_RDONLY | O_CLOEXEC)
        if fd < 0 {
            if errno == ENOENT { return nil }
            let code = errno
            throw DeviceTweaksError.io("Не удалось открыть \(path): \(String(cString: strerror(code))) (errno \(code))")
        }
        defer { close(fd) }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                let code = errno
                throw DeviceTweaksError.io("Ошибка чтения \(path): \(String(cString: strerror(code))) (errno \(code))")
            }
            if count == 0 { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data
    }

    static func writeData(_ path: String, data: Data, create: Bool) throws {
        var flags = O_WRONLY | O_TRUNC | O_CLOEXEC
        if create { flags |= O_CREAT }
        let fd = open(path, flags, 0o644)
        guard fd >= 0 else {
            let code = errno
            throw DeviceTweaksError.io("Не удалось открыть \(path) для записи: \(String(cString: strerror(code))) (errno \(code))")
        }
        defer { close(fd) }
        var offset = 0
        try data.withUnsafeBytes { raw in
            while offset < raw.count {
                let written = Darwin.write(fd, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    let code = errno
                    throw DeviceTweaksError.io("Ошибка записи \(path): \(String(cString: strerror(code))) (errno \(code))")
                }
                if written == 0 {
                    throw DeviceTweaksError.io("Ошибка записи \(path): записано 0 байт.")
                }
                offset += written
            }
        }
        guard fsync(fd) == 0 else {
            let code = errno
            throw DeviceTweaksError.io("Ошибка fsync \(path): \(String(cString: strerror(code))) (errno \(code))")
        }
    }
}

private let deviceTweaksSupportDirectory: URL = {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SharkTweaks", isDirectory: true)
}()

// MARK: - Custom Device Name (MobileGestalt artwork)

enum DeviceModelNameStore {
    static let targetDir = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"
    static let plistPath = targetDir + "/com.apple.MobileGestalt.plist"
    private static let cacheExtraKey = "CacheExtra"
    private static let artworkKey = "oPeik/9e8lQWMszEjbPzng"
    private static let descriptionKey = "ArtworkDeviceProductDescription"

    struct State {
        let current: String
        let original: String?
        let hasBackup: Bool
    }

    private struct Backup: Codable {
        let present: Bool
        let value: String?
    }

    private static let fm = FileManager.default
    private static var backupURL: URL {
        deviceTweaksSupportDirectory.appendingPathComponent("ModelNameOriginal.json")
    }

    static var hasBackup: Bool {
        fm.fileExists(atPath: backupURL.path)
    }

    private static func loadBackup() throws -> Backup? {
        guard fm.fileExists(atPath: backupURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: backupURL)
            return try JSONDecoder().decode(Backup.self, from: data)
        } catch {
            throw DeviceTweaksError.plist("Повреждён бэкап оригинального названия модели: \(error.localizedDescription)")
        }
    }

    private static func saveBackup(_ backup: Backup) throws {
        let data = try JSONEncoder().encode(backup)
        try fm.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: backupURL, options: .atomic)
    }

    private static func descriptionValue(from root: [String: Any]) -> String? {
        guard let extra = root[cacheExtraKey] as? [String: Any],
              let artwork = extra[artworkKey] as? [String: Any] else { return nil }
        return artwork[descriptionKey] as? String
    }

    private static func requireAccess() throws {
        guard MCMAccess.acquireToken(for: targetDir) else {
            throw DeviceTweaksError.access(
                "Не удалось получить MCM-токен для MobileGestalt.\n\(MCMAccess.statusDetail)"
            )
        }
    }

    static func load() throws -> State {
        try requireAccess()
        guard let data = try DeviceFileIO.readData(plistPath) else {
            throw DeviceTweaksError.io("Файл MobileGestalt не найден: \(plistPath)")
        }
        guard let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            throw DeviceTweaksError.plist("Не удалось разобрать com.apple.MobileGestalt.plist.")
        }
        let current = descriptionValue(from: root) ?? ""
        let backup = try loadBackup()
        return State(current: current, original: backup?.value, hasBackup: backup != nil)
    }

    static func apply(_ newValue: String) throws -> State {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DeviceTweaksError.invalidInput("Введите название модели.")
        }
        try requireAccess()
        guard let data = try DeviceFileIO.readData(plistPath) else {
            throw DeviceTweaksError.io("Файл MobileGestalt не найден: \(plistPath)")
        }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try? PropertyListSerialization.propertyList(
            from: data, options: [.mutableContainersAndLeaves], format: &format
        ) as? NSMutableDictionary else {
            throw DeviceTweaksError.plist("Не удалось разобрать com.apple.MobileGestalt.plist.")
        }
        guard let extra = root[cacheExtraKey] as? NSMutableDictionary else {
            throw DeviceTweaksError.plist("В MobileGestalt нет словаря CacheExtra.")
        }
        let artwork: NSMutableDictionary
        if let existing = extra[artworkKey] as? NSMutableDictionary {
            artwork = existing
        } else {
            artwork = NSMutableDictionary()
            extra[artworkKey] = artwork
        }

        if try loadBackup() == nil {
            let backup = Backup(present: artwork[descriptionKey] != nil,
                                value: artwork[descriptionKey] as? String)
            try saveBackup(backup)
        }

        artwork[descriptionKey] = trimmed

        let out = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
        try DeviceFileIO.writeData(plistPath, data: out, create: false)

        guard let readBack = try DeviceFileIO.readData(plistPath),
              let backRoot = try? PropertyListSerialization.propertyList(from: readBack, options: [], format: nil) as? [String: Any],
              descriptionValue(from: backRoot) == trimmed else {
            throw DeviceTweaksError.io("Проверка записи MobileGestalt не прошла — система вернула старое значение.")
        }

        let backup = try loadBackup()
        return State(current: trimmed, original: backup?.value, hasBackup: backup != nil)
    }

    static func restore() throws -> State {
        guard let backup = try loadBackup() else { throw DeviceTweaksError.noBackup }
        try requireAccess()
        guard let data = try DeviceFileIO.readData(plistPath) else {
            throw DeviceTweaksError.io("Файл MobileGestalt не найден: \(plistPath)")
        }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try? PropertyListSerialization.propertyList(
            from: data, options: [.mutableContainersAndLeaves], format: &format
        ) as? NSMutableDictionary else {
            throw DeviceTweaksError.plist("Не удалось разобрать com.apple.MobileGestalt.plist.")
        }
        guard let extra = root[cacheExtraKey] as? NSMutableDictionary else {
            throw DeviceTweaksError.plist("В MobileGestalt нет словаря CacheExtra.")
        }
        if let artwork = extra[artworkKey] as? NSMutableDictionary {
            if backup.present, let value = backup.value {
                artwork[descriptionKey] = value
            } else {
                artwork.removeObject(forKey: descriptionKey)
            }
        } else if backup.present, let value = backup.value {
            let artwork = NSMutableDictionary()
            artwork[descriptionKey] = value
            extra[artworkKey] = artwork
        }

        let out = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
        try DeviceFileIO.writeData(plistPath, data: out, create: false)

        guard let readBack = try DeviceFileIO.readData(plistPath),
              let backRoot = try? PropertyListSerialization.propertyList(from: readBack, options: [], format: nil) as? [String: Any] else {
            throw DeviceTweaksError.io("Проверка восстановления MobileGestalt не прошла.")
        }
        let restored = descriptionValue(from: backRoot) ?? ""
        let expected = backup.present ? (backup.value ?? "") : ""
        guard restored == expected else {
            throw DeviceTweaksError.io("Проверка восстановления MobileGestalt не прошла — значение не совпало.")
        }

        try? fm.removeItem(at: backupURL)
        return State(current: restored, original: nil, hasBackup: false)
    }
}

// MARK: - Lock Screen Footnote (SharedDeviceConfiguration.plist)

enum DeviceFootnoteStore {
    static let targetDir = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles"
    static let plistPath = targetDir + "/SharedDeviceConfiguration.plist"
    private static let footnoteKey = "LockScreenFootnote"

    struct State {
        let current: String
        let hasBackup: Bool
    }

    private static let fm = FileManager.default
    private static var backupDir: URL {
        deviceTweaksSupportDirectory.appendingPathComponent("FootnoteOriginal", isDirectory: true)
    }
    private static var backupFile: URL {
        backupDir.appendingPathComponent("SharedDeviceConfiguration.plist")
    }
    private static var absentMarker: URL {
        backupDir.appendingPathComponent(".was-absent")
    }

    static var hasBackup: Bool {
        fm.fileExists(atPath: backupFile.path) || fm.fileExists(atPath: absentMarker.path)
    }

    private static func requireAccess() throws {
        guard MCMAccess.acquireToken(for: targetDir) else {
            throw DeviceTweaksError.access(
                "Не удалось получить MCM-токен для ConfigurationProfiles.\n\(MCMAccess.statusDetail)"
            )
        }
    }

    private static func footnoteValue(_ data: Data) -> String? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return root[footnoteKey] as? String
    }

    static func load() throws -> State {
        try requireAccess()
        let data = try DeviceFileIO.readData(plistPath)
        let current = data.flatMap { footnoteValue($0) } ?? ""
        return State(current: current, hasBackup: hasBackup)
    }

    static func apply(_ newValue: String) throws -> State {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        try requireAccess()

        let existing = try DeviceFileIO.readData(plistPath)
        if existing == nil && trimmed.isEmpty {
            return State(current: "", hasBackup: hasBackup)
        }

        if !hasBackup {
            try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
            if let existing {
                try existing.write(to: backupFile, options: .atomic)
            } else {
                try Data("absent".utf8).write(to: absentMarker, options: .atomic)
            }
        }

        var format = PropertyListSerialization.PropertyListFormat.binary
        let root: NSMutableDictionary
        if let existing, !existing.isEmpty {
            guard let dict = try? PropertyListSerialization.propertyList(
                from: existing, options: [.mutableContainersAndLeaves], format: &format
            ) as? NSMutableDictionary else {
                throw DeviceTweaksError.plist("Не удалось разобрать SharedDeviceConfiguration.plist.")
            }
            root = dict
        } else {
            root = NSMutableDictionary()
            format = .binary
        }

        if trimmed.isEmpty {
            root.removeObject(forKey: footnoteKey)
        } else {
            root[footnoteKey] = trimmed
        }

        let out = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
        try DeviceFileIO.writeData(plistPath, data: out, create: existing == nil)

        guard let readBack = try DeviceFileIO.readData(plistPath),
              let backRoot = try? PropertyListSerialization.propertyList(from: readBack, options: [], format: nil) as? [String: Any] else {
            throw DeviceTweaksError.io("Проверка записи SharedDeviceConfiguration.plist не прошла.")
        }
        if trimmed.isEmpty {
            guard backRoot[footnoteKey] == nil else {
                throw DeviceTweaksError.io("Проверка записи SharedDeviceConfiguration.plist не прошла — подпись осталась.")
            }
        } else {
            guard backRoot[footnoteKey] as? String == trimmed else {
                throw DeviceTweaksError.io("Проверка записи SharedDeviceConfiguration.plist не прошла — текст не совпал.")
            }
        }

        return State(current: trimmed, hasBackup: hasBackup)
    }

    static func restore() throws -> State {
        try requireAccess()
        if fm.fileExists(atPath: absentMarker.path) {
            if fm.fileExists(atPath: plistPath) || access(plistPath, F_OK) == 0 {
                if unlink(plistPath) != 0 && errno != ENOENT {
                    let code = errno
                    throw DeviceTweaksError.io("Не удалось удалить \(plistPath): \(String(cString: strerror(code))) (errno \(code))")
                }
            }
            try? fm.removeItem(at: absentMarker)
            try? fm.removeItem(at: backupFile)
            return State(current: "", hasBackup: hasBackup)
        }

        guard fm.fileExists(atPath: backupFile.path) else { throw DeviceTweaksError.noBackup }
        let original = try Data(contentsOf: backupFile)
        try DeviceFileIO.writeData(plistPath, data: original, create: true)
        guard let readBack = try DeviceFileIO.readData(plistPath), readBack == original else {
            throw DeviceTweaksError.io("Проверка восстановления SharedDeviceConfiguration.plist не прошла.")
        }
        try? fm.removeItem(at: backupFile)
        return State(current: footnoteValue(original) ?? "", hasBackup: hasBackup)
    }
}
