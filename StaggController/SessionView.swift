import SwiftUI
import Charts

struct SessionView: View {
    @EnvironmentObject var store: KettleStore
    @EnvironmentObject var logger: SessionLogger
    @State private var selectedSession: BrewSession? = nil
    @State private var showPID = false
    @State private var exportText: String? = nil
    @State private var showExport = false
    @State private var refreshTick: Int = 0
    let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    // Directly observed live data — forces view update when readings change
    var liveReadings: [TempReading] { logger.currentSession?.readings ?? [] }
    var liveReadingCount: Int { liveReadings.count }

    var displaySession: BrewSession? {
        // Reading liveReadingCount here forces SwiftUI to re-evaluate
        // this property whenever readings change
        _ = liveReadingCount
        return selectedSession ?? logger.currentSession ?? logger.sessions.first
    }

    var viewKey: String {
        "\(displaySession?.id.uuidString ?? "none")-\(liveReadingCount)-\(showPID)"
    }

    var body: some View {
        HSplitView {
            // ── Session list ──────────────────────────────────────────
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Sessions")
                        .font(.headline)
                    Spacer()
                    if !logger.sessions.isEmpty {
                        Button("Clear") { logger.clearSessions() }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                if logger.isLogging, let session = logger.currentSession {
                    SessionRow(session: session, isLive: true, isSelected: selectedSession == nil)
                        .onTapGesture { selectedSession = nil }
                }

                if logger.sessions.isEmpty && !logger.isLogging {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.largeTitle)
                            .foregroundStyle(.tertiary)
                        Text("No sessions yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Start heating to begin logging")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                List(logger.sessions, selection: $selectedSession) { session in
                    SessionRow(session: session, isLive: false,
                               isSelected: selectedSession?.id == session.id)
                        .tag(session)
                }
                .listStyle(.sidebar)
            }
            .frame(minWidth: 160, maxWidth: 200)

            // ── Chart area ───────────────────────────────────────────
            VStack(spacing: 0) {
                if let session = displaySession {
                    // Header
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                if logger.isLogging && selectedSession == nil {
                                    Circle()
                                        .fill(.red)
                                        .frame(width: 8, height: 8)
                                        .opacity(0.8)
                                }
                                Text(session.label)
                                    .font(.headline)
                            }
                            HStack(spacing: 12) {
                                statBadge("target", "\(Int(session.targetTemp))°C")
                                statBadge("peak", String(format: "%.1f°C", session.peakTemp))
                                if let t = session.timeToTarget {
                                    statBadge("to target", formatDuration(t))
                                }
                                if session.maxOvershoot > 0.3 {
                                    statBadge("overshoot", String(format: "+%.1f°C", session.maxOvershoot))
                                }
                                statBadge("duration", formatDuration(session.duration))
                            }
                        }
                        Spacer()

                        if logger.isLogging && selectedSession == nil {
                            Text("\(liveReadingCount) pts")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Toggle("PID", isOn: $showPID)
                            .toggleStyle(.button)
                            .controlSize(.small)

                        Button {
                            exportText = logger.exportCSV(session: session)
                            showExport = true
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.bar)

                    Divider()

                    // Chart — temp with optional PID overlay
                    ScrollView(.horizontal, showsIndicators: false) {
                        TempChart(session: session, showPID: showPID)
                            .frame(width: max(500, Double(session.readings.count) * 4), height: 300)
                            .padding()
                    }

                    Divider()

                    // Reading table (last 10)
                    ReadingsTable(session: session, tick: refreshTick)
                        .frame(maxHeight: 160)

                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "thermometer.medium")
                            .font(.system(size: 48))
                            .foregroundStyle(.tertiary)
                        Text("No session selected")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .sheet(isPresented: $showExport) {
            if let csv = exportText {
                ExportSheet(csv: csv)
            }
        }
        .onReceive(refreshTimer) { _ in
            refreshTick += 1
        }
    }

    @ViewBuilder
    private func statBadge(_ label: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.quaternary)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        let m = Int(t) / 60
        let s = Int(t) % 60
        return m > 0 ? "\(m)m \(s)s" : "\(s)s"
    }
}


