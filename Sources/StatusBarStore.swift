// SPDX-License-Identifier: GPL-3.0-only
// Status bar overrides via hotd0g, adapted from Mikasa-san/Samae (GPL-3.0)
// for SharkTweaksRework.
//
// SpringBoard reads /var/mobile/Library/SpringBoard/StatusBarOverrides.archive
// on iOS 27+ (binary NSKeyedArchiver plist) and the classic statusBarOverrides
// struct on older systems. Both are written through a hotd0g Library-root token.

import Foundation
import Darwin

enum StatusBarStoreError: LocalizedError {
    case lease(String)
    case io(String)

    var errorDescription: String? {
        switch self {
        case .lease(let s): return "Не удалось получить доступ: " + s
        case .io(let s): return "Ошибка чтения/записи: " + s
        }
    }
}

/// The user-facing override set. Each `…On` flag gates its value.
struct StatusBarConfig: Equatable, Codable {
    var carrierOn = false
    var carrier = ""
    var cellularType = 10
    var secondaryCarrierOn = false
    var secondaryCarrier = ""
    var timeOn = false
    var time = ""
    var batteryOn = false
    var battery = 100
    var gsmOn = false
    var gsmBars = 4
    var secondaryGsmOn = false
    var secondaryGsmBars = 4
    var wifiOn = false
    var wifiBars = 3
    var breadcrumbOn = false
    var breadcrumb = ""
    var hideVPN = false
    var hideLocation = false
    var hideRotationLock = false
    var hideAlarm = false
    var hideRingerSilence = false
    var hideQuietMode = false
    var hideBluetooth = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        carrierOn = try c.decodeIfPresent(Bool.self, forKey: .carrierOn) ?? false
        carrier = try c.decodeIfPresent(String.self, forKey: .carrier) ?? ""
        cellularType = try c.decodeIfPresent(Int.self, forKey: .cellularType) ?? 10
        secondaryCarrierOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryCarrierOn) ?? false
        secondaryCarrier = try c.decodeIfPresent(String.self, forKey: .secondaryCarrier) ?? ""
        timeOn = try c.decodeIfPresent(Bool.self, forKey: .timeOn) ?? false
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? ""
        batteryOn = try c.decodeIfPresent(Bool.self, forKey: .batteryOn) ?? false
        battery = try c.decodeIfPresent(Int.self, forKey: .battery) ?? 100
        gsmOn = try c.decodeIfPresent(Bool.self, forKey: .gsmOn) ?? false
        gsmBars = try c.decodeIfPresent(Int.self, forKey: .gsmBars) ?? 4
        secondaryGsmOn = try c.decodeIfPresent(Bool.self, forKey: .secondaryGsmOn) ?? false
        secondaryGsmBars = try c.decodeIfPresent(Int.self, forKey: .secondaryGsmBars) ?? 4
        wifiOn = try c.decodeIfPresent(Bool.self, forKey: .wifiOn) ?? false
        wifiBars = try c.decodeIfPresent(Int.self, forKey: .wifiBars) ?? 3
        breadcrumbOn = try c.decodeIfPresent(Bool.self, forKey: .breadcrumbOn) ?? false
        breadcrumb = try c.decodeIfPresent(String.self, forKey: .breadcrumb) ?? ""
        hideVPN = try c.decodeIfPresent(Bool.self, forKey: .hideVPN) ?? false
        hideLocation = try c.decodeIfPresent(Bool.self, forKey: .hideLocation) ?? false
        hideRotationLock = try c.decodeIfPresent(Bool.self, forKey: .hideRotationLock) ?? false
        hideAlarm = try c.decodeIfPresent(Bool.self, forKey: .hideAlarm) ?? false
        hideRingerSilence = try c.decodeIfPresent(Bool.self, forKey: .hideRingerSilence) ?? false
        hideQuietMode = try c.decodeIfPresent(Bool.self, forKey: .hideQuietMode) ?? false
        hideBluetooth = try c.decodeIfPresent(Bool.self, forKey: .hideBluetooth) ?? false
    }

    var isEmpty: Bool { self == StatusBarConfig() }

    var hasHiddenIcons: Bool {
        hideVPN || hideLocation || hideRotationLock || hideAlarm || hideRingerSilence || hideQuietMode || hideBluetooth
    }

    var hasCarrierName: Bool {
        (carrierOn && !carrier.isEmpty) || (secondaryCarrierOn && !secondaryCarrier.isEmpty)
    }

    var hasAnyArchiveOverride: Bool {
        hasCarrierName
            || (timeOn && !time.isEmpty)
            || batteryOn
            || gsmOn
            || secondaryGsmOn
            || wifiOn
            || (breadcrumbOn && !breadcrumb.isEmpty)
            || hasHiddenIcons
    }

    /// Only undo a previously applied override. Incomplete text fields must still
    /// go through validation instead of triggering a restore.
    func removesLastOverride(from previous: StatusBarConfig) -> Bool {
        previous.hasAnyArchiveOverride && !hasAnyArchiveOverride
            && !carrierOn && !secondaryCarrierOn && !timeOn && !breadcrumbOn
    }

    func toNative() -> SharkStatusBarConfig {
        var c = SharkStatusBarConfig()
        c.overrideCarrier = carrierOn ? 1 : 0
        c.overrideSecondaryCarrier = secondaryCarrierOn ? 1 : 0
        c.overrideTime = timeOn ? 1 : 0
        c.overrideBattery = batteryOn ? 1 : 0
        c.batteryCapacity = Int32(battery)
        c.overrideGSMBars = gsmOn ? 1 : 0
        c.gsmBars = Int32(gsmBars)
        c.overrideSecondaryGSMBars = secondaryGsmOn ? 1 : 0
        c.secondaryGsmBars = Int32(secondaryGsmBars)
        c.overrideWiFiBars = wifiOn ? 1 : 0
        c.wifiBars = Int32(wifiBars)
        c.overrideBreadcrumb = breadcrumbOn ? 1 : 0
        setCString(carrier, into: &c.carrier)
        setCString(secondaryCarrier, into: &c.secondaryCarrier)
        setCString(time, into: &c.timeText)
        setCString(breadcrumb, into: &c.breadcrumb)
        return c
    }
}

