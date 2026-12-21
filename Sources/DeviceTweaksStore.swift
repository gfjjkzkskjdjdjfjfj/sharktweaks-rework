// SPDX-License-Identifier: GPL-3.0-only
// Device tweaks: MobileGestalt capabilities / Custom Device Name (logic
// adapted from huami1314/GestaltX, Mikasa-san/Samae and Erosion, GPL-3.0,
// with new backup and rollback code for SharkTweaksRework) and Lock Screen
// Footnote (SharedDeviceConfiguration.plist).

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

func plistValuesEqual(_ a: Any?, _ b: Any?) -> Bool {
    switch (a, b) {
    case (nil, nil):
        return true
    case (nil, _), (_, nil):
        return false
    case (let x?, let y?):
        if let nx = x as? NSNumber, let ny = y as? NSNumber {
            return nx.compare(ny) == .orderedSame
        }
        if let ax = x as? [Any], let ay = y as? [Any] {
            guard ax.count == ay.count else { return false }
            return zip(ax, ay).allSatisfy { plistValuesEqual($0.0, $0.1) }
        }
        if let dx = x as? [String: Any], let dy = y as? [String: Any] {
            guard dx.count == dy.count else { return false }
            return dx.allSatisfy { key, value in
                guard let other = dy[key] else { return false }
                return plistValuesEqual(value, other)
            }
        }
        return (x as AnyObject).isEqual(y)
    }
}

func plistSlotsEqual(_ a: [Any], _ b: [Any]) -> Bool {
    guard a.count == b.count else { return false }
    if a.isEmpty { return true }
    return plistValuesEqual(a.first, b.first)
}

// MARK: - GestaltX capability catalog

struct MGCapability: Identifiable {
    enum Category: String, CaseIterable, Identifiable {
        case display = "Дисплей"
        case device = "Устройство"
        case ipad = "iPad"
        case intelligence = "Интеллект"
        case advanced = "Дополнительно"

        var id: String { rawValue }
    }

    let id: String
    let category: Category
    let title: String
    let detail: String
    let keys: [String]
    let caution: Bool
    let values: [String: Any]?

    init(id: String, category: Category, title: String, detail: String,
         keys: [String], caution: Bool = false, values: [String: Any]? = nil) {
        self.id = id
        self.category = category
        self.title = title
        self.detail = detail
        self.keys = keys
        self.caution = caution
        self.values = values
    }

    func value(for key: String) -> Any {
        values?[key] ?? NSNumber(value: 1)
    }

    func isEnabled(in extra: [String: Any]) -> Bool {
        keys.allSatisfy { key in
            guard let current = extra[key] else { return false }
            return plistValuesEqual(current, value(for: key))
        }
    }