// MARK: - Chart helper

struct ChartPoint: Identifiable {
    let id = UUID()
    let elapsed: Double
    let value: Double
    let series: String
}

// MARK: - Temp chart

struct TempChart: View {
    let session: BrewSession
    let showPID: Bool

    var body: some View {
        // Build flat tagged series for clean multi-line chart
        let tempPoints    = session.readings.map { ChartPoint(elapsed: $0.elapsed, value: $0.tempr, series: "Temp") }
        let outputPoints  = showPID ? session.readings.compactMap { r -> ChartPoint? in
            guard let v = r.pidOutput else { return nil }
            return ChartPoint(elapsed: r.elapsed, value: scaledPID(v), series: "Output")
        } : []
        let errorPoints   = showPID ? session.readings.compactMap { r -> ChartPoint? in
            guard let v = r.pidError else { return nil }
            return ChartPoint(elapsed: r.elapsed, value: scaledPID(v * 8), series: "Error")
        } : []
        let integralPoints = showPID ? session.readings.compactMap { r -> ChartPoint? in
            guard let v = r.pidIntegral else { return nil }
            return ChartPoint(elapsed: r.elapsed, value: scaledPID(v * 8), series: "Integral")
        } : []

        let allPoints = tempPoints + outputPoints + errorPoints + integralPoints

        Chart {
            // Target line
            if !session.readings.isEmpty {
                RuleMark(y: .value("Target", session.targetTemp))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(.orange.opacity(0.5))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("\(Int(session.targetTemp))°C")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
            }

            ForEach(allPoints) { pt in
                LineMark(
                    x: .value("Time", pt.elapsed),
                    y: .value("°C", pt.value)
                )
                .foregroundStyle(by: .value("Series", pt.series))
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(
                    lineWidth: pt.series == "Temp" ? 2 : 1.5,
                    dash: pt.series == "Integral" ? [4, 2] : []
                ))
            }

            // Mode change markers
            ForEach(modeChanges, id: \.elapsed) { r in
                RuleMark(x: .value("Time", r.elapsed))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .annotation(position: .top) {
                        Text(shortMode(r.mode))
                            .font(.system(size: 8))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .chartXAxisLabel("elapsed (seconds)")
        .chartYAxisLabel("°C")
        .chartYScale(domain: yDomain)
        .chartForegroundStyleScale([
            "Temp":     Color.red,
            "Output":   Color.blue,
            "Error":    Color.green,
            "Integral": Color.purple,
        ])
        .chartLegend(position: .topLeading)
    }

    private var yDomain: ClosedRange<Double> {
        let temps = session.readings.map { $0.tempr }
        let minT = (temps.min() ?? 20) - 5
        let maxT = max(session.targetTemp + 5, (temps.max() ?? 100) + 5)
        return minT...maxT
    }

    private func scaledPID(_ value: Double) -> Double {
        let outputs = session.readings.compactMap { $0.pidOutput }
        let minOut = outputs.min() ?? -10
        let maxOut = outputs.max() ?? 110
        let outRange = max(1, maxOut - minOut)
        let temps = session.readings.map { $0.tempr }
        let minT = (temps.min() ?? 20)
        let maxT = session.targetTemp + 5
        let tempRange = maxT - minT
        let normalised = (value - minOut) / outRange
        return minT + normalised * tempRange
    }

    private var modeChanges: [TempReading] {
        var result: [TempReading] = []
        var lastMode = ""
        for r in session.readings {
            let base = r.mode.components(separatedBy: "+").first ?? r.mode
            if base != lastMode {
                result.append(r)
                lastMode = base
            }
        }
        return result
    }

    private func shortMode(_ mode: String) -> String {
        let m = mode.uppercased()
        if m.contains("HEAT") { return "▲" }
        if m.contains("HOLD") { return "◈" }
        if m.contains("STARTUP") { return "↑" }
        return "○"
    }


}


// MARK: - PID chart

struct PIDChart: View {
    let session: BrewSession

    var body: some View {
        Chart {
            // Zero line
            RuleMark(y: .value("Zero", 0))
                .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                .foregroundStyle(.secondary.opacity(0.3))

            // PID output — blue
            ForEach(session.readings.filter { $0.pidOutput != nil }) { r in
                LineMark(
                    x: .value("Time", r.elapsed),
                    y: .value("Output", r.pidOutput ?? 0)
                )
                .foregroundStyle(.blue)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.catmullRom)
            }

            // PID error — green
            ForEach(session.readings.filter { $0.pidError != nil }) { r in
                LineMark(
                    x: .value("Time", r.elapsed),
                    y: .value("Error", r.pidError ?? 0)
                )
                .foregroundStyle(.green)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.catmullRom)
            }

            // PID integral — purple
            ForEach(session.readings.filter { $0.pidIntegral != nil }) { r in
                LineMark(
                    x: .value("Time", r.elapsed),
                    y: .value("Integral", r.pidIntegral ?? 0)
                )
                .foregroundStyle(.purple)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 2]))
                .interpolationMethod(.catmullRom)
            }
        }
        .chartForegroundStyleScale([
            "Output":   Color.blue,
            "Error":    Color.green,
            "Integral": Color.purple,
        ])
        .chartYAxisLabel("PID")
        .chartXAxis(.hidden)
        .chartLegend(position: .topLeading)
    }
}

