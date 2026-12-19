import SwiftUI

struct ContentView: View {
    @State private var selectedExploit: Exploit = .worseQuery
    @State private var isRunning = false
    @State private var showAlert = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""

    private var iosVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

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
                    .disabled(isRunning)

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
                    .disabled(isRunning)
                } header: {
                    Text("Sandbox Escape")
                } footer: {
                    Text(footerText)
                }
            }
            .navigationTitle("SharkTweaks")
            .navigationBarTitleDisplayMode(.inline)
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
            return "hotd0g (lostfnm). iOS 15.0–27.3 RC."
        }
    }

    private func tryExploit() {
        isRunning = true
        let exploit = selectedExploit
        ExploitRunner.run(exploit) { result in
            isRunning = false
            alertTitle = result.success ? "Удалось" : "Не удалось"
            alertMessage = result.message
            showAlert = true
        }
    }
}