    static let all: [MGCapability] = [
        // Display
        MGCapability(id: "dynamicIsland", category: .display,
                     title: "Dynamic Island",
                     detail: "Включить альтернативную возможность Dynamic Island.",
                     keys: ["YlEtTtHlNesRBMal1CqRaA"]),
        MGCapability(id: "aod", category: .display,
                     title: "Always-On Display (AOD)",
                     detail: "Включить Always-On Display. Поведение зависит от панели; возможен повышенный расход батареи и риск выгорания.",
                     keys: ["2OOJf1VhaM7NxfRok3HbWQ", "j8/Omm6s1lsmTDFsXjsBfA"],
                     caution: true),
        MGCapability(id: "aodVibrancy", category: .display,
                     title: "AOD Vibrancy",
                     detail: "Настройка возможностей рендеринга Always-On Display.",
                     keys: ["ykpu7qyhqFweVMKtxNylWA"]),
        MGCapability(id: "aodHighLuminance", category: .display,
                     title: "High-Luminance Always-On Display",
                     detail: "Разрешить Always-On Display более высокую яркость.",
                     keys: ["7brdL5xrEUWnlF9C0kdg5A"]),
        MGCapability(id: "aodFlipbook", category: .display,
                     title: "Always-On Display Flipbook",
                     detail: "Включить виджеты-флипбуки AOD на экране блокировки.",
                     keys: ["aoJSd/MXk7M40NgXTM6x+g"]),
        MGCapability(id: "aodFlipbookCount", category: .display,
                     title: "AOD Flipbook Count",
                     detail: "Количество записей флипбука AOD. Экспериментально; допустимый диапазон зависит от сборки.",
                     keys: ["qqrspu7CpuPdZwSDxNY+Fg"],
                     caution: true,
                     values: ["qqrspu7CpuPdZwSDxNY+Fg": NSNumber(value: 3)]),
        MGCapability(id: "parallax", category: .display,
                     title: "Disable Wallpaper Parallax",
                     detail: "Отключить движение обоев при наклоне устройства.",
                     keys: ["UIParallaxCapability"],
                     values: ["UIParallaxCapability": NSNumber(value: 0)]),
        MGCapability(id: "hdrPhotoDisplay", category: .display,
                     title: "HDR Photo Display",
                     detail: "Включить настоящий HDR-рендеринг фотографий.",
                     keys: ["a1r7npIrhXsZ7SmKRKC1eA"]),
        MGCapability(id: "pwm", category: .display,
                     title: "Pulse Width Modulation",
                     detail: "Сообщать о поддержке PWM-диммирования. Поведение зависит от панели.",
                     keys: ["6IejgN+1Fmu5/QrZFOIeNw"],
                     caution: true),
        MGCapability(id: "displayPort", category: .display,
                     title: "DisplayPort Output",
                     detail: "Сообщать о поддержке DisplayPort. Нужно совместимое железо.",
                     keys: ["CoWnN4xo783YGn4wLrUatA"],
                     caution: true),
        MGCapability(id: "liquidGlass", category: .display,
                     title: "Liquid Glass Low-Power Rendering",
                     detail: "Использовать low-power рендеринг Liquid Glass на iOS 26 и новее.",
                     keys: ["SAGvsp6O6kAQ4fEfDJpC4Q"]),

        // Device
        MGCapability(id: "bootChime", category: .device,
                     title: "Boot & Shutdown Chime",
                     detail: "Включить звук включения и выключения устройства.",
                     keys: ["QHxt+hGLaBPbQJbXiUJX3w"]),
        MGCapability(id: "chargeLimit", category: .device,
                     title: "Charge Limit",
                     detail: "Показать настройки ограничения зарядки. Реальное управление зависит от железа.",
                     keys: ["37NVydb//GP/GrhuTN+exg"]),
        MGCapability(id: "tapToWake", category: .device,
                     title: "Tap to Wake",
                     detail: "Включить пробуждение экрана по касанию.",
                     keys: ["yZf3GTRMGTuwSV/lD7Cagw"]),
        MGCapability(id: "cameraControl", category: .device,
                     title: "Camera Control",
                     detail: "Показать настройки Camera Control. Физическая кнопка не добавляется.",
                     keys: ["CwvKxM2cEogD3p+HYgaW0Q", "oOV1jhJbdV3AddkcCg0AEA"]),
        MGCapability(id: "actionButton", category: .device,
                     title: "Action Button",
                     detail: "Показать страницу настроек Action Button.",
                     keys: ["cT44WE1EohiwRzhsZ8xEsw"]),
        MGCapability(id: "collisionSOS", category: .device,
                     title: "Collision SOS",
                     detail: "Показать обнаружение столкновений в экстренном SOS. Поддержка железа всё ещё требуется.",
                     keys: ["HCzWusHQwZDea6nNhaKndw"]),
        MGCapability(id: "audioMix", category: .device,
                     title: "Audio Mix",
                     detail: "Включить возможность Audio Mix для поддерживаемых медиа.",
                     keys: ["aVL5GE3tx0LSCI/ErfrJGA"]),
        MGCapability(id: "spatialFaceTimeAudio", category: .device,
                     title: "Spatial FaceTime Audio",
                     detail: "Включить пространственное аудио в FaceTime.",
                     keys: ["/EVOCjM/Nmb2roP5ebtEFA"]),

        // iPad
        MGCapability(id: "pencil", category: .ipad,
                     title: "Apple Pencil",
                     detail: "Показать настройки Apple Pencil. Поддержка железа всё ещё требуется.",
                     keys: ["yhHcB0iH0d1XzPO/CFd3ow"]),
        MGCapability(id: "stageManager", category: .ipad,
                     title: "Stage Manager",
                     detail: "Показать поддержку Stage Manager. Поведение зависит от устройства.",
                     keys: ["qeaj75wk3HF4DwQ8qbIi7g"],
                     caution: true),
        MGCapability(id: "ipadApps", category: .ipad,
                     title: "iPad App Compatibility",
                     detail: "Разрешить типы совместимости iPad-приложений на iPhone.",
                     keys: ["9MZ5AdH43csAUajl/dU+IQ"],
                     values: ["9MZ5AdH43csAUajl/dU+IQ": [1, 2]]),

        // Intelligence
        MGCapability(id: "ai", category: .intelligence,
                     title: "Apple Intelligence Capability",
                     detail: "Установить флаг генеративных моделей. Доступность также зависит от железа, региона и сервисов Apple.",
                     keys: ["A62OafQ85EJAiiqKn4agtg"]),
        MGCapability(id: "siriAIMode", category: .intelligence,
                     title: "Siri AI Mode",
                     detail: "Установить SiriMode в 2 без подмены железа. Экспериментально; загрузка ресурсов и доступность не гарантируются.",
                     keys: ["a3n5T9sFtlyQ74NEp9ESxg"],
                     caution: true,
                     values: ["a3n5T9sFtlyQ74NEp9ESxg": NSNumber(value: 2)]),
        MGCapability(id: "siriOnDevice", category: .intelligence,
                     title: "On-Device Siri",
                     detail: "Siri использует зависящий от устройства тип capability. Изменение может повлиять на интерфейс Siri в Apple Intelligence.",
                     keys: ["K/R1GfGfCkXvEhaPS2Vrng"],
                     caution: true),
        MGCapability(id: "audioIntelligence", category: .intelligence,
                     title: "Audio Intelligence",
                     detail: "Сообщать о поддержке аудио-интеллекта iOS 27.",
                     keys: ["rb2tKZxlj0Gm2tBmUQSLqQ"],
                     caution: true),
        MGCapability(id: "personalTranslator", category: .intelligence,
                     title: "Personal Translator",
                     detail: "Сообщать о поддержке персонального переводчика.",
                     keys: ["M1n2sAqf33NAOgZRGxQYBA"],
                     caution: true),
        MGCapability(id: "photosCleanUp", category: .intelligence,
                     title: "Photos Clean Up",
                     detail: "Сообщать о поддержке функции Clean Up (inpainting) в Фото.",
                     keys: ["XNCjqOupLM/S8fNyxRNQTA"],
                     caution: true),
        MGCapability(id: "handwritingSynthesis", category: .intelligence,
                     title: "Handwriting Synthesis",
                     detail: "Сообщать о поддержке синтеза рукописного текста.",
                     keys: ["YgYIIViDt1kgzyIsIV61vA"],
                     caution: true),
        MGCapability(id: "alwaysListeningSiri", category: .intelligence,
                     title: "Always-Listening Hey Siri",
                     detail: "Сообщать о поддержке постоянно слушающей Hey Siri.",
                     keys: ["TusANsf9Lfe3P/9fIXXSrQ"],
                     caution: true),

        // Advanced
        MGCapability(id: "internal", category: .advanced,
                     title: "Apple Internal Features",
                     detail: "Показать внутренние меню Apple. Некоторые системные сервисы могут работать иначе.",
                     keys: ["EqrsVvjcYDdxHBiQmGhAWw"],
                     caution: true),
        MGCapability(id: "storage", category: .advanced,
                     title: "Internal Build",
                     detail: "Изменить общесистемный флаг InternalBuild, а не только отображение хранилища. Сервисы могут работать иначе.",
                     keys: ["LBJfwOEzExRxzlAnSuI7eg"],
                     caution: true),
        MGCapability(id: "srd", category: .advanced,
                     title: "Security Research Device",
                     detail: "Изменить флаг SRD. Не превращает устройство в настоящий Apple SRD.",
                     keys: ["XYlJKKkj2hztRP1NWWnhlw"],
                     caution: true),
        MGCapability(id: "internalSettings", category: .advanced,
                     title: "Internal Settings Bundle",
                     detail: "Показать внутренний settings bundle Apple. Некоторые сервисы могут работать иначе.",
                     keys: ["Oji6HRoPi7rH7HPdWVakuw"],
                     caution: true)
    ]
}

