import Combine
import Darwin
import Foundation
import SwiftUI

enum LiquidGlassDisableGate {
    case exact
    case warning
    case unsupported
}

struct LiquidGlassPresetFlag: Identifiable {
    let domain: String
    let name: String
    let enabled: Bool

    var id: String { "\(domain)/\(name)" }
    var flagID: FlagID { FlagID(domain: domain, name: name) }
    var actionLabel: String { enabled ? "Force On" : "Force Off" }
}

enum LiquidGlassDisablePreset {
    static let flags: [LiquidGlassPresetFlag] = [
        LiquidGlassPresetFlag(domain: "SwiftUI", name: "Solarium", enabled: false),
        LiquidGlassPresetFlag(domain: "SpringBoard", name: "SolariumElasticHUD", enabled: false),
        LiquidGlassPresetFlag(domain: "UIKit", name: "keyboard_solarium_feedback", enabled: true),
    ]
}

private enum LiquidGlassDisableDevice {
    static let expectedMachine = "iPhone15,4"
    static let expectedBuild = "24B119"

    static func sysctlString(_ name: String) -> String {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return "?" }
        return String(cString: bytes)
    }

    static func gate(machine: String, build: String) -> LiquidGlassDisableGate {
        guard build == expectedBuild, machine.hasPrefix("iPhone15,") else {
            return .unsupported
        }
        return machine == expectedMachine ? .exact : .warning
    }
}

@MainActor
final class LiquidGlassDisableModel: ObservableObject {
    @Published private(set) var machine: String
    @Published private(set) var build: String
    @Published private(set) var gate: LiquidGlassDisableGate
    @Published private(set) var isPreparing = false
    @Published private(set) var isReady = false
    @Published private(set) var isWriting = false
    @Published private(set) var progress = 0.0
    @Published private(set) var statusMessage = "Access has not been prepared."
    @Published private(set) var logLines: [String] = []
    @Published var alertTitle: String?
    @Published var alertMessage: String?

    init() {
        let machine = LiquidGlassDisableDevice.sysctlString("hw.machine")
        let build = LiquidGlassDisableDevice.sysctlString("kern.osversion")
        self.machine = machine
        self.build = build
        self.gate = LiquidGlassDisableDevice.gate(machine: machine, build: build)
        if gate == .unsupported {
            statusMessage = unsupportedMessage(machine: machine, build: build)
        }
    }

    var gateTitle: String {
        switch gate {
        case .exact: return "Supported: iPhone15,4 / 24B119"
        case .warning: return "Warning: profile made only for iPhone15,4"
        case .unsupported: return "Unsupported device or build"
        }
    }

    var gateMessage: String {
        switch gate {
        case .exact:
            return "Точное совпадение с профилем Terminus iPhone15,4-24B119."
        case .warning:
            return "Warning: this profile was made only for iPhone15,4 — use at your own risk. Обнаружено: \(machine) / \(build)."
        case .unsupported:
            return unsupportedMessage(machine: machine, build: build)
        }
    }

    var isSupported: Bool { gate != .unsupported }
    var canPrepare: Bool { isSupported && !isPreparing && !isReady && !isWriting }
    var canWrite: Bool { isSupported && isReady && !isPreparing && !isWriting }

    var targetProfileName: String {
        FFTerminusTargetName(machine, build)
    }

    private func unsupportedMessage(machine: String, build: String) -> String {
        "Unsupported device/build: \(machine) / \(build). This screen is only for iPhone15,* with iOS build 24B119 (profile iPhone15,4-24B119). Все функции отключены."
    }

