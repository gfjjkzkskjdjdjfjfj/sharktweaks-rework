// SPDX-License-Identifier: GPL-3.0-only
// Experimental lock screen clock hider. Edits the active lock-screen poster's
// titleStyleConfiguration.plist (PosterBoard): makes the title color fully
// transparent (alpha 0) while backing up the original file for restore.
// Requires hotd0g access to the PosterBoard container.

import SwiftUI
import Foundation

enum LockScreenClockError: LocalizedError {
    case noPosterDetail(String)
    case unsupportedFormat
    case io(String)

    var errorDescription: String? {
        switch self {
        case .noPosterDetail(let detail):
            return "Не найден активный постер экрана блокировки в PosterBoard: \(detail)"
        case .unsupportedFormat:
            return "Формат titleStyleConfiguration не поддерживается для этой расцветки часов."
        case .io(let detail):
            return "Ошибка доступа к файлам PosterBoard: \(detail)"
        }
    }
}

struct ClockBackupRecord: Codable {
    let targetPath: String
    let backupName: String
    let configID: String
    let date: Date
}

enum LockScreenClockManager {
    private static let fm = FileManager.default

    private static var baseDir: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SharkTweaks/LockScreenClock", isDirectory: true)
    }
    private static var manifestURL: URL { baseDir.appendingPathComponent("backups.json") }

    static func loadBackups() -> [ClockBackupRecord] {
        guard let data = try? Data(contentsOf: manifestURL),
              let list = try? JSONDecoder().decode([ClockBackupRecord].self, from: data) else { return [] }
        return list
    }

    private static func saveBackups(_ list: [ClockBackupRecord]) throws {
        try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(list)
        try data.write(to: manifestURL, options: .atomic)
    }

    private static func findDate(in value: Any) -> TimeInterval? {
        if let dict = value as? [String: Any] {
            if let t = dict["NS.time"] as? NSNumber { return t.doubleValue }
            for v in dict.values {
                if let found = findDate(in: v) { return found }
            }
        } else if let arr = value as? [Any] {
            for v in arr {
                if let found = findDate(in: v) { return found }
            }
        }
        return nil
    }

    private static func lastUseDate(of configDir: URL) -> TimeInterval {
        let info = configDir.appendingPathComponent("providerInfo.plist")
        _ = PosterAccess.grant(info.path)
        guard let data = try? Data(contentsOf: info),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let date = findDate(in: plist) else { return 0 }
        return date
    }

    private static func extensionsRoot(in container: URL) throws -> URL {
        let store = container.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore", isDirectory: true)
        _ = PosterAccess.grant(store.path)
        let entries = (try? fm.contentsOfDirectory(at: store, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
        let numeric = entries.filter {
            Int($0.lastPathComponent) != nil
                && ((try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
        }.sorted { ($0.lastPathComponent).compare($1.lastPathComponent, options: .numeric) == .orderedAscending }
        if let latest = numeric.last {
            let ext = latest.appendingPathComponent("Extensions", isDirectory: true)
            _ = PosterAccess.grant(ext.path)
            return ext
        }
        let fallback = store.appendingPathComponent("61/Extensions", isDirectory: true)
        _ = PosterAccess.grant(fallback.path)
        return fallback
    }

    /// Finds the lock-screen poster configuration whose last-use date is newest.
    /// Uses a full grant-as-you-walk pass over the PosterBoard store (same route
    /// that already works for PosterBoard diagnostics) instead of assuming
    /// directory reads work without per-file grants.
    private static func findActiveLockScreen() throws -> (configDir: URL, titlePath: URL, configID: String, version: Int) {
        guard PosterAccess.connect() else {
            throw LockScreenClockError.io("hotd0g XPC не подключён. Сначала нажми Try → hotd0g и выбери carrier-папку.")
        }
        let container = try PosterStore.findContainer()
        let store = container.appendingPathComponent("Library/Application Support/PRBPosterExtensionDataStore", isDirectory: true)
        _ = PosterAccess.grant(store.path)
        guard let walker = fm.enumerator(at: store, includingPropertiesForKeys: [.isRegularFileKey], options: []) else {
            throw LockScreenClockError.io("не удалось открыть PRBPosterExtensionDataStore")
        }
        var candidates: [(configDir: URL, title: URL, version: Int)] = []
        var visited = 0
        for case let url as URL in walker {
            visited += 1
            if visited > 8000 { break }
            _ = PosterAccess.grant(url.path)
            guard url.lastPathComponent == "com.apple.posterkit.provider.instance.titleStyleConfiguration.plist" else { continue }
            let versionDir = url.deletingLastPathComponent()
            let configDir = versionDir.deletingLastPathComponent().deletingLastPathComponent()
            let version = Int(versionDir.lastPathComponent) ?? 0
            candidates.append((configDir, url, version))
        }
        guard !candidates.isEmpty else {
            throw LockScreenClockError.noPosterDetail("titleStyleConfiguration не найдены (просмотрено \(visited) путей в \(store.path))")
        }
        // Keep the newest version per configuration directory.
        var newestByConfig: [String: (configDir: URL, title: URL, version: Int)] = [:]
        for c in candidates {
            let key = c.configDir.path
            if let existing = newestByConfig[key], existing.version >= c.version { continue }
            newestByConfig[key] = c
        }
        var best: (candidate: (configDir: URL, title: URL, version: Int), date: TimeInterval)?
        var lockConfigs = 0
        var roleNames = Set<String>()
        for (_, c) in newestByConfig {
            let roleURL = c.configDir.appendingPathComponent("com.apple.posterkit.role.identifier")
            _ = PosterAccess.grant(c.configDir.path)
            _ = PosterAccess.grant(roleURL.path)
            guard let roleData = try? Data(contentsOf: roleURL),
                  let role = String(data: roleData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
            roleNames.insert(role)
            guard role == "PRPosterRoleLockScreen" else { continue }
            lockConfigs += 1
            let date = lastUseDate(of: c.configDir)
            if best == nil || date > best!.date {
                best = (c, date)
            }
        }
        guard let chosen = best?.candidate else {
            throw LockScreenClockError.noPosterDetail("кандидатов \(candidates.count), конфигураций \(newestByConfig.count), роли: \(roleNames.sorted().joined(separator: ", "))")
        }
        _ = PosterAccess.grant(chosen.configDir.path)
        _ = PosterAccess.grant(chosen.title.deletingLastPathComponent().path)
        _ = PosterAccess.grant(chosen.title.path)
        return (chosen.configDir, chosen.title, chosen.configDir.lastPathComponent, chosen.version)
    }

    private static func replaceAll(_ data: Data, pattern: Data, replacement: Data) -> (Data, Int) {
        guard !pattern.isEmpty else { return (data, 0) }
        var out = Data()
        var searchStart = data.startIndex
        var count = 0
        while let range = data.range(of: pattern, options: [], in: searchStart..<data.endIndex) {
            out.append(data[searchStart..<range.lowerBound])
            out.append(replacement)
            searchStart = range.upperBound
            count += 1
        }
        out.append(data[searchStart..<data.endIndex])
        return (out, count)
    }

    private static func shiftOffscreen(_ original: Data) -> (Data, Int, Double) {
        // Binary plists store 8-byte doubles as marker 0x23 followed by big-endian
        // IEEE-754 bytes. preferredTimeMaxY / preferredTimeMaxYPortrait are the
        // only fractional value stored twice (one for the root title config and
        // one for the adaptive portrait config); weight is > 1 and frostLevel is
        // a single 0.75. Move that Y limit above the screen.
        var counts: [UInt64: Int] = [:]
        var i = 0
        let bytes = [UInt8](original)
        while i + 9 <= bytes.count {
            if bytes[i] == 0x23 {
                var bits: UInt64 = 0
                for j in 1...8 { bits = (bits << 8) | UInt64(bytes[i + j]) }
                let value = Double(bitPattern: bits)
                if value > 0 && value < 0.99 && value != 0.75 && value.isFinite {
                    counts[bits, default: 0] += 1
                }
            }
            i += 1
        }
        guard let chosen = counts.filter({ $0.value >= 2 }).max(by: { $0.value < $1.value }) else {
            return (original, 0, 0)
        }
        var patched = original
        let target = Data([0x23]) + withUnsafeBytes(of: (-0.35).bitPattern.bigEndian) { Data($0) }
        // replace every occurrence of the chosen double's encoded bytes
        var pattern = Data([0x23])
        var bitsBE = chosen.key.bigEndian
        pattern.append(Data(bytes: &bitsBE, count: 8))
        let (out, count) = replaceAll(original, pattern: pattern, replacement: target)
        patched = out
        return (patched, count, Double(bitPattern: chosen.key))
    }

    static func hideActiveClock() throws -> String {
        let active = try findActiveLockScreen()
        let original = try Data(contentsOf: active.titlePath)
        let (patched, patches, oldValue) = shiftOffscreen(original)
        guard patches > 0 else { throw LockScreenClockError.unsupportedFormat }

        try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        var backups = loadBackups()
        if !backups.contains(where: { $0.targetPath == active.titlePath.path }) {
            let name = "\(active.configID)_v\(active.version)_titleStyleConfiguration.plist"
            let backupURL = baseDir.appendingPathComponent(name)
            try original.write(to: backupURL, options: .atomic)
            backups.append(ClockBackupRecord(targetPath: active.titlePath.path, backupName: name,
                                             configID: active.configID, date: Date()))
            try saveBackups(backups)
        }

        _ = PosterAccess.grant(active.configDir.path)
        _ = PosterAccess.grant(active.titlePath.deletingLastPathComponent().path)
        try PosterAccess.writeFile(active.titlePath.path, data: patched)
        let check = try Data(contentsOf: active.titlePath)
        guard check == patched else {
            throw LockScreenClockError.io("запись не подтвердилась после чтения")
        }
        return "Часы сдвинуты за экран (конфиг \(active.configID.prefix(8))…, Y: \(String(format: "%.3f", oldValue)) → -0.350). Нажми Respring; если не сработало — перезагрузи устройство."
    }

    static func restoreClocks() throws -> Int {
        var backups = loadBackups()
        guard !backups.isEmpty else { return 0 }
        var restored = 0
        for rec in backups.reversed() {
            let backupURL = baseDir.appendingPathComponent(rec.backupName)
            guard let data = try? Data(contentsOf: backupURL) else { continue }
            let target = URL(fileURLWithPath: rec.targetPath)
            let parent = target.deletingLastPathComponent()
            _ = PosterAccess.grant(parent.path)
            _ = PosterAccess.grant(target.path)
            try PosterAccess.writeFile(rec.targetPath, data: data)
            restored += 1
        }
        backups.removeAll()
        try? saveBackups(backups)
        for name in (try? fm.contentsOfDirectory(atPath: baseDir.path)) ?? [] {
            if name.hasSuffix("_titleStyleConfiguration.plist") {
                try? fm.removeItem(at: baseDir.appendingPathComponent(name))
            }
        }
        return restored
    }
}

struct LockScreenClockView: View {
    @State private var busy = false
    @State private var message: String?
    @State private var offersRespring = false
    @State private var showRespring = false
    @State private var hasBackups = false

    var body: some View {
        Form {
            Section {
                Text("Экспериментально: пытается сделать часы на экране блокировки прозрачными, меняя цвет в titleStyleConfiguration.plist активного постера. Это не твик и не AniTime — меняется только цвет/прозрачность стандартных часов.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } header: {
                Text("Часы экрана блокировки")
            }

            Section {
                Button {
                    hideClock()
                } label: {
                    Label("Скрыть часы на экране блокировки", systemImage: "eye.slash")
                }
                .disabled(busy)

                if hasBackups {
                    Button(role: .destructive) {
                        restoreClock()
                    } label: {
                        Label("Вернуть часы из бэкапа", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(busy)
                }
            } footer: {
                Text("Оригинальный titleStyleConfiguration.plist сохраняется в бэкап перед изменением. После скрытия нажми Respring; если часы остались — перезагрузи устройство. Если стало хуже — нажми «Вернуть часы из бэкапа».")
            }
        }
        .navigationTitle("Часы экрана блокировки")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(busy)
        .overlay {
            if busy {
                ProgressView("Выполняется…")
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .onAppear {
            hasBackups = !LockScreenClockManager.loadBackups().isEmpty
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
        .alert("Часы экрана блокировки", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil; offersRespring = false } }
        )) {
            if offersRespring {
                Button("Respring") {
                    message = nil
                    offersRespring = false
                    showRespring = true
                }
                Button("Позже", role: .cancel) {
                    message = nil
                    offersRespring = false
                }
            } else {
                Button("OK", role: .cancel) { message = nil }
            }
        } message: {
            Text(message ?? "")
        }
    }

    private func hideClock() {
        guard !busy else { return }
        busy = true
        Task.detached(priority: .userInitiated) {
            let result: Result<String, Error>
            do {
                let info = try LockScreenClockManager.hideActiveClock()
                result = .success(info)
            } catch {
                result = .failure(error)
            }
            await MainActor.run {
                busy = false
                hasBackups = !LockScreenClockManager.loadBackups().isEmpty
                switch result {
                case .success(let info):
                    message = info
                    offersRespring = true
                case .failure(let error):
                    message = "Ошибка: \(error.localizedDescription)"
                    offersRespring = false
                }
            }
        }
    }

    private func restoreClock() {
        guard !busy else { return }
        busy = true
        Task.detached(priority: .userInitiated) {
            let result: Result<Int, Error>
            do {
                let count = try LockScreenClockManager.restoreClocks()
                result = .success(count)
            } catch {
                result = .failure(error)
            }
            await MainActor.run {
                busy = false
                hasBackups = !LockScreenClockManager.loadBackups().isEmpty
                switch result {
                case .success(let count):
                    message = count > 0 ? "Часы восстановлены из бэкапа. Нажми Respring или перезагрузи устройство." : "Бэкапов не найдено."
                    offersRespring = count > 0
                case .failure(let error):
                    message = "Ошибка: \(error.localizedDescription)"
                    offersRespring = false
                }
            }
        }
    }
}