// MARK: - MobileGestalt store

struct MGOp {
    /// "extra:<CacheExtra key>" or "artwork:<artwork subkey>".
    let key: String
    /// nil removes the key.
    let value: Any?
}

struct MGBackup {
    /// Original values captured before SharkTweaks first changed a key.
    /// [] means the key was absent, [value] means it was present.
    var entries: [String: [Any]] = [:]
    var artworkExisted: Bool = false
}

struct DeviceMGState {
    let extra: [String: Any]
    let artwork: [String: Any]
    let currentModelName: String
    let capabilityOn: [String: Bool]
    let backup: MGBackup
    let hasBackup: Bool

    func currentSlot(for key: String) -> [Any] {
        if key.hasPrefix("artwork:") {
            let subkey = String(key.dropFirst("artwork:".count))
            return artwork[subkey].map { [$0] } ?? []
        }
        if key.hasPrefix("extra:") {
            let subkey = String(key.dropFirst("extra:".count))
            return extra[subkey].map { [$0] } ?? []
        }
        return []
    }
}

enum DeviceMGStore {
    static let targetDir = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"
    static let plistPath = targetDir + "/com.apple.MobileGestalt.plist"
    private static let cacheExtraKey = "CacheExtra"
    static let artworkKey = "oPeik/9e8lQWMszEjbPzng"
    static let artworkDescriptionKey = "ArtworkDeviceProductDescription"
    static let modelNameCompanionKeys = ["Z/dqyWS6OZTRy10UcmUAhw", "bbtR9jQx50Fv5Af/affNtA"]
    static let modelNameTargetKeys = ["artwork:\(artworkDescriptionKey)"] + modelNameCompanionKeys.map { "extra:\($0)" }
    static let productVersionKey = "qNNddlUK+B/YlooNoymwgA"
    static let buildVersionKey = "mZfUC7qo4pURNhyMHZ62RQ"
    static let humanVersionKey = "ToLFRidm+eJGWnpw6W4Wwg"

