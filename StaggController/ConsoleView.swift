import SwiftUI

// MARK: - Console View

struct ConsoleView: View {
    @EnvironmentObject var store: KettleStore
    @State private var rawCmd = ""
    @State private var rawOutput = ""
    @State private var isSending = false
    @State private var log: [ConsoleEntry] = []

    var body: some View {
        HSplitView {
            // ── Command list ──────────────────────────────────────────
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(KettleCommandGroup.all) { group in
                        Text(group.title)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 12)
                            .padding(.bottom, 2)

                        ForEach(group.commands) { cmd in
                            CommandRow(cmd: cmd) { result in
                                addLog(cmd: cmd.preview, output: result)
                            }
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .frame(minWidth: 280, maxWidth: 360)

            // ── Output console ────────────────────────────────────────
            VStack(spacing: 0) {
                // Console log
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(log) { entry in
                                ConsoleRow(entry: entry)
                                    .id(entry.id)
                            }
                        }
                        .padding(12)
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .onChange(of: log.count) { _, _ in
                        if let last = log.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                Divider()

                // Raw command input
                HStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .foregroundStyle(.secondary)
                        .font(.caption)

                    TextField("raw command…", text: $rawCmd)
                        .font(.system(.body, design: .monospaced))
                        .textFieldStyle(.plain)
                        .onSubmit { sendRaw() }

                    Button("Send") { sendRaw() }
                        .buttonStyle(.bordered)
                        .disabled(rawCmd.isEmpty || isSending)
                        .controlSize(.small)

                    Button {
                        log = []
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Clear console")
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor))
            }
        }
        .environmentObject(store)
    }

    private func sendRaw() {
        guard !rawCmd.isEmpty else { return }
        let cmd = rawCmd
        rawCmd = ""
        isSending = true
        addLog(cmd: cmd, output: nil)
        Task {
            do {
                let result = try await store.client.raw(cmd)
                let cleaned = cleanOutput(result)
                await MainActor.run {
                    addLog(cmd: nil, output: cleaned)
                    isSending = false
                }
            } catch {
                await MainActor.run {
                    addLog(cmd: nil, output: "✗ \(error.localizedDescription)")
                    isSending = false
                }
            }
        }
    }

    private func addLog(cmd: String?, output: String?) {
        if let cmd {
            log.append(ConsoleEntry(type: .command, text: "→ \(cmd)"))
        }
        if let output, !output.isEmpty {
            log.append(ConsoleEntry(type: .output, text: output))
        }
        if log.count > 200 { log = Array(log.suffix(200)) }
    }

    private func cleanOutput(_ raw: String) -> String {
        raw.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty &&
                !line.hasPrefix("<") &&
                !line.hasPrefix("I (") &&
                !line.hasPrefix("</")
            }
            .joined(separator: "\n")
    }
}

// MARK: - Console entry

struct ConsoleEntry: Identifiable {
    let id = UUID()
    enum EntryType { case command, output }
    let type: EntryType
    let text: String
    let timestamp = Date()
}

struct ConsoleRow: View {
    let entry: ConsoleEntry

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(entry.timestamp, format: .dateTime.hour().minute().second())
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 70, alignment: .leading)

            Text(entry.text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(entry.type == .command ? Color.orange : Color.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 1)
    }
}

// MARK: - Command row

struct CommandRow: View {
    let cmd: KettleCommand
    let onResult: (String) -> Void
    @EnvironmentObject var store: KettleStore
    @State private var isBusy = false

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(cmd.name)
                    .font(.system(size: 12, design: .monospaced))
                    .fontWeight(.medium)
                if let desc = cmd.description {
                    Text(desc)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Interactive control if command has a parameter
            cmd.control.map { control in
                AnyView(ControlWidget(control: control, cmd: cmd, onResult: onResult))
            }

            // Send button
            Button {
                send(cmd.preview)
            } label: {
                if isBusy {
                    ProgressView().controlSize(.mini)
                } else {
                    Text("Run")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isBusy)
            .help(cmd.preview)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
    }

    private func send(_ rawCmd: String) {
        isBusy = true
        onResult(rawCmd)
        Task {
            do {
                let result = try await store.client.raw(rawCmd)
                let lines = result.components(separatedBy: "\n")
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty &&
                              !$0.hasPrefix("<") && !$0.hasPrefix("I (") }
                    .joined(separator: "\n")
                await MainActor.run {
                    onResult(lines.isEmpty ? "OK" : lines)
                    isBusy = false
                }
            } catch {
                await MainActor.run {
                    onResult("✗ \(error.localizedDescription)")
                    isBusy = false
                }
            }
        }
    }
}

// MARK: - Control widget

struct ControlWidget: View {
    let control: CommandControl
    let cmd: KettleCommand
    let onResult: (String) -> Void
    @EnvironmentObject var store: KettleStore
    @State private var intVal: Int = 0
    @State private var doubleVal: Double = 0
    @State private var selectedOption: String = ""
    @State private var textVal: String = ""

