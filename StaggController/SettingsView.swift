import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: KettleStore
    @State private var chime: Int = 5
    @State private var altitude: Int = 0
    @State private var clockmode: Int = 1
    @State private var units: Bool = true
    @State private var boil: Bool = false
    @State private var guide: Bool = false
    @State private var ble: Bool = true
    @State private var loaded = false

    var body: some View {
        Form {
            Section("Heating") {
                Picker("Units", selection: $units) {
                    Text("°C").tag(true)
                    Text("°F").tag(false)
                }
                .pickerStyle(.segmented)
                .onChange(of: units) { _, val in store.setUnits(val) }

                Toggle("Pre-Boil First", isOn: $boil)
                    .onChange(of: boil) { _, val in store.setBoil(val) }

                Toggle("Brew Guide Mode", isOn: $guide)
                    .onChange(of: guide) { _, val in store.setGuide(val) }

                HStack {
                    Text("Chime Volume")
                    Spacer()
                    HStack(spacing: 6) {
                        Button("-") { chime = max(0, chime - 1); store.setChime(chime) }
                            .buttonStyle(.bordered)
                        Text("\(chime)").frame(minWidth: 24).monospacedDigit()
                        Button("+") { chime = min(10, chime + 1); store.setChime(chime) }
                            .buttonStyle(.bordered)
                    }
                }

                HStack {
                    Text("Altitude (ft)")
                    Spacer()
                    HStack(spacing: 6) {
                        Button("-100") { altitude = max(0, altitude - 100); store.setAltitude(altitude) }
                            .buttonStyle(.bordered)
                        Text("\(altitude)").frame(minWidth: 40).monospacedDigit()
                        Button("+100") { altitude += 100; store.setAltitude(altitude) }
                            .buttonStyle(.bordered)
                    }
                }
            }

            Section("Display") {
                Picker("Clock Mode", selection: $clockmode) {
                    Text("Off").tag(0)
                    Text("Digital").tag(1)
                    Text("Analog").tag(2)
                }
                .pickerStyle(.segmented)
                .onChange(of: clockmode) { _, val in store.setClockMode(val) }
            }

            Section("Connectivity") {
                Toggle("BLE Enabled", isOn: $ble)
                    .onChange(of: ble) { _, val in
                        Task { try? await store.client.raw(val ? "bleen" : "bledis") }
                    }
            }

            Section("Device") {
                HStack {
                    Text("Kettle Clock")
                    Spacer()
                    Button("Sync to Now") { store.syncClock() }.buttonStyle(.bordered)
                }
                HStack {
                    Text("Buzzer")
                    Spacer()
                    Button("Test") { store.buzz() }.buttonStyle(.bordered)
                }
                HStack {
                    Text("Refresh Settings")
                    Spacer()
                    Button("Reload") { Task { await store.loadSettings(); syncFromStore() } }
                        .buttonStyle(.bordered)
                }
            }

            Section("Virtual Controls") {
                HStack(spacing: 8) {
                    Text("Menu nav")
                    Spacer()
                    Button("☰ Menu")   { store.sendKey("1") }.buttonStyle(.bordered)
                    Button("← Left")  { store.sendKey("q") }.buttonStyle(.bordered)
                    Button("→ Right")  { store.sendKey("w") }.buttonStyle(.bordered)
                    Button("◉ Select") { store.sendKey("2") }.buttonStyle(.bordered)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            Task {
                await store.loadSettings()
                syncFromStore()
            }
        }
    }

    private func syncFromStore() {
        chime     = store.settings.chime
        altitude  = store.settings.altitude
        clockmode = store.settings.clockmode
        units     = store.settings.units == 1
        boil      = store.settings.boil
        guide     = store.settings.guide
        ble       = !store.settings.bledis
    }
}