    private struct LegacyBackup: Codable {
        let present: Bool
        let value: String?
    }

    private static let fm = FileManager.default
    private static var backupURL: URL {
        deviceTweaksSupportDirectory.appendingPathComponent("MobileGestaltOriginals.plist")
    }
    private static var legacyBackupURL: URL {
        deviceTweaksSupportDirectory.appendingPathComponent("ModelNameOriginal.json")
    }

    static var hasBackup: Bool {
        fm.fileExists(atPath: backupURL.path) || fm.fileExists(atPath: legacyBackupURL.path)
    }

    private static func requireAccess() throws {
        guard MCMAccess.acquireToken(for: targetDir) else {
            throw DeviceTweaksError.access(
                "Не удалось получить MCM-токен для MobileGestalt.\n\(MCMAccess.statusDetail)"
            )
        }
    }

    private static func slot(for key: String, extra: NSDictionary, artwork: NSDictionary?) -> [Any] {
        if key.hasPrefix("artwork:") {
            let subkey = String(key.dropFirst("artwork:".count))
            return artwork?[subkey].map { [$0] } ?? []
        }
        if key.hasPrefix("extra:") {
            let subkey = String(key.dropFirst("extra:".count))
            return extra[subkey].map { [$0] } ?? []
        }
        return []
    }

    // MARK: Backup

    private static func saveBackup(_ backup: MGBackup) throws {
        let root: [String: Any] = [
            "entries": backup.entries,
            "artworkExisted": backup.artworkExisted
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        try fm.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: backupURL, options: .atomic)
    }