    var body: some View {
        Group {
            switch control {
            case .stepper(let min, let max, let step, let unit):
                HStack(spacing: 4) {
                    Stepper(value: $intVal, in: min...max, step: step) {
                        Text("\(intVal)\(unit)")
                            .font(.caption.monospacedDigit())
                            .frame(minWidth: 40)
                    }
                }
                .onAppear { intVal = control.defaultInt }

            case .slider(let min, let max, let step):
                HStack(spacing: 4) {
                    Slider(value: $doubleVal, in: min...max, step: step)
                        .frame(width: 80)
                    Text(String(format: "%.1f", doubleVal))
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: 36)
                }
                .onAppear { doubleVal = min }

            case .picker(let options):
                Picker("", selection: $selectedOption) {
                    ForEach(options, id: \.self) { opt in
                        Text(opt).tag(opt)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 100)
                .onAppear { selectedOption = options.first ?? "" }

            case .textField(let placeholder):
                TextField(placeholder, text: $textVal)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                    .font(.caption.monospaced())
            }
        }
    }
}

// MARK: - Command model

enum CommandControl {
    case stepper(min: Int, max: Int, step: Int, unit: String)
    case slider(min: Double, max: Double, step: Double)
    case picker(options: [String])
    case textField(placeholder: String)

    var defaultInt: Int {
        if case .stepper(let min, _, _, _) = self { return min }
        return 0
    }
}

struct KettleCommand: Identifiable {
    let id = UUID()
    let name: String
    let description: String?
    let buildCommand: (CommandControl?, Any) -> String
    let control: CommandControl?

    var preview: String { buildCommand(control, 0) }
}

struct KettleCommandGroup: Identifiable {
    let id = UUID()
    let title: String
    let commands: [KettleCommand]

