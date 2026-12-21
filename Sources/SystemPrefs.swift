// SPDX-License-Identifier: GPL-3.0-only
// Direct preference edits with per-key snapshots, adapted from
// Mikasa-san/Samae (GPL-3.0) for SharkTweaksRework.

import Foundation
import Darwin

enum PlistDomain: String, CaseIterable {
    case springboard = "com.apple.springboard"
    case globalPreferences = ".GlobalPreferences"
    case camera = "com.apple.camera"
    case sharingd = "com.apple.sharingd"
    case coreAnimation = "com.apple.coreanimation"
    case pasteboard = "com.apple.Pasteboard"
    case accessibility = "com.apple.Accessibility"
    case safari = "com.apple.mobilesafari"
    case coreMotion = "com.apple.CoreMotion"
    case appStore = "com.apple.AppStore"
    case backboardd = "com.apple.backboardd"
    case wifiUI = "com.apple.wifi.ui"
    case uiKit = "com.apple.UIKit"
    case softwareUpdateServices = "com.apple.softwareupdateservicesd"
    case mobileSoftwareUpdate = "com.apple.MobileSoftwareUpdate"
    case demoSettings = "com.apple.demo-settings"
    // Diagnostic-profile managed-defaults domains (Experimental page).
    case mobileBluetoothDebug = "com.apple.MobileBluetooth.debug"
    case coreCaptureBT = "com.apple.corecapture.configure.bt"
    case apsd = "com.apple.apsd"
    case persistentConnection = "com.apple.persistentconnection"
    case assistantLogging = "com.apple.assistant.logging"
    case voiceTrigger = "com.apple.voicetrigger"
    case voiceServicesLogging = "com.apple.voiceserviceslogging"
    case commcenter = "com.apple.commcenter"
    case ccPerformanceTrace = "com.apple.control-center.PerformanceTraceModule"
    case coreAudioCAReporting = "com.apple.coreaudio.careporting"
    case tailspin = "com.apple.tailspin"
    case powerlogd = "com.apple.powerlogd"
    case locationd = "com.apple.locationd"
    case gpsd = "gpsd"
    case homed = "com.apple.homed"
    case tapToRadar = "com.apple.TapToRadar"
    case wifiApp = "com.apple.wifi.app"
    case chronod = "com.apple.chronod"

    var fileName: String { rawValue + ".plist" }
}

enum PlistStoreError: LocalizedError {
    case io(String)
    var errorDescription: String? {
        switch self {
        case .io(let s): return "Ошибка чтения/записи: " + s
        }
    }
}

private enum PrefsFileIO {
    static func canOpenDir(_ path: String) -> Bool {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if fd >= 0 { close(fd); return true }
        return false
    }

    static func readOptional(_ path: String) throws -> Data? {
        let fd = open(path, O_RDONLY | O_CLOEXEC)
        if fd < 0 {
            if errno == ENOENT { return nil }
            let code = errno
            throw PlistStoreError.io("Не удалось открыть \(path): \(String(cString: strerror(code))) (errno \(code))")
        }
        defer { close(fd) }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                let code = errno
                throw PlistStoreError.io("Ошибка чтения \(path): \(String(cString: strerror(code))) (errno \(code))")
            }
            if count == 0 { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data
    }

    static func writeCreate(_ path: String, data: Data) throws {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard fd >= 0 else {
            let code = errno
            throw PlistStoreError.io("Не удалось открыть \(path) для записи: \(String(cString: strerror(code))) (errno \(code))")
        }
        defer { close(fd) }
        var offset = 0
        try data.withUnsafeBytes { raw in
            while offset < raw.count {
                let written = Darwin.write(fd, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    let code = errno
                    throw PlistStoreError.io("Ошибка записи \(path): \(String(cString: strerror(code))) (errno \(code))")
                }
                if written == 0 {
                    throw PlistStoreError.io("Ошибка записи \(path): записано 0 байт.")
                }
                offset += written
            }
        }
        guard fsync(fd) == 0 else {
            let code = errno
            throw PlistStoreError.io("Ошибка fsync \(path): \(String(cString: strerror(code))) (errno \(code))")
        }
    }
}

private enum PrefsLibraryAccess {
    private static let lock = NSRecursiveLock()
    static let directory = "/private/var/mobile/Library/Preferences"