/// Copies a Swift string into a fixed C char array tuple, truncating to fit.
private func setCString<T>(_ s: String, into dest: inout T) {
    withUnsafeMutableBytes(of: &dest) { raw in
        guard let base = raw.baseAddress else { return }
        let cap = raw.count
        memset(base, 0, cap)
        let bytes = Array(s.utf8.prefix(cap - 1))
        bytes.withUnsafeBytes { src in
            if let s = src.baseAddress { memcpy(base, s, bytes.count) }
        }
    }
}

// MARK: - Presets and validation

struct StatusPreset: Codable, Identifiable, Equatable {
    let name: String
    let config: StatusBarConfig

    var id: String { name.lowercased() }
}

extension StatusBarConfig {
    /// The menu and reset-one-item control share the same visible switches.
    static let items: [(String, WritableKeyPath<StatusBarConfig, Bool>)] = [
        ("Имя оператора", \.carrierOn),
        ("Имя второй SIM", \.secondaryCarrierOn),
        ("Текст часов", \.timeOn),
        ("Процент батареи", \.batteryOn),
        ("Полоски сотовой сети", \.gsmOn),
        ("Полоски второй SIM", \.secondaryGsmOn),
        ("Полоски Wi-Fi", \.wifiOn),
        ("Скрыть VPN", \.hideVPN),
        ("Скрыть геолокацию", \.hideLocation),
        ("Скрыть блокировку поворота", \.hideRotationLock),
        ("Скрыть будильник", \.hideAlarm),
        ("Скрыть беззвучный режим", \.hideRingerSilence),
        ("Скрыть фокусирование", \.hideQuietMode),
        ("Скрыть Bluetooth", \.hideBluetooth)
    ]

    func validated(archive: Bool) throws -> StatusBarConfig {
        guard (0...100).contains(battery),
              (0...4).contains(gsmBars),
              (0...4).contains(secondaryGsmBars),
              (0...3).contains(wifiBars),
              [carrier, secondaryCarrier, time, breadcrumb].allSatisfy({
                  $0.utf8.count <= 1024 && !$0.contains("\0")
              }) else {
            throw StatusBarStoreError.io("Некорректные значения в конфигурации статус-бара.")
        }
        var value = self
        value.breadcrumbOn = false
        if !archive {
            value.hideVPN = false
            value.hideLocation = false
            value.hideRotationLock = false
            value.hideAlarm = false
            value.hideRingerSilence = false
            value.hideQuietMode = false
            value.hideBluetooth = false
        }
        return value
    }
}

