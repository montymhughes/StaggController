import SwiftUI

struct ContentView: View {
    @StateObject private var store  = KettleStore()
    @StateObject private var logger = SessionLogger()
    @State private var showIPSheet = false
    @State private var ipDraft = ""

    var body: some View {
        TabView {
            BrewView()
                .tabItem { Label("Brew", systemImage: "flame") }

            SessionView()
                .tabItem { Label("Sessions", systemImage: "chart.line.uptrend.xyaxis") }

            PanelView()
                .tabItem { Label("Panel", systemImage: "dial.medium") }

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }

            ScheduleView()
                .tabItem { Label("Schedule", systemImage: "calendar.badge.clock") }

            ConsoleView()
                .tabItem { Label("Console", systemImage: "terminal") }
        }
        .environmentObject(store)
        .environmentObject(logger)
        .frame(minWidth: 600, minHeight: 540)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    ipDraft = store.kettleIP
                    showIPSheet = true
                } label: {
                    Label(store.kettleIP, systemImage: "network")
                }
                .help("Change kettle IP address")
            }
        }
        .sheet(isPresented: $showIPSheet) {
            IPSheet(ip: $ipDraft) { newIP in
                store.kettleIP = newIP
            }
        }
        .onAppear {
            store.logger = logger
            Task { await store.loadSettings() }
        }
    }
}

struct IPSheet: View {
    @Binding var ip: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Text("Kettle IP Address")
                .font(.headline)
            TextField("192.168.1.112", text: $ip)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .font(.body.monospaced())
                .onSubmit { save() }
            Text("The local network IP of your Fellow Stagg EKG Pro.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 300)
    }

    private func save() {
        let cleaned = ip.trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty else { return }
        onSave(cleaned)
        dismiss()
    }
}
