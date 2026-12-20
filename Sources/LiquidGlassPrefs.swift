// SPDX-License-Identifier: GPL-3.0-only
// Liquid Glass preference engine, adapted from Mikasa-san/Samae (GPL-3.0)
// for SharkTweaksRework.
//
// Edits only the Liquid Glass keys in .GlobalPreferences.plist through
// hotd0g (using the same Library-root access route as Passcode Changer),
// keeps per-key originals, verifies the write and restores the originals.

import Foundation
import Darwin

struct GlassTweak: Identifiable {
    let key: String
    let title: String
    let detail: String
    var onValue: Any? = nil
    var id: String { key }
}

enum LiquidGlassCatalog {
    static let tweaks: [GlassTweak] = [
        GlassTweak(key: "com.apple.SwiftUI.DisableSolarium",
                   title: "Отключить Liquid Glass",
                   detail: "Возвращает интерфейс в стиль iOS 18 без стекла. На iOS 27+ возможны визуальные баги, особенно в Пункте управления."),
        GlassTweak(key: "SolariumForceFallback",
                   title: "Solarium Fallback",
                   detail: "Каждый элемент Liquid Glass получает серый фон вместо стеклянного материала."),
        GlassTweak(key: "SolariumDisableOuterRefraction",
                   title: "Отключить внешнее преломление",
                   detail: "Убирает преломление и искажение по краям стеклянных поверхностей."),
        GlassTweak(key: "SolariumAllowHDR",
                   title: "Отключить Solarium HDR",
                   detail: "Отключает HDR-рендеринг Liquid Glass.",
                   onValue: false),
        GlassTweak(key: "com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck",
                   title: "Игнорировать проверку SDK приложений",
                   detail: "Применяет Liquid Glass к приложениям, собранным не под iOS 26+ SDK."),
        GlassTweak(key: "SBDisableGlassDock",
                   title: "Отключить стеклянный док",
                   detail: "Отключает стеклянный фон дока и использует старый непрозрачный док."),
        GlassTweak(key: "SBDisableSpecularEverywhereUsingLSSAssertion",
                   title: "Убрать блики стекла",
                   detail: "Убирает блики Liquid Glass на системных поверхностях."),
        GlassTweak(key: "SBDisableSpecularEverywhere",
                   title: "Убрать все блики",
                   detail: "Убирает блики Liquid Glass везде (вариант без assertion)."),
        GlassTweak(key: "SBExcludeAllClearGlassShadows",
                   title: "Убрать тени прозрачного стекла",
                   detail: "Убирает тени за прозрачными элементами Liquid Glass."),
        GlassTweak(key: "SBExcludeDockShadow",
                   title: "Убрать тень дока",
                   detail: "Убирает тень за доком."),
        GlassTweak(key: "SBExcludeSearchShadow",
                   title: "Убрать тень поля поиска",
                   detail: "Убирает тень за полем поиска на экране «Домой»."),
        GlassTweak(key: "SBDisallowGlassTime",
                   title: "Отключить стеклянные часы на экране блокировки",
                   detail: "Запрещает времени на экране блокировки использовать Liquid Glass."),
        GlassTweak(key: "SBDisallowGlassButtons",
                   title: "Отключить стеклянные кнопки",
                   detail: "Запрещает кнопкам SpringBoard использовать материал Liquid Glass."),
        GlassTweak(key: "SBDisallowGlassLockScreen",
                   title: "Отключить стекло на экране блокировки",
                   detail: "Отключает Liquid Glass на всём экране блокировки.")
    ]
}

enum LiquidGlassError: LocalizedError {
    case access(String)
    case plist(String)
    case io(String)
    case noBackup

    var errorDescription: String? {
        switch self {
        case .access(let detail): return detail
        case .plist(let detail): return detail
        case .io(let detail): return detail
        case .noBackup: return "Сохранённого бэкапа .GlobalPreferences нет."
        }
    }
}

enum GlassChange {
    case set(Any)
    case remove
}

struct GlassApplyOutcome {
    let wrote: Int
    let anyOff: Bool
}

struct LiquidGlassSnapshot {
    let state: [String: Bool]
    let hasBackup: Bool
}

enum LiquidGlassAccess {
    static let libraryPath = "/private/var/mobile/Library"
    static let prefsDir = libraryPath + "/Preferences"
    static let globalPath = prefsDir + "/.GlobalPreferences.plist"

    private static let lock = NSLock()

    private static func dict(_ value: Any?) -> [AnyHashable: Any] {
        value as? [AnyHashable: Any] ?? [:]
    }