private func validatedStatusPresets(_ presets: [StatusPreset], archive: Bool) throws -> [StatusPreset] {
    var names = Set<String>()
    return try presets.map { preset in
        let name = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 48, names.insert(name.lowercased()).inserted else {
            throw StatusBarStoreError.io("Некорректное имя пресета: пустое, длиннее 48 символов или уже существует.")
        }
        return StatusPreset(name: name, config: try preset.config.validated(archive: archive))
    }
}

// MARK: - Direct file I/O + hotd0g Library access

private enum StatusBarFileIO {
    static func canOpenDir(_ path: String) -> Bool {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if fd >= 0 { close(fd); return true }
        return false
    }

    static func canOpenFileRW(_ path: String) -> Bool {
        let fd = open(path, O_RDWR | O_CLOEXEC)
        if fd >= 0 { close(fd); return true }
        return false
    }

    static func readOptional(_ path: String) throws -> Data? {
        let fd = open(path, O_RDONLY | O_CLOEXEC)
        if fd < 0 {
            if errno == ENOENT { return nil }
            let code = errno
            throw StatusBarStoreError.io("Не удалось открыть \(path): \(String(cString: strerror(code))) (errno \(code))")
        }
        defer { close(fd) }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count < 0 {
                if errno == EINTR { continue }
                let code = errno
                throw StatusBarStoreError.io("Ошибка чтения \(path): \(String(cString: strerror(code))) (errno \(code))")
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
            throw StatusBarStoreError.io("Не удалось открыть \(path) для записи: \(String(cString: strerror(code))) (errno \(code))")
        }
        defer { close(fd) }
        var offset = 0
        try data.withUnsafeBytes { raw in
            while offset < raw.count {
                let written = Darwin.write(fd, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    let code = errno
                    throw StatusBarStoreError.io("Ошибка записи \(path): \(String(cString: strerror(code))) (errno \(code))")
                }
                if written == 0 {
                    throw StatusBarStoreError.io("Ошибка записи \(path): записано 0 байт.")
                }
                offset += written
            }
        }
        guard fsync(fd) == 0 else {
            let code = errno
            throw StatusBarStoreError.io("Ошибка fsync \(path): \(String(cString: strerror(code))) (errno \(code))")
        }
    }

    static func remove(_ path: String) throws {
        if unlink(path) != 0 && errno != ENOENT {
            let code = errno
            throw StatusBarStoreError.io("Не удалось удалить \(path): \(String(cString: strerror(code))) (errno \(code))")
        }
    }
}

final class StatusBarStore {
    static let shared = StatusBarStore()

    private let fm = FileManager.default
    private let file = "/private/var/mobile/Library/SpringBoard/statusBarOverrides"
    private let archiveFile = StatusBarArchive.path
    private let springBoardDir = "/private/var/mobile/Library/SpringBoard"

