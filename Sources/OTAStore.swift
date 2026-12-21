// SPDX-License-Identifier: GPL-3.0-only
// Blocks or restores iOS OTA updates, adapted from Mikasa-san/Samae (GPL-3.0)
// for SharkTweaksRework.

import Foundation
import Darwin

enum MGCompat {
    static var osBuild: String {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &buf, &size, nil, 0) == 0 else { return "" }
        return String(cString: buf)
    }

    private static func coreNumber(_ b: String) -> Int {
        guard let li = b.firstIndex(where: { $0.isLetter }) else { return 0 }
        let after = b[b.index(after: li)...]
        return Int(after.prefix(while: { $0.isNumber })) ?? 0
    }

    private static func train(_ b: String) -> String {
        guard let li = b.firstIndex(where: { $0.isLetter }) else { return b }
        return String(b[...li])
    }

    /// True on iOS 26.0 … 27.3 beta 1. 27.3 beta 2 (24C5049d) removed the write.
    static var isSupported: Bool {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        guard v.majorVersion >= 26, v.majorVersion <= 27 else { return false }
        if v.majorVersion == 27, v.minorVersion > 3 { return false }
        if v.majorVersion == 27, v.minorVersion == 3 {
            let b = osBuild
            if train(b) == "24C" { return coreNumber(b) <= 5037 }
            return false
        }
        return true
    }
}

enum OTAStore {
    static let suQueryCustomerBuilds = "SUQueryCustomerBuilds"
    static let otaPrefs: [PlistDomain] = [.softwareUpdateServices, .mobileSoftwareUpdate]
    static let mgInternalKeys: [String] = [
        "LBJfwOEzExRxzlAnSuI7eg", // InternalBuild
        "EqrsVvjcYDdxHBiQmGhAWw", // Apple Internal Features
        "Oji6HRoPi7rH7HPdWVakuw", // Internal Settings Bundle
    ]

    /// True when BOTH preference plists currently have SUQueryCustomerBuilds=NO.
    static var isPrefsBlocked: Bool {
        otaPrefs.allSatisfy { domain in
            let value = PlistStore.shared.value(forKey: suQueryCustomerBuilds, domain: domain)
            if let number = value as? NSNumber { return number.boolValue == false }
            if let bool = value as? Bool { return bool == false }
            return false
        }
    }

    /// True when all three MobileGestalt internal flags are set in CacheExtra.
    static var isGestaltBlocked: Bool {
        guard let state = try? DeviceMGStore.load() else { return false }
        return mgInternalKeys.allSatisfy { key in
            plistValuesEqual(state.extra[key], NSNumber(value: 1))
        }
    }

    /// Apply the OTA block. Writes the two prefs plists, and when
    /// `useGestalt` is true also sets the three MobileGestalt internal flags.
    /// Returns (prefsWritten, gestaltWritten). Throws on fatal IO failure.
    static func block(useGestalt: Bool, log: @escaping (String) -> Void) throws -> (Bool, Bool) {
        var prefsOK = true
        for domain in otaPrefs {
            do {
                let reverted = try PlistStore.shared.write(
                    domain, changes: [suQueryCustomerBuilds: NSNumber(value: false)], log: log)
                if reverted { prefsOK = false }
            } catch {
                prefsOK = false
                log("prefs \(domain.rawValue): \(error.localizedDescription)")
            }
        }
        var mgOK = false
        if useGestalt && MGCompat.isSupported {
            let ops = mgInternalKeys.map { key in
                MGOp(key: "extra:\(key)", value: NSNumber(value: 1))
            }
            do {
                _ = try DeviceMGStore.apply(ops)
                mgOK = true
                log("wrote 3 MobileGestalt internal flags")
            } catch {
                log("MobileGestalt: \(error.localizedDescription)")
            }
        }
        return (prefsOK, mgOK)
    }

    /// Clear the OTA block. Removes SUQueryCustomerBuilds from both prefs, and
    /// when `useGestalt` is true removes the three MobileGestalt internal flags.
    static func unblock(useGestalt: Bool, log: @escaping (String) -> Void) throws -> (Bool, Bool) {
        var prefsOK = true
        for domain in otaPrefs {
            do {
                let reverted = try PlistStore.shared.write(
                    domain, changes: [suQueryCustomerBuilds: nil as Any?], log: log)
                if reverted { prefsOK = false }
            } catch {
                prefsOK = false
                log("prefs \(domain.rawValue): \(error.localizedDescription)")
            }
        }
        var mgOK = false
        if useGestalt && MGCompat.isSupported {
            let ops = mgInternalKeys.map { key in
                MGOp(key: "extra:\(key)", value: nil)
            }
            do {
                _ = try DeviceMGStore.apply(ops)
                mgOK = true
                log("removed 3 MobileGestalt internal flags")
            } catch {
                log("MobileGestalt: \(error.localizedDescription)")
            }
        }
        return (prefsOK, mgOK)
    }
}