    private func appendLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        for part in trimmed.split(separator: "\n", omittingEmptySubsequences: true) {
            logLines.append(String(part))
        }
        if logLines.count > 240 {
            logLines.removeFirst(logLines.count - 240)
        }
    }

    func prepare() {
        guard canPrepare else { return }
        isPreparing = true
        progress = 0.05
        statusMessage = "Preparing Terminus for \(machine) / \(build)…"
        appendLog("=== FFTerminusPrepare begin (\(machine) / \(build)) ===")
        DispatchQueue.global(qos: .userInitiated).async {
            let status = FFTerminusPrepare { line in
                DispatchQueue.main.async { [weak self] in
                    self?.handlePrepareLog(line)
                }
            }
            let detail = status == 0 ? "" : FFTerminusLastError()
            DispatchQueue.main.async { [weak self] in
                self?.finishPrepare(status: status, detail: detail)
            }
        }
    }

    private func handlePrepareLog(_ line: String) {
        guard isPreparing else { return }
        appendLog(line)
        if line.contains("KASLR KERNELCACHE downloading") {
            statusMessage = "Downloading the exact-build kernelcache…"
            progress = max(progress, 0.1)
        } else if line.contains("KASLR DISCLOSURE") {
            statusMessage = "Resolving the kernel slide (this can take a minute)…"
            progress = max(progress, 0.2)
        } else if line.contains("KASLR RESOLVED") || line.contains("KASLR CACHE HIT") {
            statusMessage = "Kernel slide resolved; preparing the kernel primitive…"
            progress = max(progress, 0.55)
        } else if line.contains("KRW_API INIT") {
            statusMessage = "Kernel primitive ready; escaping the app sandbox…"
            progress = max(progress, 0.8)
        }
    }

    private func finishPrepare(status: Int32, detail: String) {
        isPreparing = false
        if status == 0 {
            isReady = true
            progress = 1
            statusMessage = "Access ready. Profile: \(targetProfileName). Preset can be applied."
            appendLog("=== Terminus access ready ===")
        } else {
            isReady = false
            let message = detail.isEmpty ? "unknown Terminus error" : detail
            statusMessage = "Terminus failed: \(message)"
            appendLog("Terminus failed: \(message)")
        }
    }

    func applyPreset() {
        guard canWrite else { return }
        if FlagStorage.hasOwnershipReceipts {
            presentAlert(
                title: "Ownership receipt",
                message: "A directory ownership receipt needs repair before any flag can change. Restore access/repair ownership first."
            )
            return
        }
        isWriting = true
        statusMessage = "Writing 3 preset flags…"
        appendLog("=== Apply preset: 3 flags ===")
        let flags = LiquidGlassDisablePreset.flags
        DispatchQueue.global(qos: .userInitiated).async {
            var changed: [String] = []
            var failure: String?
            do {
                for flag in flags {
                    let expected = try FlagStorage.snapshotData(domain: flag.domain)
                    try FlagStorage.update(flag.flagID, expected: expected, enabled: flag.enabled)
                    changed.append("\(flag.domain)/\(flag.name) = \(flag.enabled ? "Force On" : "Force Off")")
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async { [weak self] in
                self?.finishApply(changed: changed, failure: failure)
            }
        }
    }

    private func finishApply(changed: [String], failure: String?) {
        isWriting = false
        if let failure {
            statusMessage = "Apply failed: \(failure)"
            appendLog("Apply failed: \(failure)")
            if changed.isEmpty {
                presentAlert(
                    title: "Не удалось применить",
                    message: "Ни один флаг не изменён.\n\(failure)"
                )
            } else {
                presentAlert(
                    title: "Применено частично",
                    message: "Изменены:\n\(changed.joined(separator: "\n"))\n\nОшибка: \(failure)\n\nЕсли флаги были изменены, потребуется полная перезагрузка устройства (не Respring)."
                )
            }
            return
        }
        statusMessage = "Preset applied: 3 flags written. Full reboot required (not Respring)."
        appendLog("Preset applied: \(changed.joined(separator: "; "))")
        presentAlert(
            title: "Требуется полная перезагрузка",
            message: "Три флага записаны (Solarium = Force Off, SolariumElasticHUD = Force Off, keyboard_solarium_feedback = Force On).\n\nПолностью перезагрузите устройство (Power Off → On). Не делайте Respring — он не применит изменения."
        )
    }

    func restoreDefaults() {
        guard canWrite else { return }
        if FlagStorage.hasOwnershipReceipts {
            presentAlert(
                title: "Ownership receipt",
                message: "A directory ownership receipt needs repair before any flag can change. Restore access/repair ownership first."
            )
            return
        }
        isWriting = true
        statusMessage = "Restoring defaults for 3 preset flags…"
        appendLog("=== Restore Defaults: remove Enabled from 3 flags ===")
        let flags = LiquidGlassDisablePreset.flags
        DispatchQueue.global(qos: .userInitiated).async {
            var changed: [String] = []
            var failure: String?
            do {
                for flag in flags {
                    let expected = try FlagStorage.snapshotData(domain: flag.domain)
                    try FlagStorage.update(flag.flagID, expected: expected, enabled: nil)
                    changed.append("\(flag.domain)/\(flag.name) = Use Default")
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async { [weak self] in
                self?.finishRestore(changed: changed, failure: failure)
            }
        }
    }

    private func finishRestore(changed: [String], failure: String?) {
        isWriting = false
        if let failure {
            statusMessage = "Restore failed: \(failure)"
            appendLog("Restore failed: \(failure)")
            if changed.isEmpty {
                presentAlert(
                    title: "Не удалось восстановить",
                    message: "Ни один флаг не изменён.\n\(failure)"
                )
            } else {
                presentAlert(
                    title: "Восстановлено частично",
                    message: "Обработаны:\n\(changed.joined(separator: "\n"))\n\nОшибка: \(failure)\n\nЕсли флаги были изменены, потребуется полная перезагрузка устройства (не Respring)."
                )
            }
            return
        }
        statusMessage = "Defaults restored for 3 flags. Full reboot required (not Respring)."
        appendLog("Defaults restored: \(changed.joined(separator: "; "))")
        presentAlert(
            title: "Требуется полная перезагрузка",
            message: "Значения по умолчанию восстановлены: ключ Enabled удалён из трёх флагов, остальные поля сохранены.\n\nПолностью перезагрузите устройство (Power Off → On). Не делайте Respring — он не применит изменения."
        )
    }

    private func presentAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
    }
}

struct CompletelyDisableLiquidGlassView: View {
    @StateObject private var model = LiquidGlassDisableModel()
    @State private var showLog = false

    var body: some View {
        Form {
            deviceSection
            accessSection
            presetSection
            actionsSection
        }
        .navigationTitle("Completely disable Liquid Glass")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.isWriting {
                ProgressView("Запись Feature Flags…")
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .alert(model.alertTitle ?? "Liquid Glass", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: {
                if !$0 {
                    model.alertMessage = nil
                    model.alertTitle = nil
                }
            }
        )) {
            Button("OK", role: .cancel) {
                model.alertMessage = nil
                model.alertTitle = nil
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }

    private var deviceSection: some View {
        Section {
            LabeledContent("Device", value: "\(model.machine) / \(model.build)")
            switch model.gate {
            case .exact:
                Label(model.gateTitle, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundColor(.green)
                Text(model.gateMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
            case .warning:
                VStack(alignment: .leading, spacing: 6) {
                    Label(model.gateTitle, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(.orange)
                    Text(model.gateMessage)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            case .unsupported:
                VStack(alignment: .leading, spacing: 6) {
                    Label(model.gateTitle, systemImage: "xmark.octagon.fill")
                        .font(.footnote)
                        .foregroundColor(.red)
                    Text(model.gateMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
        } header: {
            Text("Device Gate")
        } footer: {
            Text("Экран работает только на iPhone15,* с build 24B119. Точный профиль — только iPhone15,4; на других iPhone15,* предупреждение и риск на свой счёт. На остальных устройствах все функции отключены.")
        }
    }

    private var accessSection: some View {
        Section {
            Button {
                model.prepare()
            } label: {
                HStack(spacing: 8) {
                    if model.isPreparing {
                        ProgressView()
                    }
                    Text("Prepare Access")
                }
            }
            .disabled(!model.canPrepare)

            if model.isPreparing {
                ProgressView(value: model.progress)
            }
            Text(model.statusMessage)
                .font(.footnote)
                .foregroundColor(model.isReady ? .green : .secondary)
                .textSelection(.enabled)

            if !model.logLines.isEmpty {
                DisclosureGroup("Terminus Log", isExpanded: $showLog) {
                    ScrollView {
                        Text(model.logLines.joined(separator: "\n"))
                            .font(.system(size: 10, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(minHeight: 120, maxHeight: 220)
                }
            }
        } header: {
            Text("Access")
        } footer: {
            Text("Prepare Access использует Terminus (FFTerminusPrepare) отдельно от Sandbox Escape в главном меню. Disable и Restore Defaults недоступны до успешного Prepare Access.")
        }
    }

    private var presetSection: some View {
        Section {
            ForEach(LiquidGlassDisablePreset.flags) { flag in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(flag.domain)/\(flag.name)")
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                    Text("\(flag.actionLabel) — \(flag.enabled ? "write Enabled = true" : "write Enabled = false")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 1)
            }
        } header: {
            Text("3-Flag Preset")
        } footer: {
            Text("Пишет только поле Enabled в /private/var/preferences/FeatureFlags/Domain/<domain>.plist. Остальные поля и метаданные сохраняются.")
        }
    }

    private var actionsSection: some View {
        Section {
            Button(role: .destructive) {
                model.applyPreset()
            } label: {
                Label("Disable Liquid Glass", systemImage: "nosign")
            }
            .disabled(!model.canWrite)

            Button {
                model.restoreDefaults()
            } label: {
                Label("Restore Defaults", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.canWrite)
        } header: {
            Text("Actions")
        } footer: {
            Text("После применения и после Restore Defaults полностью перезагрузи устройство (Power Off → On). Не делай Respring — он не применит изменения. Приложение само не делает Respring и не перезагружает устройство. Визуально сломаются клавиатура, раскраска иконок, шторка и некоторые другие элементы, но функционально устройство остаётся рабочим. Принудительные Feature Flags могут привести к bootloop — заранее сделай резервную копию.")
        }
    }
}