    /// iOS 27+ reads StatusBarOverrides.archive instead of the classic struct.
    var usesArchive: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
    }
    let accessMethod = "hotd0g · Library/SpringBoard"

    private var backupDirectory: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SharkTweaks", isDirectory: true)
            .appendingPathComponent("StatusBarBackup", isDirectory: true)
    }

    private var backupURL: URL { backupDirectory.appendingPathComponent("statusBarOverrides") }
    private var archiveBackupURL: URL { backupDirectory.appendingPathComponent("StatusBarOverrides.archive") }

    var hasBackup: Bool {
        fm.fileExists(atPath: (usesArchive ? archiveBackupURL : backupURL).path)
    }

    private func dict(_ value: Any?) -> [AnyHashable: Any] {
        value as? [AnyHashable: Any] ?? [:]
    }

    /// Obtains a hotd0g token for /private/var/mobile/Library so SpringBoard's
    /// override files underneath it can be read, created and removed.
    private func requireAccess() throws {
        if StatusBarFileIO.canOpenDir(springBoardDir) { return }
        if StatusBarFileIO.canOpenFileRW(file) || StatusBarFileIO.canOpenFileRW(archiveFile) { return }

        let conn = dict(hd_connect())
        guard conn["ok"] as? Bool ?? false else {
            let detail = (conn["detail"] as? String) ?? (conn["error"] as? String) ?? "XPC connect failed"
            throw StatusBarStoreError.lease("hotd0g XPC не подключён: \(detail). Нажми Try → hotd0g.")
        }

        var details: [String] = []
        func granted() -> Bool {
            StatusBarFileIO.canOpenDir(springBoardDir)
                || StatusBarFileIO.canOpenFileRW(file)
                || StatusBarFileIO.canOpenFileRW(archiveFile)
        }

        let paths = ["/private/var/mobile/Library", springBoardDir, file, archiveFile]
        for path in paths {
            for (label, result) in [
                ("photos", dict(hd_photos_grant(path))),
                ("fid", dict(hd_fid_grant(path))),
                ("bookmark", dict(hd_grant(path)))
            ] {
                if granted() { return }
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

        if StatusBarFileIO.canOpenDir("/private/var/mobile/Library") {
            try? fm.createDirectory(atPath: springBoardDir, withIntermediateDirectories: true)
            if granted() { return }
        }

        throw StatusBarStoreError.lease(
            "Не удалось открыть Library/SpringBoard через hotd0g.\n" + details.suffix(6).joined(separator: "\n")
        )
    }

    /// Snapshots the current override files before the first write.
    private func backupOriginalIfNeeded(log: (String) -> Void) throws {
        try fm.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: backupURL.path) {
            if let data = try StatusBarFileIO.readOptional(file) {
                try data.write(to: backupURL, options: .atomic)
                log("backed up original statusBarOverrides (\(data.count)B)")
            } else {
                try Data().write(to: backupURL, options: .atomic)
                log("no original statusBarOverrides; recorded empty backup")
            }
        }
        if !fm.fileExists(atPath: archiveBackupURL.path) {
            if let data = try StatusBarFileIO.readOptional(archiveFile) {
                try data.write(to: archiveBackupURL, options: .atomic)
                log("backed up original StatusBarOverrides.archive (\(data.count)B)")
            } else {
                try Data().write(to: archiveBackupURL, options: .atomic)
                log("no original StatusBarOverrides.archive; recorded empty backup")
            }
        }
    }

    func apply(_ config: StatusBarConfig, log: (String) -> Void) throws {
        try requireAccess()
        try backupOriginalIfNeeded(log: log)

        if usesArchive {
            guard config.hasAnyArchiveOverride else {
                throw StatusBarStoreError.io("Включи хотя бы одну настройку статус-бара перед применением.")
            }
            guard let data = StatusBarArchive.data(from: config) else {
                throw StatusBarStoreError.io("Не удалось собрать StatusBarOverrides.archive.")
            }
            try StatusBarFileIO.writeCreate(archiveFile, data: data)
            if let readback = try StatusBarFileIO.readOptional(archiveFile), readback == data {
                log("wrote + verified StatusBarOverrides.archive (\(data.count)B)")
            } else {
                throw StatusBarStoreError.io("Проверка записи не прошла: StatusBarOverrides.archive")
            }
            return
        }

        let data = SharkStatusBarOverrideData(config.toNative())
        try StatusBarFileIO.writeCreate(file, data: data)
        if let readback = try StatusBarFileIO.readOptional(file), readback == data {
            log("wrote + verified statusBarOverrides (\(data.count)B)")
        } else {
            throw StatusBarStoreError.io("Проверка записи не прошла: statusBarOverrides")
        }
    }

    func restore(log: (String) -> Void) throws {
        try requireAccess()
        // Stock iOS has neither statusBarOverrides nor StatusBarOverrides.archive.
        // Removing both directly avoids writing back a stale/modified backup
        // captured after a reinstall or bundle-ID change.
        try StatusBarFileIO.remove(file)
        log("removed statusBarOverrides")
        try StatusBarFileIO.remove(archiveFile)
        log("removed StatusBarOverrides.archive (reboot required; do not respring)")

        let activePath = usesArchive ? archiveFile : file
        if try StatusBarFileIO.readOptional(activePath) != nil {
            let name = usesArchive ? "StatusBarOverrides.archive" : "statusBarOverrides"
            throw StatusBarStoreError.io("Проверка удаления не прошла: \(name)")
        }
        try? fm.removeItem(at: backupURL)
        try? fm.removeItem(at: archiveBackupURL)
    }

    /// Force-deletes the status bar override files (both formats) so
    /// SpringBoard falls back to the real status bar. Ignores saved backups.
    func resetOverrides(log: (String) -> Void) throws {
        try requireAccess()
        try? StatusBarFileIO.remove(file)
        try? StatusBarFileIO.remove(archiveFile)
        log("deleted status bar override files")
        let activePath = usesArchive ? archiveFile : file
        if try StatusBarFileIO.readOptional(activePath) != nil {
            let name = (activePath as NSString).lastPathComponent
            throw StatusBarStoreError.io("Не удалось удалить \(name)")
        }
    }

    /// Match full restore without touching the inactive format or replaying stale backups.
    func restoreActiveOverride(log: (String) -> Void) throws {
        try requireAccess()
        let destination = usesArchive ? archiveFile : file
        let name = (destination as NSString).lastPathComponent
        try StatusBarFileIO.remove(destination)
        guard try StatusBarFileIO.readOptional(destination) == nil else {
            throw StatusBarStoreError.io("Проверка удаления не прошла: \(name)")
        }
        try? fm.removeItem(at: usesArchive ? archiveBackupURL : backupURL)
        log("removed and verified \(name)")
    }

    func diagnostics() -> String {
        var lines: [String] = []
        let connected = (dict(hd_connect())["ok"] as? Bool) ?? false
        lines.append("connect: " + (connected ? "ok" : "failed"))
        lines.append("route: \(usesArchive ? "StatusBarOverrides.archive (iOS 27+)" : "classic struct")")
        do {
            let current = try StatusBarFileIO.readOptional(file)
            lines.append("statusBarOverrides: \(current.map { "\($0.count)B" } ?? "absent") (struct \(SharkStatusBarOverrideDataSize())B)")
        } catch {
            lines.append("statusBarOverrides: read failed (\(error.localizedDescription))")
        }
        do {
            let archive = try StatusBarFileIO.readOptional(archiveFile)
            if let archive {
                let summary: String
                if let names = StatusBarArchive.carrierNames(from: archive) {
                    summary = "carrier=\(names.primary ?? "-")/\(names.secondary ?? "-")"
                } else {
                    summary = "carrier decode failed"
                }
                lines.append("StatusBarOverrides.archive: \(archive.count)B \(summary)")
            } else {
                lines.append("StatusBarOverrides.archive: absent")
            }
        } catch {
            lines.append("StatusBarOverrides.archive: read failed (\(error.localizedDescription))")
        }
        lines.append("backup: \(hasBackup)")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Model

@MainActor
final class StatusBarModel: ObservableObject {
    @Published var config = StatusBarConfig()
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var alertMessage: String?
    /// Controls whether the alert offers NeoSpring respring. Must stay false
    /// after an iOS 27+ restore/reset: respringing causes SpringBoard to write
    /// systemstatusd's cached override back to disk.
    @Published var offerRespring = false

    private var applied = StatusBarConfig()
    @Published private(set) var presets: [StatusPreset] = []
    @Published private(set) var presetError: String?

    private var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SharkTweaks", isDirectory: true)
    }
    private var configURL: URL { supportDirectory.appendingPathComponent("statusBar-config.json") }
    private var presetsURL: URL { supportDirectory.appendingPathComponent("status-presets.json") }

    /// Publish only after the atomic save. A corrupt existing file must not
    /// silently become an empty preset list on the next edit.
    func replacePresets(_ values: [StatusPreset]) throws {
        guard presetError == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let checked = try validatedStatusPresets(values, archive: usesArchive)
        let data = try JSONEncoder().encode(checked)
        guard data.count <= 2 * 1024 * 1024 else {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        try FileManager.default.createDirectory(at: presetsURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: presetsURL, options: .atomic)
        presets = checked
    }

    private func loadConfig() -> StatusBarConfig? {
        guard let data = try? Data(contentsOf: configURL),
              let saved = try? JSONDecoder().decode(StatusBarConfig.self, from: data) else { return nil }
        return saved
    }

    private func saveConfig(_ config: StatusBarConfig) {
        try? FileManager.default.createDirectory(at: configURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    var accessMethod: String { StatusBarStore.shared.accessMethod }
    var usesArchive: Bool { StatusBarStore.shared.usesArchive }
    var hasBackup: Bool { StatusBarStore.shared.hasBackup }

    // Saved preferences can outlive the archive or come from a previous encoder.
    var canApply: Bool {
        config != applied || (usesArchive && config.hasCarrierName)
    }

    init() {
        do {
            if FileManager.default.fileExists(atPath: presetsURL.path) {
                let data = try Data(contentsOf: presetsURL)
                let saved = try JSONDecoder().decode([StatusPreset].self, from: data)
                presets = try validatedStatusPresets(saved, archive: usesArchive)
            }
        } catch {
            presetError = error.localizedDescription
        }
        if let saved = loadConfig() {
            config = saved
            applied = saved
        }
    }

    func apply() async {
        guard !busy else { return }
        let desired = config
        let restoringLast = desired.removesLastOverride(from: applied)
        busy = true
        busyTitle = restoringLast ? "Восстановление…" : "Применение изменений…"
        let box: (error: Error?, logs: [String]) = await Task.detached(priority: .userInitiated) {
            var logs: [String] = []
            do {
                let store = StatusBarStore.shared
                if restoringLast {
                    try store.restoreActiveOverride { logs.append($0) }
                } else {
                    try store.apply(desired) { logs.append($0) }
                }
                return (nil, logs)
            } catch {
                logs.append("❌ \(error.localizedDescription)")
                return (error, logs)
            }
        }.value
        busy = false
        busyTitle = ""
        if let error = box.error {
            offerRespring = false
            alertMessage = "Ошибка: \(error.localizedDescription)"
            return
        }
        applied = desired
        saveConfig(desired)
        if restoringLast && usesArchive {
            offerRespring = false
            alertMessage = "Оригинальный статус-бар восстановлен. Перезагрузи устройство без Respring."
            return
        }
        offerRespring = true
        if usesArchive {
            alertMessage = "Статус-бар записан. Нажми Respring, чтобы применить. При последующем восстановлении сразу перезагружай устройство без Respring."
        } else {
            alertMessage = "Статус-бар записан. Нажми Respring, чтобы применить."
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true
        busyTitle = "Восстановление…"
        let box: (error: Error?, logs: [String]) = await Task.detached(priority: .userInitiated) {
            var logs: [String] = []
            do {
                try StatusBarStore.shared.restore { logs.append($0) }
                return (nil, logs)
            } catch {
                logs.append("❌ \(error.localizedDescription)")
                return (error, logs)
            }
        }.value
        busy = false
        busyTitle = ""
        if let error = box.error {
            offerRespring = false
            alertMessage = "Ошибка: \(error.localizedDescription)"
            return
        }
        config = StatusBarConfig()
        applied = config
        try? FileManager.default.removeItem(at: configURL)
        if StatusBarStore.shared.usesArchive {
            offerRespring = false
            alertMessage = "Архив статус-бара удалён. Сразу перезагрузи устройство без Respring — иначе SpringBoard вернёт старый override из кэша systemstatusd."
        } else {
            offerRespring = true
            alertMessage = "Статус-бар восстановлен. Нажми Respring, чтобы применить."
        }
    }

    func resetArchive() async {
        guard !busy else { return }
        busy = true
        busyTitle = "Сброс…"
        let box: (error: Error?, logs: [String]) = await Task.detached(priority: .userInitiated) {
            var logs: [String] = []
            do {
                try StatusBarStore.shared.resetOverrides { logs.append($0) }
                return (nil, logs)
            } catch {
                logs.append("❌ \(error.localizedDescription)")
                return (error, logs)
            }
        }.value
        busy = false
        busyTitle = ""
        if let error = box.error {
            offerRespring = false
            alertMessage = "Ошибка: \(error.localizedDescription)"
            return
        }
        config = StatusBarConfig()
        applied = config
        try? FileManager.default.removeItem(at: configURL)
        if StatusBarStore.shared.usesArchive {
            offerRespring = false
            alertMessage = "Override статус-бара удалён. Перезагрузи устройство без Respring, чтобы применить."
        } else {
            offerRespring = true
            alertMessage = "Override статус-бара удалён. Нажми Respring, чтобы применить."
        }
    }

}
