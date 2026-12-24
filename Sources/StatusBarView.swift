// SPDX-License-Identifier: GPL-3.0-only
// Status bar editor, adapted from Mikasa-san/Samae (GPL-3.0)
// for SharkTweaksRework.

import SwiftUI

struct StatusBarView: View {
    @StateObject private var model = StatusBarModel()
    @State private var showRespring = false

    var body: some View {
        Form {
            StatusPresetsView(model: model)
            carrierSection
            clockSection
            batterySection
            barsSection
            if model.usesArchive {
                hideIconsSection
            }
            resetSection
        }
        .oceanScreen()
        .navigationTitle("Статус-бар")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Применить") {
                    Task { await model.apply() }
                }
                .fontWeight(.semibold)
                .disabled(model.busy || !model.canApply)
            }
        }
        .overlay {
            if model.busy {
                ProgressView(model.busyTitle.isEmpty ? "Выполняется…" : model.busyTitle)
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(12)
            }
        }
        .alert("Статус-бар", isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; model.offerRespring = false } }
        )) {
            if model.offerRespring {
                Button("Respring") {
                    model.alertMessage = nil
                    model.offerRespring = false
                    showRespring = true
                }
                Button("OK", role: .cancel) {
                    model.alertMessage = nil
                    model.offerRespring = false
                }
            } else {
                Button("OK", role: .cancel) {
                    model.alertMessage = nil
                    model.offerRespring = false
                }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .fullScreenCover(isPresented: $showRespring) {
            NeoSpringView()
        }
    }

    private var carrierSection: some View {
        Section {
            Toggle("Имя оператора", isOn: $model.config.carrierOn)
            if model.config.carrierOn {
                TextField("Текст оператора", text: $model.config.carrier)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Toggle("Имя второй SIM", isOn: $model.config.secondaryCarrierOn)
            if model.config.secondaryCarrierOn {
                TextField("Текст оператора", text: $model.config.secondaryCarrier)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            if model.usesArchive {
                Picker("Тип сети", selection: $model.config.cellularType) {
                    Text("5G").tag(10)
                    Text("5GA").tag(15)
                    Text("5G+").tag(11)
                    Text("5G UW").tag(12)
                    Text("5G UC").tag(13)
                    Text("5GE").tag(7)
                    Text("4G").tag(5)
                    Text("LTE").tag(6)
                    Text("LTE-A").tag(8)
                    Text("LTE+").tag(9)
                    Text("3G").tag(4)
                    Text("EDGE").tag(3)
                    Text("GPRS").tag(2)
                    Text("1x").tag(1)
                    Text("Спутник").tag(14)
                }
                .pickerStyle(.menu)
            }
        } header: {
            Text("Оператор")
        } footer: {
            Text("Подменяет название сотовой сети в статус-баре. Вторая SIM показывается только на устройствах с двумя SIM.")
        }
        .oceanSection()
    }

    private var clockSection: some View {
        Section {
            Toggle("Текст часов", isOn: $model.config.timeOn)
            if model.config.timeOn {
                TextField("Текст часов", text: $model.config.time)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("Часы")
        }
        .oceanSection()
    }

    private var batterySection: some View {
        Section {
            Toggle("Процент батареи", isOn: $model.config.batteryOn)
            if model.config.batteryOn {
                Stepper(value: $model.config.battery, in: 0...100) {
                    LabeledContent("Показанное значение", value: "\(model.config.battery)%")
                }
            }
        } header: {
            Text("Батарея")
        }
        .oceanSection()
    }

    private var barsSection: some View {
        Section {
            Toggle("Полоски сотовой сети", isOn: $model.config.gsmOn)
            if model.config.gsmOn {
                Stepper(value: $model.config.gsmBars, in: 0...4) {
                    LabeledContent("Полоски", value: "\(model.config.gsmBars)")
                }
            }
            Toggle("Полоски второй SIM", isOn: $model.config.secondaryGsmOn)
            if model.config.secondaryGsmOn {
                Stepper(value: $model.config.secondaryGsmBars, in: 0...4) {
                    LabeledContent("Полоски", value: "\(model.config.secondaryGsmBars)")
                }
            }
            Toggle("Полоски Wi-Fi", isOn: $model.config.wifiOn)
            if model.config.wifiOn {
                Stepper(value: $model.config.wifiBars, in: 0...3) {
                    LabeledContent("Полоски", value: "\(model.config.wifiBars)")
                }
            }
        } header: {
            Text("Индикаторы сети")
        }
        .oceanSection()
    }

    private var hideIconsSection: some View {
        Section {
            Toggle("Скрыть VPN", isOn: $model.config.hideVPN)
            Toggle("Скрыть геолокацию", isOn: $model.config.hideLocation)
            Toggle("Скрыть блокировку поворота", isOn: $model.config.hideRotationLock)
            Toggle("Скрыть будильник", isOn: $model.config.hideAlarm)
            Toggle("Скрыть беззвучный режим", isOn: $model.config.hideRingerSilence)
            Toggle("Скрыть фокусирование", isOn: $model.config.hideQuietMode)
            Toggle("Скрыть Bluetooth", isOn: $model.config.hideBluetooth)
        } header: {
            Text("Скрыть иконки")
        }
        .oceanSection()
    }

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                Task { await model.restoreOriginal() }
            } label: {
                Label("Восстановить оригинальный статус-бар", systemImage: "arrow.uturn.backward")
            }
            .disabled(model.busy)
            Button(role: .destructive) {
                Task { await model.resetArchive() }
            } label: {
                Label("Сбросить статус-бар", systemImage: "trash")
            }
            .disabled(model.busy)
        } footer: {
            Text("Сброс полностью удаляет файл override, и iOS возвращает настоящий статус-бар. На iOS 27 после восстановления или сброса перезагрузи устройство сразу, без Respring.")
        }
        .oceanSection()
    }
}