    private static func canOpen(_ path: String, flags: Int32) -> Bool {
        let fd = open(path, flags | O_CLOEXEC)
        if fd >= 0 {
            close(fd)
            return true
        }
        return false
    }

    static func canReadWriteGlobal() -> Bool {
        canOpen(globalPath, flags: O_RDWR)
    }

    static func canReadGlobal() -> Bool {
        canOpen(globalPath, flags: O_RDONLY)
    }

    /// Obtains a hotd0g sandbox extension for the Library root. On iOS 27
    /// Library/Preferences itself is often refused, while a Library-root token
    /// covers its descendants (the same route Passcode Changer uses for
    /// Library/Caches/TelephonyUI-*).
    static func prepare() throws {
        lock.lock()
        defer { lock.unlock() }
        if canReadWriteGlobal() { return }

        let connect = dict(hd_connect())
        guard connect["ok"] as? Bool ?? false else {
            let detail = (connect["detail"] as? String)
                ?? (connect["error"] as? String)
                ?? (connect["control"] as? String)
                ?? "unknown"
            throw LiquidGlassError.access(
                "hotd0g XPC не подключён: \(detail)\n"
                + "В LiveContainer включи «Использовать ИД пакета LiveContainer», затем нажми Try → hotd0g."
            )
        }

        var attempts: [String] = []
        func attempt(_ label: String, _ result: [AnyHashable: Any]) -> Bool {
            if result["ok"] as? Bool ?? false {
                let token = result["tokenClass"] as? String ?? "token"
                attempts.append("\(label): ok (\(token))")
            } else {
                let detail = (result["error"] as? String)
                    ?? (result["detail"] as? String)
                    ?? (result["stage"] as? String)
                    ?? "отказано"
                attempts.append("\(label): \(detail)")
            }
            return canReadWriteGlobal()
        }

        if attempt("Photos Library", dict(hd_photos_grant(libraryPath))) { return }
        if attempt("fid Library", dict(hd_fid_grant(libraryPath))) { return }
        if attempt("bookmark Library", dict(hd_grant(libraryPath))) { return }

        for path in [prefsDir, globalPath] {
            if attempt("Photos \(path)", dict(hd_photos_grant(path))) { return }
            if attempt("fid \(path)", dict(hd_fid_grant(path))) { return }
            if attempt("bookmark \(path)", dict(hd_grant(path))) { return }
        }

        let readable = canReadGlobal()
        let probeFD = open(globalPath, O_WRONLY | O_CLOEXEC)
        let code = probeFD < 0 ? errno : 0
        if probeFD >= 0 { close(probeFD) }
        let writeDetail = code == 0
            ? "OK"
            : "\(String(cString: strerror(code))) (errno \(code))"
        throw LiquidGlassError.access(
            "Не удалось открыть .GlobalPreferences для записи через hotd0g.\n"
            + "Чтение: \(readable ? "OK" : "нет"), запись: \(writeDetail).\n"
            + attempts.suffix(8).joined(separator: "\n")
        )
    }
}

enum LiquidGlassPrefs {
    private static let fm = FileManager.default

    private static var backupURL: URL {
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("LiquidGlassOriginals", isDirectory: true)
            .appendingPathComponent("GlobalPreferences.plist")
    }

    static var hasBackup: Bool {
        fm.fileExists(atPath: backupURL.path)
    }

    // MARK: - Read