    private static func readBackup() throws -> MGBackup? {
        if fm.fileExists(atPath: backupURL.path) {
            let data = try Data(contentsOf: backupURL)
            guard let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                  let rawEntries = root["entries"] as? [String: Any],
                  let artworkExisted = root["artworkExisted"] as? Bool else {
                throw DeviceTweaksError.plist("Повреждён бэкап оригинальных значений MobileGestalt.")
            }
            var entries: [String: [Any]] = [:]
            for (key, value) in rawEntries {
                guard let slot = value as? [Any] else {
                    throw DeviceTweaksError.plist("Повреждён бэкап ключа \(key) в MobileGestalt.")
                }
                entries[key] = slot
            }
            return MGBackup(entries: entries, artworkExisted: artworkExisted)
        }

        if fm.fileExists(atPath: legacyBackupURL.path) {
            let data = try Data(contentsOf: legacyBackupURL)
            let legacy = try JSONDecoder().decode(LegacyBackup.self, from: data)
            var entries: [String: [Any]] = [:]
            let key = "artwork:\(artworkDescriptionKey)"
            entries[key] = legacy.present ? [legacy.value ?? ""] : []
            let backup = MGBackup(entries: entries, artworkExisted: true)
            try saveBackup(backup)
            try? fm.removeItem(at: legacyBackupURL)
            return backup
        }
        return nil
    }

    static func discardBackup() {
        try? fm.removeItem(at: backupURL)
    }

    // MARK: Read / write

