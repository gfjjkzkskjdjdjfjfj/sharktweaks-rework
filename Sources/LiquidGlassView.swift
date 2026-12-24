// SPDX-License-Identifier: GPL-3.0-only
// Liquid Glass screen, adapted from Mikasa-san/Samae (GPL-3.0)
// for SharkTweaksRework.

import SwiftUI

struct LiquidGlassView: View {
    @StateObject private var model = LiquidGlassModel()
    @StateObject private var xStore = XGlassModel()
    @State private var confirmRestore = false

    private var disableGlassBinding: Binding<Bool> {
        Binding(get: { model.state["com.apple.SwiftUI.DisableSolarium"] ?? false },
                set: { model.state["com.apple.SwiftUI.DisableSolarium"] = $0 })
    }

    private var fallbackBinding: Binding<Bool> {
        Binding(get: { model.state["SolariumForceFallback"] ?? false },
                set: { model.state["SolariumForceFallback"] = $0 })
    }

    var body: some View {
        Form {
            previewSection
            accessSection
            warningSection
            systemGlassSection
            xSection
            applySection
        }
        .oceanScreen()
        .navigationTitle("Liquid Glass")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.busy || xStore.busy {
                let title = model.busy ? model.busyTitle : xStore.busyTitle
                ProgressView(title.isEmpty ? "Выполняется…" : title)
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .task {
            await model.load()
            await xStore.bootstrap()
        }
        .confirmationDialog("Восстановить оригинальные значения Liquid Glass?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Восстановить", role: .destructive) {
                Task { await model.restore() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Будут возвращены только те ключи Liquid Glass, которые менял SharkTweaks. Остальные настройки не затрагиваются.")
        }
        .alert("Liquid Glass", isPresented: Binding(
            get: { model.alertMessage != nil || xStore.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; xStore.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {
                model.alertMessage = nil
                xStore.alertMessage = nil
            }
        } message: {
            Text(xStore.alertMessage ?? model.alertMessage ?? "")
        }
    }

    // MARK: - Sections

    private var previewSection: some View {
        Section {
            LiquidGlassPreview(lgDisabled: disableGlassBinding, lgFallback: fallbackBinding)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.vertical, 4)
        } header: {
            Label("Предпросмотр", systemImage: "eye")
        } footer: {
            Text("Так уведомление и кнопки выглядят при выключенном Liquid Glass или включённом Solarium Fallback.")
        }
        .oceanSection()
        .disabled(!model.ready || model.busy || xStore.busy)
    }

    private var accessSection: some View {
        Section {
            if model.loading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Проверка доступа к .GlobalPreferences…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } else if let error = model.prefsError {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Нет доступа к .GlobalPreferences", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    Button("Повторить") {
                        Task { await model.load() }
                    }
                    .disabled(model.busy || xStore.busy)
                }
            } else {
                Label("Доступ к .GlobalPreferences: чтение и запись OK", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundColor(.green)
            }
        } header: {
            Text("Доступ")
        } footer: {
            Text("hotd0g · /private/var/mobile/Library/Preferences/.GlobalPreferences.plist")
        }
        .oceanSection()
    }

    private var warningSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text("Некоторые ключи Liquid Glass могут не действовать на iOS 27. «Отключить Liquid Glass» и «Solarium Fallback» — самые надёжные переключатели; остальные могут игнорироваться в зависимости от сборки. После применения полностью перезагрузи устройство.")
                    .font(.footnote)
            }
            .padding(.vertical, 2)
        }
        .oceanSection()
    }

    private var systemGlassSection: some View {
        Section {
            ForEach(LiquidGlassCatalog.tweaks) { tweak in
                Toggle(isOn: Binding(
                    get: { model.state[tweak.key] ?? false },
                    set: { model.state[tweak.key] = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tweak.title)
                        Text(tweak.detail)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        } header: {
            Label("Системное стекло", systemImage: "drop.fill")
        } footer: {
            Text("Нативные переключатели Liquid Glass в .GlobalPreferences. Нажми «Применить», затем полностью перезагрузи устройство.")
        }
        .oceanSection()
        .disabled(!model.ready || model.loading || model.busy || xStore.busy)
    }

    @ViewBuilder
    private var xSection: some View {
        switch xStore.phase {
        case .idle, .checking:
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Проверка настроек X…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("X (Twitter)")
            }
        .oceanSection()
        case .needsAccess:
            Section {
                Label("Нет доступа к контейнерам приложений", systemImage: "lock.trianglebadge.exclamationmark")
                    .font(.footnote)
                    .foregroundColor(.orange)
                Text("Сначала нажми Try → hotd0g (при необходимости выбери Carrier Folder), затем повтори проверку.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button("Проверить снова") {
                    Task { await xStore.bootstrap() }
                }
                .disabled(xStore.busy || model.busy)
            } header: {
                Text("X (Twitter)")
            }
        .oceanSection()
        case .ready:
            Section {
                if xStore.available {
                    Toggle(isOn: Binding(
                        get: { xStore.enabled },
                        set: { value in Task { await xStore.setEnabled(value) } }
                    )) {
                        HStack(spacing: 12) {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.primary)
                                .frame(width: 28, height: 28)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(xStore.name)
                                if !xStore.detail.isEmpty {
                                    Text(xStore.detail)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .disabled(xStore.busy || model.busy)
                } else {
                    Text("X не найден или в него ещё не входили.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Button("Проверить снова") {
                        Task { await xStore.bootstrap() }
                    }
                    .disabled(xStore.busy || model.busy)
                }
            } header: {
                Text("X (Twitter)")
            } footer: {
                if xStore.available {
                    Text("Полностью закрой X перед переключением, затем полностью перезагрузи устройство, чтобы система не записала старые значения обратно.")
                }
            }
        .oceanSection()
        }
    }

    private var applySection: some View {
        Section {
            Button {
                Task { await model.apply() }
            } label: {
                Label("Применить", systemImage: "checkmark.circle")
            }
            .disabled(!model.ready || model.busy || xStore.busy || !model.isDirty)

            Button(role: .destructive) {
                confirmRestore = true
            } label: {
                Label("Восстановить оригиналы", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.ready || model.busy || xStore.busy || !model.hasBackup)
        } header: {
            Text("Применение")
        } footer: {
            Text("После Apply полностью перезагрузи устройство (не Respring). Если выключаешь опции — перезагрузи сразу, не жди, иначе iOS может вернуть старые значения. Меняются только ключи Liquid Glass; остальные настройки не затрагиваются.")
        }
        .oceanSection()
    }
}

// MARK: - Models

@MainActor
final class LiquidGlassModel: ObservableObject {
    @Published var state: [String: Bool] = [:]
    @Published var baseline: [String: Bool] = [:]
    @Published var ready = false
    @Published var loading = true
    @Published var prefsError: String?
    @Published var hasBackup = false
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var alertMessage: String?

    init() {
        let defaults = Dictionary(uniqueKeysWithValues: LiquidGlassCatalog.tweaks.map { ($0.key, false) })
        state = defaults
        baseline = defaults
    }

    var isDirty: Bool {
        LiquidGlassCatalog.tweaks.contains { tweak in
            let now = state[tweak.key] ?? false
            let old = baseline[tweak.key] ?? false
            return now != old
        }
    }

    func load() async {
        guard !busy else { return }
        loading = true
        prefsError = nil
        let result: Result<LiquidGlassSnapshot, Error> = await Task.detached(priority: .userInitiated) {
            Result { try LiquidGlassPrefs.load() }
        }.value
        loading = false
        switch result {
        case .success(let snapshot):
            state = snapshot.state
            baseline = snapshot.state
            hasBackup = snapshot.hasBackup
            ready = true
            prefsError = nil
        case .failure(let error):
            ready = false
            prefsError = error.localizedDescription
            hasBackup = LiquidGlassPrefs.hasBackup
        }
    }

    private func buildChanges() -> [String: GlassChange] {
        var changes: [String: GlassChange] = [:]
        for tweak in LiquidGlassCatalog.tweaks {
            let now = state[tweak.key] ?? false
            let old = baseline[tweak.key] ?? false
            guard now != old else { continue }
            if now {
                changes[tweak.key] = .set(tweak.onValue ?? true)
            } else if tweak.onValue == nil {
                // Plain booleans get an explicit false on disk so cfprefsd's
                // cached value does not win after a reboot.
                changes[tweak.key] = .set(false)
            } else {
                changes[tweak.key] = .remove
            }
        }
        return changes
    }

    func apply() async {
        guard ready, !busy else { return }
        let changes = buildChanges()
        guard !changes.isEmpty else { return }
        let desired = state
        let anyOff = changes.keys.contains { !(desired[$0] ?? false) }
        busy = true
        busyTitle = "Запись .GlobalPreferences…"
        let box: (outcome: GlassApplyOutcome?, error: Error?, logs: [String]) = await Task.detached(priority: .userInitiated) {
            var logs: [String] = []
            do {
                let outcome = try LiquidGlassPrefs.apply(changes: changes) { logs.append($0) }
                return (outcome, nil, logs)
            } catch {
                return (nil, error, logs)
            }
        }.value
        busy = false
        busyTitle = ""
        if box.outcome != nil {
            for key in changes.keys {
                baseline[key] = desired[key] ?? false
            }
            hasBackup = LiquidGlassPrefs.hasBackup
            var message: String
            if anyOff {
                message = "Опции выключены и проверены на диске. Полностью перезагрузи устройство сейчас — не делай Respring и не жди, иначе iOS может вернуть старые значения."
            } else {
                message = "Сохранено в .GlobalPreferences и проверено на диске. Подожди 1–2 минуты, затем полностью перезагрузи устройство (не Respring), чтобы применить изменения."
            }
            if !box.logs.isEmpty {
                message += "\n\n" + box.logs.suffix(4).joined(separator: "\n")
            }
            alertMessage = message
        } else {
            let detail = box.error?.localizedDescription ?? "Неизвестная ошибка"
            alertMessage = "Ошибка применения: \(detail)"
                + (box.logs.isEmpty ? "" : "\n\n" + box.logs.suffix(4).joined(separator: "\n"))
        }
    }

    func restore() async {
        guard ready, hasBackup, !busy else { return }
        busy = true
        busyTitle = "Восстановление…"
        let box: (snapshot: LiquidGlassSnapshot?, error: Error?, logs: [String]) = await Task.detached(priority: .userInitiated) {
            var logs: [String] = []
            do {
                _ = try LiquidGlassPrefs.restore { logs.append($0) }
                let snapshot = try LiquidGlassPrefs.load()
                return (snapshot, nil, logs)
            } catch {
                return (nil, error, logs)
            }
        }.value
        busy = false
        busyTitle = ""
        if let snapshot = box.snapshot {
            state = snapshot.state
            baseline = snapshot.state
            hasBackup = snapshot.hasBackup
            ready = true
            prefsError = nil
            var message = "Оригинальные значения восстановлены и проверены на диске. Подожди 1–2 минуты, затем полностью перезагрузи устройство (не Respring)."
            if !box.logs.isEmpty {
                message += "\n\n" + box.logs.suffix(4).joined(separator: "\n")
            }
            alertMessage = message
        } else {
            let detail = box.error?.localizedDescription ?? "Неизвестная ошибка"
            alertMessage = "Ошибка восстановления: \(detail)"
                + (box.logs.isEmpty ? "" : "\n\n" + box.logs.suffix(4).joined(separator: "\n"))
        }
    }
}

@MainActor
final class XGlassModel: ObservableObject {
    enum Phase: Equatable { case idle, checking, ready, needsAccess }

    @Published var phase: Phase = .idle
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var available = false
    @Published var enabled = false
    @Published var detail = ""
    @Published var name = "X (Twitter)"
    @Published var alertMessage: String?

    func bootstrap() async {
        if busy { return }
        busy = true
        busyTitle = "Проверка настроек X…"
        if phase != .ready && phase != .needsAccess { phase = .checking }
        let result = await Task.detached(priority: .userInitiated) {
            PosterAccess.invalidateFailures()
            return TwitterGlass.probe()
        }.value
        available = result.available
        enabled = result.enabled
        detail = result.detail
        name = result.displayName
        phase = result.accessReady ? .ready : .needsAccess
        busy = false
        busyTitle = ""
    }

    func setEnabled(_ on: Bool) async {
        guard available, !busy else { enabled = !on; return }
        busy = true
        busyTitle = "Изменение настроек X…"
        enabled = on
        let box: (probe: TwitterGlass.Probe?, error: Error?) = await Task.detached(priority: .userInitiated) {
            do {
                try TwitterGlass.setEnabled(on)
                return (TwitterGlass.probe(), nil)
            } catch {
                return (nil, error)
            }
        }.value
        busy = false
        busyTitle = ""
        if let probe = box.probe {
            available = probe.available
            enabled = probe.enabled
            detail = probe.detail
            name = probe.displayName
            if probe.enabled == on {
                alertMessage = on
                    ? "X: Liquid Glass включён. Полностью закрой X, затем полностью перезагрузи устройство."
                    : "X: Liquid Glass выключен. Полностью закрой X, затем полностью перезагрузи устройство."
            } else {
                alertMessage = "Настройки X записаны, но проверка не подтвердила изменение. Полностью закрой X и повтори."
            }
        } else {
            enabled = !on
            alertMessage = box.error?.localizedDescription
                ?? "Не удалось изменить настройки X. Убедись, что X полностью закрыт, и попробуй снова."
        }
    }
}

// MARK: - Preview

private struct LiquidGlassPreview: View {
    @Binding var lgDisabled: Bool
    @Binding var lgFallback: Bool

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: "wrench.and.screwdriver")
                    .foregroundColor(.white)
                    .frame(width: 45, height: 45)
                    .background(.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading) {
                    Text("Уведомление").fontWeight(.medium)
                    Text("Так выглядит уведомление!").font(.system(size: 14))
                }
                .font(.system(size: 14))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .modifier(GlassNotificationBG(lgDisabled: lgDisabled, lgFallback: lgFallback))

            HStack {
                Image(systemName: "flashlight.off.fill")
                    .resizable().scaledToFit()
                    .frame(width: 26, height: 26).padding()
                    .modifier(GlassActionBG(lgDisabled: lgDisabled, lgFallback: lgFallback))
                Spacer()
                Image(systemName: "camera.fill")
                    .resizable().scaledToFit()
                    .frame(width: 26, height: 26).padding()
                    .modifier(GlassActionBG(lgDisabled: lgDisabled, lgFallback: lgFallback))
            }
            .padding(.horizontal, 30)

            Capsule().frame(width: 145, height: 4)
        }
        .foregroundColor(.white)
        .padding(.horizontal).padding(.top).padding(.bottom, 10)
        .background(previewBackground)
    }

    @ViewBuilder
    private var previewBackground: some View {
        if UIImage(named: "solarium") != nil {
            Image("solarium").resizable().scaledToFill().brightness(-0.1)
        } else {
            LinearGradient(
                colors: [
                    Color(red: 0.95, green: 0.55, blue: 0.20),
                    Color(red: 0.60, green: 0.25, blue: 0.55),
                    Color(red: 0.15, green: 0.20, blue: 0.45)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .brightness(-0.05)
        }
    }
}

private struct GlassActionBG: ViewModifier {
    var lgDisabled: Bool
    var lgFallback: Bool

    func body(content: Content) -> some View {
        if lgDisabled {
            content.background(.ultraThinMaterial).clipShape(Capsule())
        } else if lgFallback {
            content.background(Color(.systemGray)).clipShape(Capsule())
        } else {
            if #available(iOS 26.0, *) {
                content.sharkGlassSurface(cornerRadius: 999, tint: .white.opacity(0.18))
            } else {
                content.background(.ultraThinMaterial).clipShape(Capsule())
            }
        }
    }
}

private struct GlassNotificationBG: ViewModifier {
    var lgDisabled: Bool
    var lgFallback: Bool

    func body(content: Content) -> some View {
        if lgDisabled {
            content.background(.black).clipShape(RoundedRectangle(cornerRadius: 26))
        } else if lgFallback {
            content.background(Color(.systemGray)).clipShape(RoundedRectangle(cornerRadius: 26))
        } else {
            if #available(iOS 26.0, *) {
                content.sharkGlassSurface(cornerRadius: 26, tint: .white.opacity(0.18))
            } else {
                content.background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 26))
            }
        }
    }
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
private extension View {
    func sharkGlassSurface(cornerRadius: CGFloat, tint: Color? = nil) -> some View {
        let base: Glass = .regular
        let glass = tint.map { base.tint($0) } ?? base
        return glassEffect(glass, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
#else
// Older Xcode SDKs (pre-iOS 26) do not expose Glass/glassEffect; keep the
// project buildable there with a material fallback for this preview only.
private extension View {
    func sharkGlassSurface(cornerRadius: CGFloat, tint: Color? = nil) -> some View {
        background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
#endif
