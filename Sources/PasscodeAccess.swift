import Foundation
import Darwin

/// Grants access to /private/var/mobile/Library/Caches/TelephonyUI-* using
/// hotd0g, mirroring Samae's behavior for Library paths (LocalStorage fid route
/// first, then Photos traversal as fallback).
enum PasscodeAccess {
    static let libraryPath = "/private/var/mobile/Library"
    static let cachesPath = "/private/var/mobile/Library/Caches"
    static let telephonyPaths = [
        "/private/var/mobile/Library/Caches/TelephonyUI-10",
        "/private/var/mobile/Library/Caches/TelephonyUI-9",
        "/private/var/mobile/Library/Caches/TelephonyUI-8"
    ]

    private static func dict(_ value: Any?) -> [AnyHashable: Any] {
        value as? [AnyHashable: Any] ?? [:]
    }

    static func canOpenDir(_ path: String) -> Bool {
        guard let d = opendir(path) else { return false }
        closedir(d)
        return true
    }

    static func prepare() throws {
        if canOpenDir(cachesPath) { return }

        let conn = dict(hd_connect())
        guard conn["ok"] as? Bool ?? false else {
            let err = conn["detail"] as? String ?? conn["error"] as? String ?? "XPC connect failed"
            throw NSError(domain: "PasscodeAccess", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "hotd0g XPC connect failed: \(err)"
            ])
        }

        var details: [String] = []
        let candidates = [libraryPath, cachesPath] + telephonyPaths
        for path in candidates {
            if canOpenDir(cachesPath) { return }
            if canOpenDir(path) && path == cachesPath { return }

            // 1) LocalStorage fid route (Samae uses this for Library paths)
            let fid = dict(hd_fid_grant(path))
            if fid["ok"] as? Bool ?? false {
                if canOpenDir(cachesPath) { return }
            } else {
                let e = (fid["error"] as? String) ?? (fid["detail"] as? String) ?? ""
                if !e.isEmpty { details.append("fid \(path): \(e)") }
            }

            // 2) PhotosFileProvider traversal fallback
            if canOpenDir(cachesPath) { return }
            let photos = dict(hd_photos_grant(path))
            if photos["ok"] as? Bool ?? false {
                if canOpenDir(cachesPath) { return }
            } else {
                let e = (photos["error"] as? String) ?? (photos["detail"] as? String) ?? ""
                if !e.isEmpty { details.append("photos \(path): \(e)") }
            }
        }

        if canOpenDir(cachesPath) { return }
        let detail = details.joined(separator: "\n")
        throw NSError(domain: "PasscodeAccess", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "Не удалось получить доступ к Library/Caches через hotd0g."
                + (detail.isEmpty ? "" : "\n" + detail)
        ])
    }
}