    private static func readRootDictionary() throws -> [String: Any] {
        guard let data = try DeviceFileIO.readData(plistPath) else {
            throw DeviceTweaksError.io("Файл MobileGestalt не найден: \(plistPath)")
        }
        guard let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            throw DeviceTweaksError.plist("Не удалось разобрать com.apple.MobileGestalt.plist.")
        }
        return root
    }

    private static func readMutableRoot() throws -> NSMutableDictionary {
        guard let data = try DeviceFileIO.readData(plistPath) else {
            throw DeviceTweaksError.io("Файл MobileGestalt не найден: \(plistPath)")
        }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard let root = try? PropertyListSerialization.propertyList(
            from: data, options: [.mutableContainersAndLeaves], format: &format
        ) as? NSMutableDictionary else {
            throw DeviceTweaksError.plist("Не удалось разобрать com.apple.MobileGestalt.plist.")
        }
        return root
    }

    private static func state(from root: [String: Any]) throws -> DeviceMGState {
        guard let extra = root[cacheExtraKey] as? [String: Any] else {
            throw DeviceTweaksError.plist("В MobileGestalt нет словаря CacheExtra.")
        }
        let artwork = extra[artworkKey] as? [String: Any] ?? [:]
        let currentName = artwork[artworkDescriptionKey] as? String ?? ""
        var capabilityOn: [String: Bool] = [:]
        for capability in MGCapability.all {
            capabilityOn[capability.id] = capability.isEnabled(in: extra)
        }
        let saved = try readBackup()
        let backup = saved ?? MGBackup(entries: [:], artworkExisted: extra[artworkKey] != nil)
        return DeviceMGState(extra: extra, artwork: artwork, currentModelName: currentName,
                             capabilityOn: capabilityOn, backup: backup, hasBackup: saved != nil)
    }

    static func load() throws -> DeviceMGState {
        try requireAccess()
        return try state(from: readRootDictionary())
    }

    // MARK: Apply

    static func apply(_ operations: [MGOp]) throws -> DeviceMGState {
        guard !operations.isEmpty else { return try load() }
        try requireAccess()
        let root = try readMutableRoot()
        guard let extra = root[cacheExtraKey] as? NSMutableDictionary else {
            throw DeviceTweaksError.plist("В MobileGestalt нет словаря CacheExtra.")
        }
        var artworkMutable = extra[artworkKey] as? NSMutableDictionary
        if extra[artworkKey] != nil && artworkMutable == nil {
            throw DeviceTweaksError.plist("Поле artwork в MobileGestalt не является словарём.")
        }
        let existingArtwork = artworkMutable ?? NSMutableDictionary()

        var opMap: [String: MGOp] = [:]
        for operation in operations { opMap[operation.key] = operation }
        var effective: [MGOp] = []
        for operation in opMap.values {
            let current = slot(for: operation.key, extra: extra, artwork: existingArtwork)
            let target = operation.value.map { [$0] } ?? []
            if !plistSlotsEqual(current, target) {
                effective.append(operation)
            }
        }
        guard !effective.isEmpty else { return try load() }

        let loadedBackup = try readBackup()
        var backup = loadedBackup ?? MGBackup(entries: [:], artworkExisted: extra[artworkKey] != nil)
        var backupChanged = loadedBackup == nil

        for operation in effective where backup.entries[operation.key] == nil {
            backup.entries[operation.key] = slot(for: operation.key, extra: extra, artwork: existingArtwork)
            backupChanged = true
        }
        if backupChanged {
            try saveBackup(backup)
        }

        for operation in effective {
            if operation.key.hasPrefix("artwork:") {
                let subkey = String(operation.key.dropFirst("artwork:".count))
                if artworkMutable == nil {
                    artworkMutable = NSMutableDictionary()
                    extra[artworkKey] = artworkMutable
                }
                if let value = operation.value {
                    artworkMutable?[subkey] = value
                } else {
                    artworkMutable?.removeObject(forKey: subkey)
                }
            } else if operation.key.hasPrefix("extra:") {
                let subkey = String(operation.key.dropFirst("extra:".count))
                if let value = operation.value {
                    extra[subkey] = value
                } else {
                    extra.removeObject(forKey: subkey)
                }
            }
        }

        if let artwork = artworkMutable, artwork.count == 0, !backup.artworkExisted {
            extra.removeObject(forKey: artworkKey)
        }

        let out = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        try DeviceFileIO.writeData(plistPath, data: out, create: false)
        guard let readBack = try DeviceFileIO.readData(plistPath), readBack == out else {
            throw DeviceTweaksError.io("Проверка записи MobileGestalt не прошла — система вернула старое значение.")
        }
        return try load()
    }

    // MARK: Restore

    static func restore() throws -> DeviceMGState {
        guard let backup = try readBackup(), !backup.entries.isEmpty else {
            throw DeviceTweaksError.noBackup
        }
        try requireAccess()
        let root = try readMutableRoot()
        guard let extra = root[cacheExtraKey] as? NSMutableDictionary else {
            throw DeviceTweaksError.plist("В MobileGestalt нет словаря CacheExtra.")
        }
        var artworkMutable = extra[artworkKey] as? NSMutableDictionary
        if extra[artworkKey] != nil && artworkMutable == nil {
            throw DeviceTweaksError.plist("Поле artwork в MobileGestalt не является словарём.")
        }

        for (key, slot) in backup.entries {
            if key.hasPrefix("artwork:") {
                let subkey = String(key.dropFirst("artwork:".count))
                if let value = slot.first {
                    if artworkMutable == nil {
                        artworkMutable = NSMutableDictionary()
                        extra[artworkKey] = artworkMutable
                    }
                    artworkMutable?[subkey] = value
                } else {
                    artworkMutable?.removeObject(forKey: subkey)
                }
            } else if key.hasPrefix("extra:") {
                let subkey = String(key.dropFirst("extra:".count))
                if let value = slot.first {
                    extra[subkey] = value
                } else {
                    extra.removeObject(forKey: subkey)
                }
            }
        }
        if !backup.artworkExisted {
            extra.removeObject(forKey: artworkKey)
        } else if let artwork = artworkMutable, artwork.count == 0, extra[artworkKey] == nil {
            extra[artworkKey] = artwork
        }

        let out = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        try DeviceFileIO.writeData(plistPath, data: out, create: false)
        guard let readBack = try DeviceFileIO.readData(plistPath), readBack == out else {
            throw DeviceTweaksError.io("Проверка восстановления MobileGestalt не прошла.")
        }
        try? fm.removeItem(at: backupURL)
        try? fm.removeItem(at: legacyBackupURL)
        return try load()
    }

    // MARK: Rollback helpers

    static func readRawData() throws -> Data {
        try requireAccess()
        guard let data = try DeviceFileIO.readData(plistPath) else {
            throw DeviceTweaksError.io("Файл MobileGestalt не найден: \(plistPath)")
        }
        return data
    }

    static func writeRawData(_ data: Data) throws {
        try requireAccess()
        try DeviceFileIO.writeData(plistPath, data: data, create: false)
        guard let readBack = try DeviceFileIO.readData(plistPath), readBack == data else {
            throw DeviceTweaksError.io("Не удалось откатить MobileGestalt после ошибки.")
        }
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