// MARK: - Presets

private struct StatusPresetsView: View {
    @ObservedObject var model: StatusBarModel
    @State private var naming = false
    @State private var name = ""
    @State private var failure: String?

    private var active: [(String, WritableKeyPath<StatusBarConfig, Bool>)] {
        StatusBarConfig.items.filter { model.config[keyPath: $0.1] }
    }

    var body: some View {
        Section {
            Menu {
                ForEach(model.presets) { preset in
                    Button(preset.name) {
                        model.config = preset.config
                    }
                }
                Button("Сохранить текущий пресет") {
                    name = ""
                    naming = true
                }
                if !model.presets.isEmpty {
                    Menu("Удалить") {
                        ForEach(model.presets) { preset in
                            Button(preset.name, role: .destructive) {
                                save(model.presets.filter { $0.id != preset.id })
                            }
                        }
                    }
                }
            } label: {
                Label("Пресеты статус-бара", systemImage: "square.stack")
            }
            .disabled(model.presetError != nil)
            if let error = model.presetError ?? failure {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            if !active.isEmpty {
                Menu {
                    ForEach(active, id: \.0) { title, flag in
                        Button(title) {
                            model.config[keyPath: flag] = false
                        }
                    }
                } label: {
                    Label("Сбросить один пункт", systemImage: "arrow.uturn.backward")
                }
            }
        } footer: {
            Text("Выбери пресет или сбрось пункт, затем нажми «Применить».")
        }
        .oceanSection()
        .disabled(model.busy)
        .alert("Сохранить текущий пресет", isPresented: $naming) {
            TextField("Название пресета", text: $name)
            Button("Сохранить") {
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                save(model.presets + [StatusPreset(name: title, config: model.config)])
            }
            .disabled(invalidName)
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Используй уникальное имя до 48 символов.")
        }
    }

    private var invalidName: Bool {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty || title.count > 48 || model.presets.contains { $0.id == title.lowercased() }
    }

    private func save(_ presets: [StatusPreset]) {
        do {
            try model.replacePresets(presets)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}
