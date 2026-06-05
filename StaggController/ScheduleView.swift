import SwiftUI

struct ScheduleView: View {
    @EnvironmentObject var store: KettleStore

    @State private var enabled = false
    @State private var repeat_ = false
    @State private var hour: Int = 7
    @State private var minute: Int = 0
    @State private var tempC: Double = 95.0
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                Toggle("Schedule Enabled", isOn: $enabled)
                Toggle("Repeat Daily", isOn: $repeat_)
            }

            Section("Time") {
                HStack {
                    Text("Hour")
                    Spacer()
                    Picker("", selection: $hour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(String(format: "%02d", h)).tag(h)
                        }
                    }
                    .frame(width: 64)
                }
                HStack {
                    Text("Minute")
                    Spacer()
                    Picker("", selection: $minute) {
                        ForEach([0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55], id: \.self) { m in
                            Text(String(format: "%02d", m)).tag(m)
                        }
                    }
                    .frame(width: 64)
                }
            }

            Section("Target Temperature") {
                HStack(spacing: 8) {
                    Button("-1") { tempC = max(40, tempC - 1) }.buttonStyle(.bordered)
                    Text(String(format: "%.0f°C", tempC))
                        .frame(minWidth: 64)
                        .monospacedDigit()
                    Button("+1") { tempC = min(100, tempC + 1) }.buttonStyle(.bordered)
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach([80, 85, 90, 95, 100], id: \.self) { t in
                            Button("\(t)°") { tempC = Double(t) }
                                .buttonStyle(.bordered)
                                .tint(Int(tempC) == t ? .accentColor : nil)
                        }
                    }
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button("Save Schedule") {
                        let timeStr = "\(hour):\(minute)"
                        store.setSchedule(
                            on: enabled,
                            time: timeStr,
                            tempC: tempC,
                            repeat: repeat_
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
            }

            if store.settings.schedon {
                Section("Current Schedule") {
                    LabeledContent("Status", value: store.settings.schedon ? "On" : "Off")
                    LabeledContent("Time", value: store.settings.schtime)
                    LabeledContent("Repeat", value: store.settings.repeatSched ? "Daily" : "Once")
                    if let t = store.settings.schtemprC {
                        LabeledContent("Target", value: String(format: "%.0f°C", t))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            Task {
                await store.loadSettings()
                enabled  = store.settings.schedon
                repeat_  = store.settings.repeatSched
                tempC    = store.settings.schtemprC ?? 95.0
                let parts = store.settings.schtime.split(separator: ":")
                if parts.count == 2 {
                    hour   = Int(parts[0]) ?? 7
                    minute = Int(parts[1]) ?? 0
                }
            }
        }
    }
}