    static func ensure() throws {
        lock.lock()
        defer { lock.unlock() }
        if PrefsFileIO.canOpenDir(directory) { return }

        let conn = hd_connect() as? [AnyHashable: Any] ?? [:]
        guard conn["ok"] as? Bool ?? false else {
            let detail = (conn["detail"] as? String) ?? (conn["error"] as? String) ?? "XPC connect failed"
            throw PlistStoreError.io("hotd0g XPC не подключён: \(detail). Нажми Try → hotd0g.")
        }

        var details: [String] = []
        func dict(_ value: Any?) -> [AnyHashable: Any] {
            value as? [AnyHashable: Any] ?? [:]
        }
        let paths = ["/private/var/mobile/Library", directory]
        for path in paths {
            for (label, result) in [
                ("photos", dict(hd_photos_grant(path))),
                ("fid", dict(hd_fid_grant(path))),
                ("bookmark", dict(hd_grant(path)))
            ] {
                if PrefsFileIO.canOpenDir(directory) { return }
                let ok = result["ok"] as? Bool ?? false
                if !ok {
                    let detail = (result["error"] as? String)
                        ?? (result["detail"] as? String)
                        ?? (result["stage"] as? String)
                        ?? "отказано"
                    details.append("\(label) \(path): \(detail)")
                }
            }
        }
        throw PlistStoreError.io(
            "Не удалось открыть Library/Preferences через hotd0g.\n" + details.suffix(6).joined(separator: "\n")
        )
    }
}

final class PlistStore {
    static let shared = PlistStore()

    let accessMethod = "hotd0g · Library/Preferences"
    private let recordKey = "SharkTweaks.prefs.written.v1"

