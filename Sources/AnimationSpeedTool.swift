import Foundation

struct AnimationWriteOutcome {
    let success: Bool
    let message: String
}

enum AnimationSpeedTool {
    static func apply(value: Double, reset: Bool, preferredExploit: Exploit,
                      completion: @escaping (AnimationWriteOutcome) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = sharkSetAnimationCoefficient(value, reset, preferredExploit.rawValue)
            let dict = (raw as? [AnyHashable: Any]) ?? [:]
            let ok = dict["ok"] as? Bool ?? false
            let results = (dict["results"] as? [[AnyHashable: Any]]) ?? []

            var lines: [String] = []
            if reset {
                lines.append(ok ? "Сброс к значению по умолчанию 1.00x выполнен." : "Не удалось сбросить настройку.")
            } else {
                lines.append(ok
                    ? String(format: "UIAnimationDragCoefficient = %.2fx записан.", value)
                    : "Не удалось записать настройку.")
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
                    let stage = r["stage"] as? String ?? ""
                    let prefix = stage.isEmpty ? "" : " [\(stage)]"
                    lines.append("• \(path): ошибка\(prefix) — \(err.isEmpty ? "unknown" : err)")
                }
            }
            if ok {
                if reset {
                    lines.append("Нажмите Respring; если значение не сбросилось — перезагрузите устройство.")
                } else {
                    lines.append("Нажмите Respring. Если анимации не изменились — перезагрузите устройство: cfprefsd может кешировать старый plist.")
                }
            }

            let outcome = AnimationWriteOutcome(success: ok, message: lines.joined(separator: "\n"))
            DispatchQueue.main.async {
                completion(outcome)
            }
        }
    }
}