    static let all: [KettleCommandGroup] = [

        KettleCommandGroup(title: "MODE", commands: [
            KettleCommand(name: "ss S_Heat", description: "Start heating", buildCommand: { _, _ in "ss S_Heat" }, control: nil),
            KettleCommand(name: "ss S_Hold", description: "Hold at target", buildCommand: { _, _ in "ss S_Hold" }, control: nil),
            KettleCommand(name: "ss S_Off", description: "Turn off", buildCommand: { _, _ in "ss S_Off" }, control: nil),
        ]),

        KettleCommandGroup(title: "TEMPERATURE", commands: [
            KettleCommand(
                name: "settempr",
                description: "Set target temperature (°C)",
                buildCommand: { _, val in
                    let c = val as? Double ?? 95
                    let f = c * 9 / 5 + 32
                    return String(format: "setsettingd settempr %.1f", f)
                },
                control: .slider(min: 40, max: 100, step: 0.5)
            ),
        ]),

        KettleCommandGroup(title: "SETTINGS", commands: [
            KettleCommand(
                name: "hold",
                description: "Hold duration (minutes)",
                buildCommand: { _, val in "setsetting hold \(val as? Int ?? 30)" },
                control: .stepper(min: 1, max: 120, step: 1, unit: "m")
            ),
            KettleCommand(
                name: "chime",
                description: "Chime volume (0–10)",
                buildCommand: { _, val in "setsetting chime \(val as? Int ?? 5)" },
                control: .stepper(min: 0, max: 10, step: 1, unit: "")
            ),
            KettleCommand(
                name: "altitude",
                description: "Altitude in feet",
                buildCommand: { _, val in "setsetting altitude \(val as? Int ?? 0)" },
                control: .stepper(min: 0, max: 14000, step: 100, unit: "ft")
            ),
            KettleCommand(
                name: "boil",
                description: "Pre-boil on/off",
                buildCommand: { _, val in "setsetting boil \(val as? Int ?? 0)" },
                control: .picker(options: ["0 (off)", "1 (on)"])
            ),
            KettleCommand(
                name: "guide",
                description: "Brew guide on/off",
                buildCommand: { _, val in "setsetting guide \(val as? Int ?? 0)" },
                control: .picker(options: ["0 (off)", "1 (on)"])
            ),
            KettleCommand(
                name: "schedon",
                description: "Schedule on/off",
                buildCommand: { _, val in "setsetting schedon \(val as? Int ?? 0)" },
                control: .picker(options: ["0 (off)", "1 (on)"])
            ),
            KettleCommand(
                name: "Repeat_sched",
                description: "Repeat schedule daily",
                buildCommand: { _, val in "setsetting Repeat_sched \(val as? Int ?? 0)" },
                control: .picker(options: ["0 (once)", "1 (daily)"])
            ),
            KettleCommand(
                name: "schtime",
                description: "Schedule time (H:M)",
                buildCommand: { _, val in "setsettings schtime \(val as? String ?? "7:0")" },
                control: .textField(placeholder: "7:30")
            ),
            KettleCommand(
                name: "clockmode",
                description: "Clock display mode",
                buildCommand: { _, _ in "setsetting clockmode 0" },
                control: .picker(options: ["0 (off)", "1 (digital)", "2 (analog)"])
            ),
            KettleCommand(
                name: "units",
                description: "Temperature units",
                buildCommand: { _, val in
                    (val as? String ?? "").contains("C") ? "setunitsc" : "setunitsf"
                },
                control: .picker(options: ["°C", "°F"])
            ),
        ]),

        KettleCommandGroup(title: "CLOCK", commands: [
            KettleCommand(name: "setdigital", description: "Set clock to digital", buildCommand: { _, _ in "setdigital" }, control: nil),
            KettleCommand(name: "setanalog", description: "Set clock to analog", buildCommand: { _, _ in "setanalog" }, control: nil),
            KettleCommand(name: "prtclock", description: "Print current clock", buildCommand: { _, _ in "prtclock" }, control: nil),
        ]),

        KettleCommandGroup(title: "DIAGNOSTICS", commands: [
            KettleCommand(name: "state", description: "Current kettle state", buildCommand: { _, _ in "state" }, control: nil),
            KettleCommand(name: "prtsettings", description: "All stored settings", buildCommand: { _, _ in "prtsettings" }, control: nil),
            KettleCommand(name: "prtsaved", description: "Saved state + screen", buildCommand: { _, _ in "prtsaved" }, control: nil),
            KettleCommand(name: "pwmprt", description: "PID controller state", buildCommand: { _, _ in "pwmprt" }, control: nil),
            KettleCommand(name: "heapprt", description: "Heap memory info", buildCommand: { _, _ in "heapprt" }, control: nil),
            KettleCommand(name: "lvglinfo", description: "LVGL graphics memory", buildCommand: { _, _ in "lvglinfo" }, control: nil),
            KettleCommand(name: "wifiprt", description: "WiFi config and status", buildCommand: { _, _ in "wifiprt" }, control: nil),
            KettleCommand(name: "fwinfo", description: "Firmware / OTA info", buildCommand: { _, _ in "fwinfo" }, control: nil),
            KettleCommand(name: "logprt", description: "Internal log buffer", buildCommand: { _, _ in "logprt" }, control: nil),
            KettleCommand(name: "bc", description: "Button click counter", buildCommand: { _, _ in "bc" }, control: nil),
            KettleCommand(name: "temp", description: "Temp stats (arm with tstprd first)", buildCommand: { _, _ in "temp" }, control: nil),
            KettleCommand(
                name: "tstprd",
                description: "Arm temp sampler (ms interval)",
                buildCommand: { _, val in "tstprd \(val as? Int ?? 1000)" },
                control: .stepper(min: 100, max: 5000, step: 100, unit: "ms")
            ),
        ]),

        KettleCommandGroup(title: "UI KEYS", commands: [
            KettleCommand(name: "1", description: "Menu button press", buildCommand: { _, _ in "1" }, control: nil),
            KettleCommand(name: "2", description: "Dial click / select", buildCommand: { _, _ in "2" }, control: nil),
            KettleCommand(name: "q", description: "Dial CCW (left)", buildCommand: { _, _ in "q" }, control: nil),
            KettleCommand(name: "w", description: "Dial CW (right)", buildCommand: { _, _ in "w" }, control: nil),
            KettleCommand(name: "1d", description: "Hold menu button down", buildCommand: { _, _ in "1d" }, control: nil),
            KettleCommand(name: "1u", description: "Release menu button", buildCommand: { _, _ in "1u" }, control: nil),
            KettleCommand(name: "2d", description: "Hold dial button down", buildCommand: { _, _ in "2d" }, control: nil),
            KettleCommand(name: "2u", description: "Release dial button", buildCommand: { _, _ in "2u" }, control: nil),
        ]),

        KettleCommandGroup(title: "BLE", commands: [
            KettleCommand(name: "bleen", description: "Enable BLE", buildCommand: { _, _ in "bleen" }, control: nil),
            KettleCommand(name: "bledis", description: "Disable BLE", buildCommand: { _, _ in "bledis" }, control: nil),
        ]),

        KettleCommandGroup(title: "BUZZER", commands: [
            KettleCommand(
                name: "buz",
                description: "Trigger buzzer",
                buildCommand: { _, val in "buz \(val as? Int ?? 1000) 4000 500" },
                control: .stepper(min: 100, max: 4000, step: 100, unit: "Hz")
            ),
            KettleCommand(name: "buz sos", description: "SOS pattern", buildCommand: { _, _ in "buz sos" }, control: nil),
        ]),

        KettleCommandGroup(title: "DIRECT GPIO ⚠️", commands: [
            KettleCommand(name: "heaton", description: "HEAT GPIO high — bypasses safety", buildCommand: { _, _ in "heaton" }, control: nil),
            KettleCommand(name: "heatoff", description: "HEAT GPIO low", buildCommand: { _, _ in "heatoff" }, control: nil),
            KettleCommand(name: "warmon", description: "WARM GPIO high", buildCommand: { _, _ in "warmon" }, control: nil),
            KettleCommand(name: "warmoff", description: "WARM GPIO low", buildCommand: { _, _ in "warmoff" }, control: nil),
            KettleCommand(
                name: "warmduty",
                description: "Keep-warm PWM duty %",
                buildCommand: { _, val in "warmduty \(val as? Int ?? 0)" },
                control: .stepper(min: 0, max: 100, step: 5, unit: "%")
            ),
        ]),
    ]
}
