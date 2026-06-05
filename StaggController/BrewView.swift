import SwiftUI

struct BrewView: View {
    @EnvironmentObject var store: KettleStore

    private var tempColor: Color {
        guard let t = store.state.tempr else { return .secondary }
        switch t {
        case ..<50:  return .blue
        case ..<70:  return Color(red: 0.3, green: 0.76, blue: 0.69)
        case ..<85:  return .orange
        case ..<95:  return Color(red: 0.91, green: 0.38, blue: 0.19)
        default:     return .red
        }
    }

    private var modeLabel: String {
        let m = store.state.mode.uppercased()
        if m.contains("STARTUP") { return "Starting…" }
        if m.contains("HEAT")    { return "Heating" }
        if m.contains("HOLD")    { return "Holding" }
        return "Off"
    }

    private var modeColor: Color {
        let m = store.state.mode.uppercased()
        if m.contains("HEAT") || m.contains("STARTUP") { return .orange }
        if m.contains("HOLD") { return .blue }
        return .secondary
    }

    var body: some View {
        VStack(spacing: 0) {

            // ── Status bar ──────────────────────────────────────────────
            HStack {
                Circle()
                    .fill(store.connected ? .green : .red)
                    .frame(width: 8, height: 8)
                Text(store.connected ? "Live" : "Disconnected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(store.state.clock)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if !store.lastCommand.isEmpty {
                    Text("→ \(store.lastCommand)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(spacing: 20) {

                    // ── Temperature display ─────────────────────────────
                    GroupBox {
                        VStack(spacing: 4) {
                            HStack(alignment: .lastTextBaseline, spacing: 4) {
                                Text(store.state.tempr.map { String(format: "%.1f", $0) } ?? "--.-")
                                    .font(.system(size: 64, weight: .light, design: .monospaced))
                                    .foregroundStyle(tempColor)
                                Text("°C")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                                    .offset(y: -8)
                            }

                            Text(modeLabel)
                                .font(.headline)
                                .foregroundStyle(modeColor)

                            if let target = store.state.temprT {
                                Text("target \(Int(target))°C")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            // Progress bar
                            if let t = store.state.tempr, let tT = store.state.temprT {
                                let pct = min(1.0, max(0.0, (t - 20) / (tT - 20)))
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(Color.secondary.opacity(0.2))
                                            .frame(height: 4)
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(tempColor)
                                            .frame(width: geo.size.width * pct, height: 4)
                                    }
                                }
                                .frame(height: 4)
                                .padding(.top, 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }

                    // ── Target temperature ──────────────────────────────
                    GroupBox("Target Temperature") {
                        VStack(spacing: 12) {
                            HStack(spacing: 8) {
                                Button("-5") { store.setTemp(max(40, (store.state.temprT ?? 95) - 5)) }
                                    .buttonStyle(.bordered)
                                Button("-1") { store.setTemp(max(40, (store.state.temprT ?? 95) - 1)) }
                                    .buttonStyle(.bordered)

                                Text(store.state.temprT.map { "\(Int($0))°C" } ?? "--°C")
                                    .font(.title2.monospacedDigit())
                                    .frame(minWidth: 72)

                                Button("+1") { store.setTemp(min(100, (store.state.temprT ?? 95) + 1)) }
                                    .buttonStyle(.bordered)
                                Button("+5") { store.setTemp(min(100, (store.state.temprT ?? 95) + 5)) }
                                    .buttonStyle(.bordered)
                            }

                            // Presets
                            HStack(spacing: 6) {
                                ForEach([80, 85, 90, 93, 95, 100], id: \.self) { temp in
                                    Button("\(temp)°") {
                                        store.setTemp(Double(temp))
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(Int(store.state.temprT ?? 0) == temp ? .accentColor : nil)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }

                    // ── Mode controls ───────────────────────────────────
                    GroupBox("Mode") {
                        HStack(spacing: 12) {
                            Button {
                                store.heat()
                            } label: {
                                Label("Heat", systemImage: "flame")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(store.state.isHeating ? .orange : nil)
                            .controlSize(.large)

                            Button {
                                store.hold()
                            } label: {
                                Label("Hold", systemImage: "pause.circle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(store.state.isHolding ? .blue : nil)
                            .controlSize(.large)

                            Button {
                                store.turnOff()
                            } label: {
                                Label("Off", systemImage: "power")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(store.state.isOff ? .red : nil)
                            .controlSize(.large)
                        }
                        .padding(.vertical, 4)
                    }

                    // ── Hold duration ───────────────────────────────────
                    GroupBox("Hold Duration") {
                        HStack(spacing: 8) {
                            Button("-5m") { store.setHold(max(1, store.settings.hold - 5)) }
                                .buttonStyle(.bordered)
                            Button("-1m") { store.setHold(max(1, store.settings.hold - 1)) }
                                .buttonStyle(.bordered)

                            Text("\(store.settings.hold) min")
                                .font(.title3.monospacedDigit())
                                .frame(minWidth: 72)

                            Button("+1m") { store.setHold(min(120, store.settings.hold + 1)) }
                                .buttonStyle(.bordered)
                            Button("+5m") { store.setHold(min(120, store.settings.hold + 5)) }
                                .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }

                    // ── Flags ───────────────────────────────────────────
                    GroupBox("State Flags") {
                        HStack(spacing: 16) {
                            FlagView(label: "Hold",    active: store.state.ho)
                            FlagView(label: "Wind-down", active: store.state.wd)
                            FlagView(label: "Boil done", active: store.state.bf)
                            FlagView(label: "Timer",   active: store.state.tr)
                            FlagView(label: "Boiling", active: store.state.ipb)
                            FlagView(label: "BLE",     active: store.state.bleConn)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }

                    if let err = store.error {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding()
            }
        }
    }
}

struct FlagView: View {
    let label: String
    let active: Bool

    var body: some View {
        VStack(spacing: 3) {
            Circle()
                .fill(active ? Color.green : Color.secondary.opacity(0.3))
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