    private static func readDictionary() throws -> [String: Any] {
        let url = URL(fileURLWithPath: LiquidGlassAccess.globalPath)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw LiquidGlassError.io("Не удалось прочитать .GlobalPreferences.plist: \(error.localizedDescription)")
        }
        do {
            let obj = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            guard let dict = obj as? [String: Any] else {
                throw LiquidGlassError.plist(".GlobalPreferences.plist имеет неожиданный формат (не словарь).")
            }
            return dict
        } catch let error as LiquidGlassError {
            throw error
        } catch {
            throw LiquidGlassError.plist("Не удалось разобрать .GlobalPreferences.plist: \(error.localizedDescription)")
        }
    }

    private static func state(from dict: [String: Any]) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for tweak in LiquidGlassCatalog.tweaks {
            if tweak.onValue != nil {
                result[tweak.key] = dict[tweak.key] != nil
            } else if let value = dict[tweak.key] as? Bool {
                result[tweak.key] = value
            } else if let value = dict[tweak.key] as? NSNumber {
                result[tweak.key] = value.boolValue
            } else {
                result[tweak.key] = false
            }
        }
        return result
    }

    static func load() throws -> LiquidGlassSnapshot {
        try LiquidGlassAccess.prepare()
        let dict = try readDictionary()
        return LiquidGlassSnapshot(state: state(from: dict), hasBackup: hasBackup)
    }

    // MARK: - Original-value backup

    private static func originals() throws -> [String: [Any]] {
        let url = backupURL
        guard fm.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        let obj = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let raw = obj as? [String: Any] else {
            throw LiquidGlassError.plist("Повреждён бэкап оригинальных значений .GlobalPreferences.")
        }
        var result: [String: [Any]] = [:]
        for (key, value) in raw {
            guard let list = value as? [Any] else {
                throw LiquidGlassError.plist("Повреждён бэкап ключа \(key) в .GlobalPreferences.")
            }
            result[key] = list
        }
        return result
    }

    private static func saveSnapshot(keys: [String], current: [String: Any]) throws {
        var saved = try originals()
        var changed = false
        for key in keys where saved[key] == nil {
            if let value = current[key] {
                saved[key] = [value]
            } else {
                saved[key] = []
            }
            changed = true
        }
        guard changed else { return }
        let url = backupURL
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: saved, format: .binary, options: 0)
        try data.write(to: url, options: .atomic)
    }

    // MARK: - Write

    private static func writeInPlace(_ path: String, data: Data) throws {
        let fd = open(path, O_WRONLY | O_TRUNC | O_CLOEXEC)
        guard fd >= 0 else {
            let code = errno
            throw LiquidGlassError.io("Не удалось открыть .GlobalPreferences для записи: \(String(cString: strerror(code))) (errno \(code))")
        }
        defer { close(fd) }
        var offset = 0
        try data.withUnsafeBytes { raw in
            while offset < raw.count {
                let written = Darwin.write(fd, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    let code = errno
                    throw LiquidGlassError.io("Ошибка записи .GlobalPreferences: \(String(cString: strerror(code))) (errno \(code))")
                }
                if written == 0 {
                    throw LiquidGlassError.io("Ошибка записи .GlobalPreferences: записано 0 байт.")
                }
                offset += written
            }
        }
        guard fsync(fd) == 0 else {
            let code = errno
            throw LiquidGlassError.io("Ошибка fsync .GlobalPreferences: \(String(cString: strerror(code))) (errno \(code))")
        }
    }

    private static func writeChanges(_ changes: [String: GlassChange],
                                     captureOriginals: Bool,
                                     log: (String) -> Void) throws -> GlassApplyOutcome {
        guard !changes.isEmpty else { return GlassApplyOutcome(wrote: 0, anyOff: false) }
        try LiquidGlassAccess.prepare()
        var dict = try readDictionary()

        if captureOriginals {
            try saveSnapshot(keys: Array(changes.keys), current: dict)
        }

        var anyOff = false
        for (key, change) in changes {
            switch change {
            case .set(let value):
                dict[key] = value
                if let boolValue = value as? Bool, !boolValue { anyOff = true }
            case .remove:
                dict.removeValue(forKey: key)
                anyOff = true
            }
        }

        let data: Data
        do {
            data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        } catch {
            throw LiquidGlassError.plist("Не удалось сериализовать .GlobalPreferences: \(error.localizedDescription)")
        }

        try writeInPlace(LiquidGlassAccess.globalPath, data: data)

        guard let readBack = try? Data(contentsOf: URL(fileURLWithPath: LiquidGlassAccess.globalPath)),
              readBack == data else {
            throw LiquidGlassError.io("Проверка записи не прошла: .GlobalPreferences изменился сразу после записи (возможно, cfprefsd вернул старые значения).")
        }

        log("wrote \(changes.count) key(s) directly to .GlobalPreferences.plist (reboot required)")
        return GlassApplyOutcome(wrote: changes.count, anyOff: anyOff)
    }

    static func apply(changes: [String: GlassChange],
                      log: (String) -> Void = { _ in }) throws -> GlassApplyOutcome {
        try writeChanges(changes, captureOriginals: true, log: log)
    }

    static func restore(log: (String) -> Void = { _ in }) throws -> GlassApplyOutcome {
        let saved = try originals()
        guard !saved.isEmpty else { throw LiquidGlassError.noBackup }
        var changes: [String: GlassChange] = [:]
        for (key, values) in saved {
            if let original = values.first {
                changes[key] = .set(original)
            } else {
                changes[key] = .remove
            }
        }
        let outcome = try writeChanges(changes, captureOriginals: false, log: log)
        try? fm.removeItem(at: backupURL)
        return outcome
    }
}
