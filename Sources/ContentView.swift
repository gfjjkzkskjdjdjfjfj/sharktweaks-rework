import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var selectedExploit: Exploit = .worseQuery
    @State private var isRunning = false
    @State private var showAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""

    @State private var showCarrierPicker = false
    @State private var carrierReady = false

    @State private var showDisableGlassWarning = false
    @State private var openDisableGlassScreen = false

    private var isBusy: Bool { isRunning }

    private let systemTweaksDomains: Set<PlistDomain> = [
        .springboard, .globalPreferences, .sharingd, .coreAnimation, .safari,
        .pasteboard, .accessibility, .coreMotion, .appStore, .backboardd,
        .wifiUI, .tapToRadar, .wifiApp, .chronod
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Exploit", selection: $selectedExploit) {
                        ForEach(Exploit.allCases) { exploit in
                            Text(exploit.title).tag(exploit)
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(isBusy)

                    Button {
                        tryExploit()
                    } label: {
                        HStack(spacing: 8) {
                            if isRunning {
                                ProgressView()
                            }
                            Text("Try")
                        }
                    }
                    .disabled(isBusy)
                } header: {
                    Text("Sandbox Escape")
                } footer: {
                    Text(footerText)
                }

                if selectedExploit == .hotd0g {
                    Section {
                        Button("Carrier Folder (On My iPhone)") {
                            showCarrierPicker = true
                        }
                        .disabled(isBusy)

                        Text(carrierReady ? "Carrier: найден" : "Carrier: не найден — выберите папку в On My iPhone")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } header: {
                        Text("hotd0g Carrier (iOS 18/27)")
                    } footer: {
                        Text("На iOS 18 и 27 hotd0g нужна FileProvider-папка. Выберите любую папку в «На iPhone» (например, SharkTweaks). На iOS 27 приложение также попробует найти carrier само.")
                    }
                }

                Section {
                    NavigationLink {
                        PasscodeThemeView()
                    } label: {
                        Label("Passcode Changer", systemImage: "lock.rotation")
                    }
                    NavigationLink {
                        IconThemeTool()
                    } label: {
                        Label("Иконки", systemImage: "app.badge")
                    }
                    NavigationLink {
                        IconiOS18View()
                    } label: {
                        Label("Иконки iOS 18", systemImage: "photo.on.rectangle")
                    }
                    NavigationLink {
                        ResolutionView()
                    } label: {
                        Label("Разрешение", systemImage: "rectangle.expand.vertical")
                    }
                    NavigationLink {
                        WallpaperView()
                    } label: {
                        Label("Анимированные обои", systemImage: "photo.on.rectangle.angled")
                    }
                    NavigationLink {
                        LiquidGlassView()
                    } label: {
                        Label("Liquid Glass", systemImage: "drop.fill")
                    }
                    Button {
                        showDisableGlassWarning = true
                    } label: {
                        HStack {
                            Label("Completely disable Liquid Glass", systemImage: "nosign")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                    }
                    .alert("Completely disable Liquid Glass", isPresented: $showDisableGlassWarning) {
                        Button("Отмена", role: .cancel) {}
                        Button("Продолжить") {
                            openDisableGlassScreen = true
                        }
                    } message: {
                        Text("После применения визуально сломаются клавиатура, раскраска иконок, шторка (Пункт управления и уведомления) и некоторые другие элементы интерфейса. Функционально всё продолжит работать — пользоваться в целом можно, но выглядеть будет сломанно. После применения понадобится полная перезагрузка (не Respring).")
                    }
                    NavigationLink {
                        DeviceTweaksView()
                    } label: {
                        Label("Твики", systemImage: "wrench.and.screwdriver")
                    }
                    NavigationLink {
                        StatusBarView()
                    } label: {
                        Label("Статус-бар", systemImage: "cellularbars")
                    }
                    NavigationLink {
                        OTAView()
                    } label: {
                        Label("OTA обновления", systemImage: "arrow.down.circle.dotted")
                    }
                    NavigationLink {
                        SpringBoardCatalogView(
                            domains: systemTweaksDomains,
                            title: "Системные настройки",
                            hiddenGroups: SBProfileCatalog.experimentalGroups.union(["Liquid Glass"])
                        )
                    } label: {
                        Label("Системные настройки", systemImage: "switch.2")
                    }
                } header: {
                    Text("Tweaks")
                } footer: {
                    Text("Passcode Changer — замена клавиш 0–9 на экране ввода пароля (TelephonyUI). Иконки — свои иконки приложений через WebClips, темы из онлайн-репозитория Cowabunga и папок, пресеты домашнего экрана. Анимированные обои — применение .tendies-пакетов для PosterBoard через hotd0g. Liquid Glass — системные переключатели стекла и режим Liquid Glass в X (Twitter). Твики — Custom Device Name, нижняя подпись и GestaltX-пресеты MobileGestalt. Статус-бар — оператор, часы, батарея, полоски сети и скрытие иконок. OTA обновления — блокировка OTA. Системные настройки — скрытые переключатели SpringBoard и системных доменов из Samae.")
                }

            }
            .navigationTitle("SharkTweaks")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $openDisableGlassScreen) {
                CompletelyDisableLiquidGlassView()
            }
            .onAppear {
                carrierReady = hd_has_carrier()
            }
            .onChange(of: selectedExploit) { _, _ in
                carrierReady = hd_has_carrier()
            }
            .fileImporter(
                isPresented: $showCarrierPicker,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                handleCarrierPick(result)
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
        }
    }


    private var footerText: String {
        switch selectedExploit {
        case .worseQuery:
            return "worse_query (адаптация livecontainer-worsequery). iOS 26.0–26.7.2, 27.0–27.3 beta 1."
        case .hotd0g:
            return "hotd0g (lostfnm). iOS 15.0–27.3 RC. В LiveContainer включите «Использовать ИД пакета LiveContainer» в настройках приложения."
        }
    }

    private func tryExploit() {
        isRunning = true
        let exploit = selectedExploit
        ExploitRunner.run(exploit) { result in
            isRunning = false
            carrierReady = hd_has_carrier()
            alertTitle = result.success ? "Удалось" : "Не удалось"
            alertMessage = result.message
            showAlert = true
        }
    }

    private func handleCarrierPick(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let dict = (hd_set_carrier_url(url) as? [AnyHashable: Any]) ?? [:]
            let ok = dict["ok"] as? Bool ?? false
            carrierReady = hd_has_carrier()
            alertTitle = ok ? "Carrier сохранён" : "Carrier не сохранён"
            alertMessage = ok
                ? "Папка выбрана. Теперь нажмите Try."
                : (dict["error"] as? String ?? "Не удалось получить FileProvider-идентификатор папки.")
            showAlert = true
        case .failure(let error):
            alertTitle = "Carrier не выбран"
            alertMessage = error.localizedDescription
            showAlert = true
        }
    }
}