// MARK: - Readings table

struct ReadingsTable: View {
    let session: BrewSession
    let tick: Int

    private var recent: [TempReading] {
        Array(session.readings.suffix(30).reversed())
    }

    private let cols = ["elapsed", "temp", "target", "mode", "PID out", "PID err"]

    var body: some View {
        VStack(spacing: 0) {
            // Header row
            HStack(spacing: 0) {
                ForEach(cols, id: \.self) { h in
                    Text(h)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Scrollable data rows
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 0) {
                    ForEach(recent) { r in
                        HStack(spacing: 0) {
                            Text(String(format: "%.0fs", r.elapsed))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                            Text(String(format: "%.1f°C", r.tempr))
                                .foregroundStyle(r.tempr >= r.temprT - 0.5 ? Color.green : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                            Text(String(format: "%.0f°C", r.temprT))
                                .foregroundStyle(.orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                            Text(r.mode.components(separatedBy: "+").first ?? r.mode)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                            Text(r.pidOutput.map { String(format: "%.0f", $0) } ?? "—")
                                .foregroundStyle(.blue)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                            Text(r.pidError.map { String(format: "%.2f", $0) } ?? "—")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                        }
                        .font(.caption.monospacedDigit())
                        .padding(.vertical, 3)
                        Divider()
                    }
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .padding(.horizontal)
        .padding(.bottom, 8)
    }
}

// MARK: - Session row

struct SessionRow: View {
    let session: BrewSession
    let isLive: Bool
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                if isLive {
                    Circle().fill(.red).frame(width: 6, height: 6)
                }
                Text(session.label)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Text(String(format: "%.0f°C", session.targetTemp))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.orange)
                Text("\(session.readings.count) pts")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Export sheet

struct ExportSheet: View {
    let csv: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Text("Export Session Data")
                .font(.headline)
            ScrollView {
                Text(csv)
                    .font(.system(size: 10, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(.quaternary)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .frame(maxHeight: 200)

            HStack {
                Button("Copy to Clipboard") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(csv, forType: .string)
                }
                .buttonStyle(.bordered)

                Button("Save as CSV") {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = "stagg-session.csv"
                    panel.allowedContentTypes = [.commaSeparatedText]
                    if panel.runModal() == .OK, let url = panel.url {
                        try? csv.write(to: url, atomically: true, encoding: .utf8)
                    }
                }
                .buttonStyle(.borderedProminent)

                Button("Done") { dismiss() }
                    .buttonStyle(.bordered)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}