    private var snapshotDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SharkTweaks", isDirectory: true)
            .appendingPathComponent("PreferenceBackups", isDirectory: true)
    }

    // MARK: - Keys written (for restore)

    private func recordedKeys(_ domain: PlistDomain) -> [String] {
        let map = UserDefaults.standard.dictionary(forKey: recordKey) as? [String: [String]] ?? [:]
        return map[domain.rawValue] ?? []
    }

    private func snapshotURL(_ domain: PlistDomain) -> URL {
        snapshotDirectory.appendingPathComponent(domain.fileName)
    }

    /// An empty array records an originally absent key. A single element preserves
    /// its exact plist value, including an explicit false or an empty collection.
    private func originals(_ domain: PlistDomain) throws -> [String: [Any]] {
        let url = snapshotURL(domain)
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        guard let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let raw = obj as? [String: Any], !raw.isEmpty else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var values: [String: [Any]] = [:]
        for (key, value) in raw {
            guard let list = value as? [Any], list.count <= 1 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            values[key] = list
        }
        return values
    }

    private func snapshot(_ domain: PlistDomain, keys: [String], current: [String: Any]) throws {
        var saved = try originals(domain)
        let legacy = Set(recordedKeys(domain))
        for key in keys where saved[key] == nil && !legacy.contains(key) {
            saved[key] = current[key].map { [$0] } ?? []
        }
        guard !saved.isEmpty else { return }
        let url = snapshotURL(domain)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = try PropertyListSerialization.data(fromPropertyList: saved, format: .binary, options: 0)
        try bytes.write(to: url, options: .atomic)
    }

    private func clearRecorded(_ domain: PlistDomain) {
        var map = UserDefaults.standard.dictionary(forKey: recordKey) as? [String: [String]] ?? [:]
        map.removeValue(forKey: domain.rawValue)
        UserDefaults.standard.set(map, forKey: recordKey)
    }

    // MARK: - Direct system plist I/O via hotd0g

    func value(forKey key: String, domain: PlistDomain) -> Any? {
        readDiskDictionary(domain)?[key]
    }

    func dictionary(for domain: PlistDomain) -> [String: Any] {
        readDiskDictionary(domain) ?? [:]
    }

    func allKeys(_ domain: PlistDomain) -> [String] {
        Array(dictionary(for: domain).keys).sorted()
    }

    private func readDiskDictionary(_ domain: PlistDomain) -> [String: Any]? {
        guard (try? PrefsLibraryAccess.ensure()) != nil else { return nil }
        let path = PrefsLibraryAccess.directory + "/" + domain.fileName
        guard let data = try? PrefsFileIO.readOptional(path), !data.isEmpty,
              let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let parsed = obj as? [String: Any] else { return nil }
        return parsed
    }

    func hasBackup(_ domain: PlistDomain) -> Bool {
        !recordedKeys(domain).isEmpty || FileManager.default.fileExists(atPath: snapshotURL(domain).path)
    }

    private func decodeDictionary(_ data: Data, at url: URL) throws -> [String: Any] {
        let value = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let dictionary = value as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: url])
        }
        return dictionary
    }

    // MARK: - Write

    static let reassertDefaultsKey = "SharkTweaks.reassertWrites"

    @discardableResult
    func write(_ domain: PlistDomain, changes: [String: Any?], log: (String) -> Void) throws -> Bool {
        guard !changes.isEmpty else { return false }
        try writeFileFallback(domain, changes: changes, captureOriginals: true, log: log)
        guard UserDefaults.standard.bool(forKey: Self.reassertDefaultsKey) else { return false }
        reinforce(domain, changes: changes, log: log)
        let didRevert = systemReverted(domain, changes: changes)
        if didRevert { log("⚠️ \(domain.fileName): система вернула старые значения") }
        return didRevert
    }

    private func systemReverted(_ domain: PlistDomain, changes: [String: Any?]) -> Bool {
        Thread.sleep(forTimeInterval: 1.0)
        let url = URL(fileURLWithPath: PrefsLibraryAccess.directory + "/" + domain.fileName)
        guard let data = try? Data(contentsOf: url),
              let dict = try? decodeDictionary(data, at: url) else { return false }
        for (key, value) in changes {
            if let value {
                if !Self.plistEqual(dict[key], value) { return true }
            } else if dict[key] != nil {
                return true
            }
        }
        return false
    }

    private static func plistEqual(_ a: Any?, _ b: Any?) -> Bool {
        guard let a = a as? NSObject else { return b == nil }
        guard let b = b as? NSObject else { return false }
        return a.isEqual(b)
    }

    private func reinforce(_ domain: PlistDomain, changes: [String: Any?], log: (String) -> Void) {
        for _ in 1...6 {
            Thread.sleep(forTimeInterval: 0.4)
            do {
                try writeFileFallback(domain, changes: changes, captureOriginals: false, log: { _ in })
            } catch {
                break
            }
        }
        log("re-asserted \(changes.count) key(s) in \(domain.fileName) over several rounds to beat cfprefsd")
    }

    private func writeFileFallback(_ domain: PlistDomain, changes: [String: Any?],
                                   captureOriginals: Bool, log: (String) -> Void) throws {
        do {
            try PrefsLibraryAccess.ensure()
        } catch {
            throw PlistStoreError.io("Нет доступа к Library/Preferences: \(error.localizedDescription)")
        }
        let path = PrefsLibraryAccess.directory + "/" + domain.fileName
        let url = URL(fileURLWithPath: path)
        let existing = try PrefsFileIO.readOptional(path)
        var dict: [String: Any]
        if let existing, !existing.isEmpty {
            dict = try decodeDictionary(existing, at: url)
        } else {
            dict = [:]
        }
        if captureOriginals {
            try snapshot(domain, keys: Array(changes.keys), current: dict)
        }
        for (key, value) in changes {
            if let value {
                dict[key] = value
            } else {
                dict.removeValue(forKey: key)
            }
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) else {
            throw PlistStoreError.io("не удалось закодировать \(domain.fileName)")
        }
        do {
            try PrefsFileIO.writeCreate(path, data: data)
        } catch {
            throw PlistStoreError.io("\(domain.fileName) не записывается: \(error.localizedDescription)")
        }
        guard let readback = try PrefsFileIO.readOptional(path), readback == data else {
            throw PlistStoreError.io("проверка записи не прошла: \(domain.fileName)")
        }
        log("wrote \(changes.count) key(s) directly to \(domain.fileName) (reboot required)")
    }

    // MARK: - Restore

    @discardableResult
    func restore(_ domain: PlistDomain, log: (String) -> Void) throws -> Bool {
        let saved = try originals(domain)
        var changes: [String: Any?] = [:]
        for key in recordedKeys(domain) {
            changes.updateValue(nil, forKey: key)
        }
        for (key, values) in saved {
            changes.updateValue(values.first, forKey: key)
        }
        guard !changes.isEmpty else { return false }
        try writeFileFallback(domain, changes: changes, captureOriginals: false, log: log)
        if !saved.isEmpty {
            try? FileManager.default.removeItem(at: snapshotURL(domain))
        }
        clearRecorded(domain)
        return true
    }

    // MARK: - Diagnostics

    func diagnostics() -> String {
        var lines: [String] = ["access: \(accessMethod)"]
        for domain in PlistDomain.allCases {
            let saved = (try? originals(domain)) ?? [:]
            let recorded = Set(recordedKeys(domain)).union(saved.keys).sorted()
            lines.append("\(domain.rawValue): written=\(recorded.count)")
            var sample: [String] = []
            for key in recorded.prefix(6) {
                if let v = value(forKey: key, domain: domain) { sample.append("\(key)=\(v)") }
            }
            if !sample.isEmpty { lines.append("   " + sample.joined(separator: ", ")) }
        }
        return lines.joined(separator: "\n")
    }
}
