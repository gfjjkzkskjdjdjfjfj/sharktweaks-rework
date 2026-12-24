// SPDX-License-Identifier: GPL-3.0-only
// OTA update blocker UI, adapted from Mikasa-san/Samae (GPL-3.0)
// for SharkTweaksRework.

import SwiftUI

@MainActor
final class OTAModel: ObservableObject {
    @Published var wantBlock = false
    @Published var useGestalt = false
    @Published var prefsBlocked = false
    @Published var gestaltBlocked = false
    @Published var busy = false
    @Published var alert: String?

    func load() async {
        let result: (prefs: Bool, gestalt: Bool) = await Task.detached(priority: .userInitiated) {
            (OTAStore.isPrefsBlocked, OTAStore.isGestaltBlocked)
        }.value
        prefsBlocked = result.prefs
        gestaltBlocked = result.gestalt
        wantBlock = result.prefs
        useGestalt = result.gestalt || (MGCompat.isSupported && result.prefs)
    }

    func apply() async {
        guard !busy else { return }
        busy = true
        let block = wantBlock
        let mg = useGestalt
        let result: Result<(Bool, Bool), Error> = await Task.detached(priority: .userInitiated) {
            do {
                if block {
                    return .success(try OTAStore.block(useGestalt: mg) { _ in })
                } else {
                    return .success(try OTAStore.unblock(useGestalt: mg) { _ in })
                }
            } catch {
                return .failure(error)
            }
        }.value
        busy = false
        switch result {
        case .success(let (p, g)):
            if block {
                alert = p ? (g
                    ? "OTA-обновления заблокированы. Preference plist-файлы и флаги MobileGestalt установлены. Нажми Respring для применения."
                    : "Preference plist-файлы установлены. Нажми Respring для применения.")
                    : "Изменение не сохранилось. Ничего не записано."
            } else {
                alert = "Блокировка OTA снята. Нажми Respring для применения."
            }
        case .failure(let error):
            alert = "Не удалось применить: \(error.localizedDescription)"
        }
        await load()
    }
}

struct OTAView: View {
    @StateObject private var model = OTAModel()

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title3)
                            .foregroundColor(.orange)
                        Text("Блокировка OTA-обновлений")
                            .font(.headline)
                    }
                    Text("Не даёт iOS предлагать обновления по воздуху. Записывает SUQueryCustomerBuilds = NO в два plist-файла Software Update, а на поддерживаемых iOS — три внутренних флага MobileGestalt, чтобы iOS обращался к внутренним каталогам Apple без подписанных OTA. Не блокирует обновление через Finder/iTunes или IPSW — только OTA.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 4)
            }
        .oceanSection()

            Section {
                Toggle("Блокировать OTA-обновления", isOn: $model.wantBlock)
                    .disabled(model.busy)
            } footer: {
                Text("Затрагивает com.apple.softwareupdateservicesd.plist и com.apple.MobileSoftwareUpdate.plist.")
                    .font(.footnote)
            }
        .oceanSection()

            Section {
                Toggle("Также использовать MobileGestalt", isOn: $model.useGestalt)
                    .disabled(model.busy || !MGCompat.isSupported)
                if !MGCompat.isSupported {
                    Label("Слой MobileGestalt поддерживается только на iOS 26.0 – 27.3 beta 1.",
                          systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("Слой MobileGestalt")
            } footer: {
                Text("Устанавливает флаги InternalBuild, InternalInstall и InternalSettings в кэш MobileGestalt. Для этого слоя нужна полная перезагрузка устройства. Бэкап сохраняется автоматически перед первым изменением — восстановить можно кнопкой «Восстановить оригиналы» в разделе Твики.")
                    .font(.footnote)
            }
        .oceanSection()

            Section {
                HStack {
                    Text("Preference plists")
                    Spacer()
                    Image(systemName: model.prefsBlocked ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(model.prefsBlocked ? .green : .secondary)
                }
                HStack {
                    Text("MobileGestalt")
                    Spacer()
                    Image(systemName: model.gestaltBlocked ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(model.gestaltBlocked ? .green : .secondary)
                }
            } header: {
                Text("Текущий статус")
            }
        .oceanSection()
        }
        .oceanScreen()
        .navigationTitle("OTA обновления")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Применить") {
                    Task { await model.apply() }
                }
                .fontWeight(.semibold)
                .disabled(model.busy)
            }
        }
        .overlay {
            if model.busy {
                ProgressView("Применение…")
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .task { await model.load() }
        .alert("OTA обновления", isPresented: Binding(
            get: { model.alert != nil },
            set: { if !$0 { model.alert = nil } }
        )) {
            Button("OK", role: .cancel) { model.alert = nil }
        } message: {
            Text(model.alert ?? "")
        }
    }
}
