// SPDX-License-Identifier: GPL-3.0-only
// Adapted from Mikasa-san/Samae (GPL-3.0) for SharkTweaksRework.
// Sandbox grant helper for icon theming: /private/var/mobile/Library and
// /private/var/mobile/Library/WebClips are reached through hotd0g.
import Foundation

enum IconAccess {
    private static let lock = NSLock()
    private static var granted = Set<String>()

    private static func dict(_ value: Any?) -> [AnyHashable: Any] {
        value as? [AnyHashable: Any] ?? [:]
    }

    static func connect() -> Bool {
        dict(hd_connect())["ok"] as? Bool ?? false
    }

    /// Tries every hotd0g route (PhotosFileProvider, LocalStorage fid, bookmark).
    /// Successful grants are cached; failures are retried on the next call so a
    /// carrier selection made later can start working without relaunching.
    @discardableResult
    static func grant(_ path: String) -> Bool {
        let clean = (path as NSString).standardizingPath
        lock.lock()
        if granted.contains(clean) {
            lock.unlock()
            return true
        }
        lock.unlock()

        if !connect() { return false }

        let routes: [() -> [AnyHashable: Any]] = [
            { dict(hd_photos_grant(clean)) },
            { dict(hd_fid_grant(clean)) },
            { dict(hd_grant(clean)) }
        ]
        for route in routes {
            if route()["ok"] as? Bool ?? false {
                lock.lock()
                granted.insert(clean)
                lock.unlock()
                return true
            }
        }
        return false
    }

    static func require(_ path: String) throws {
        guard grant(path) else {
            throw IconThemeError.io("hotd0g: нет доступа к \(path). Выбери carrier-папку в Sandbox Escape (hotd0g) и повтори.")
        }
    }

    static func invalidateCache() {
        lock.lock()
        granted.removeAll()
        lock.unlock()
    }
}
