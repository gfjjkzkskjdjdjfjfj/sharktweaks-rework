import Foundation

struct AnimationWriteOutcome {
    let success: Bool
    let needsProfile: Bool
    let profileURL: URL?
    let message: String
}

enum AnimationSpeedTool {
    static let profileFileName = "SharkTweaksAnimation.mobileconfig"

    static func apply(value: Double, reset: Bool, preferredExploit: Exploit,
                      completion: @escaping (AnimationWriteOutcome) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = sharkSetAnimationCoefficient(value, reset, preferredExploit.rawValue)
            let dict = (raw as? [AnyHashable: Any]) ?? [:]
            let ok = dict["ok"] as? Bool ?? false
            let results = (dict["results"] as? [[AnyHashable: Any]]) ?? []

            if ok {
                var lines: [String] = []
                if reset {
                    lines.append("Сброс к значению по умолчанию 1.00x выполнен.")
                } else {
                    lines.append(String(format: "UIAnimationDragCoefficient = %.2fx записан.", value))
                }
                for r in results {
                    let path = r["path"] as? String ?? "?"
                    let targetOK = r["ok"] as? Bool ?? false
                    let method = r["method"] as? String ?? ""
                    let action = r["action"] as? String ?? ""
                    let err = r["error"] as? String ?? ""
                    if targetOK {
                        let suffix = method.isEmpty ? "" : " [\(method)]"
                        let act = action.isEmpty ? "" : " (\(action))"
                        lines.append("• \(path): OK\(act)\(suffix)")
                    } else {
                        lines.append("• \(path): ошибка — \(err.isEmpty ? "unknown" : err)")
                    }
                }
                lines.append(reset
                    ? "Нажмите Respring; если значение не сбросилось — перезагрузите устройство."
                    : "Нажмите Respring. Если анимации не изменились — перезагрузите устройство: cfprefsd может кешировать старый plist.")
                let outcome = AnimationWriteOutcome(success: true, needsProfile: false,
                                                    profileURL: nil, message: lines.joined(separator: "\n"))
                DispatchQueue.main.async { completion(outcome) }
                return
            }

            // Direct write failed (on iOS 27.2 Apple closed Library/Preferences
            // for hotd0g). Fall back to a configuration profile with a managed
            // preferences payload for com.apple.UIKit.
            let profileValue = reset ? 1.0 : value
            let url = writeProfile(value: profileValue)
            var lines: [String] = []
            if reset {
                lines.append("Прямая запись недоступна — подготовлен профиль для сброса (1.00x).")
            } else {
                lines.append(String(format: "Прямая запись недоступна — подготовлен профиль (%.2fx).", value))
            }
            lines.append("Причина: на iOS 27.2 Apple закрыла доступ к Library/Preferences для hotd0g.")
            if let url = url {
                lines.append("")
                lines.append("Файл: \(url.lastPathComponent)")
                lines.append("Установка: Файлы → На iPhone → SharkTweaks → \(url.lastPathComponent) → Настройки → Профиль загружен → Установить.")
                if reset {
                    lines.append("Либо удалите профиль «SharkTweaks Animation Speed» в Настройки → Основные → VPN и управление устройством.")
                } else {
                    lines.append("После установки нажмите Respring; если не подействовало — перезагрузите устройство.")
                }
            } else {
                lines.append("Не удалось сохранить профиль в Documents.")
            }
            let outcome = AnimationWriteOutcome(success: false, needsProfile: url != nil,
                                                profileURL: url, message: lines.joined(separator: "\n"))
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    static func writeProfile(value: Double) -> URL? {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        guard let docs = docs else { return nil }
        let url = docs.appendingPathComponent(profileFileName)

        let settings: [String: Any] = ["UIAnimationDragCoefficient": value]
        let mcxPayload: [String: Any] = [
            "PayloadType": "com.apple.ManagedClient.preferences",
            "PayloadVersion": 1,
            "PayloadIdentifier": "io.kitik.sharktweaksrework.animationspeed.mcx",
            "PayloadUUID": UUID().uuidString,
            "PayloadContent": [
                "com.apple.UIKit": [
                    "Forced": [
                        ["mcx_preference_settings": settings]
                    ]
                ]
            ]
        ]
        let profile: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": "io.kitik.sharktweaksrework.animationspeed",
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": "SharkTweaks Animation Speed",
            "PayloadDescription": "Sets UIAnimationDragCoefficient for com.apple.UIKit",
            "PayloadOrganization": "SharkTweaks",
            "PayloadRemovalDisallowed": false,
            "PayloadContent": [mcxPayload]
        ]
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func currentProfileURL() -> URL? {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        guard let url = docs?.appendingPathComponent(profileFileName) else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
