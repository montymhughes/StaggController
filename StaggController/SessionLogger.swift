import Foundation
import SwiftUI

// MARK: - Data models

struct TempReading: Identifiable, Hashable, Codable {
    var id = UUID()
    static func == (lhs: TempReading, rhs: TempReading) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    let timestamp: Date
    let elapsed: Double      // seconds since session start
    let tempr: Double        // current temp
    let temprT: Double       // target temp
    let mode: String
    var pidError: Double?
    var pidIntegral: Double?
    var pidOutput: Double?
    var boilPoint: Double?
}

struct BrewSession: Identifiable, Hashable, Codable {
    var id = UUID()
    let startedAt: Date
    var endedAt: Date?
    var targetTemp: Double
    var readings: [TempReading] = []
    var label: String

    static func == (lhs: BrewSession, rhs: BrewSession) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var duration: TimeInterval {
        (endedAt ?? Date()).timeIntervalSince(startedAt)
    }

    var peakTemp: Double {
        readings.compactMap { $0.tempr }.max() ?? 0
    }

    var timeToTarget: TimeInterval? {
        guard let first = readings.first else { return nil }
        for r in readings {
            if r.tempr >= targetTemp - 0.5 {
                return r.timestamp.timeIntervalSince(first.timestamp)
            }
        }
        return nil
    }

    var maxOvershoot: Double {
        readings.compactMap { $0.tempr }.max().map { max(0, $0 - targetTemp) } ?? 0
    }
}

// MARK: - Session logger

@MainActor
class SessionLogger: ObservableObject {
    @Published var currentSession: BrewSession?
    @Published var sessions: [BrewSession] = [] {
        didSet { saveSessions() }
    }
    @Published var isLogging = false

    private var sessionStartMode: String = "S_Off"
    private var offCount: Int = 0

    private var sessionsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("stagg-sessions.json")
    }

    init() {
        loadSessions()
    }

    private func loadSessions() {
        guard let data = try? Data(contentsOf: sessionsURL),
              let loaded = try? JSONDecoder().decode([BrewSession].self, from: data)
        else { return }
        sessions = loaded
    }

    private func saveSessions() {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        try? data.write(to: sessionsURL, options: .atomic)
    }

    func incrementOffCount() {
        offCount += 1
        if offCount >= 5 { // ~15 seconds of sustained off state
            endSession()
        }
    }

    func resetOffCount() {
        offCount = 0
    }

    func startSession(targetTemp: Double) {
        let label = "Brew \(sessions.count + 1) — \(Int(targetTemp))°C"
        currentSession = BrewSession(
            startedAt: Date(),
            targetTemp: targetTemp,
            label: label
        )
        isLogging = true
    }

    func endSession() {
        guard var session = currentSession else { return }
        session.endedAt = Date()
        sessions.insert(session, at: 0)
        // Keep last 50 sessions
        if sessions.count > 50 { sessions = Array(sessions.prefix(50)) }
        currentSession = nil
        isLogging = false
        saveSessions()
    }

    func addReading(state: KettleState, pidData: PIDData?) {
        guard isLogging, var session = currentSession else { return }
        let elapsed = Date().timeIntervalSince(session.startedAt)
        let reading = TempReading(
            timestamp: Date(),
            elapsed: elapsed,
            tempr: state.tempr ?? 0,
            temprT: state.temprT ?? session.targetTemp,
            mode: state.mode,
            pidError: pidData?.error,
            pidIntegral: pidData?.integral,
            pidOutput: pidData?.output,
            boilPoint: pidData?.boilPoint
        )
        session.readings.append(reading)
        currentSession = session
    }

    func clearSessions() {
        sessions = []
        try? FileManager.default.removeItem(at: sessionsURL)
    }

    func exportCSV(session: BrewSession) -> String {
        var csv = "elapsed_s,temp_c,target_c,mode,pid_error,pid_integral,pid_output,boil_point\n"
        for r in session.readings {
            csv += String(format: "%.1f,%.2f,%.1f,%@,%.2f,%.2f,%.1f,%.1f\n",
                r.elapsed, r.tempr, r.temprT, r.mode,
                r.pidError ?? 0, r.pidIntegral ?? 0,
                r.pidOutput ?? 0, r.boilPoint ?? 0)
        }
        return csv
    }
}

struct PIDData: Codable {
    var error: Double
    var integral: Double
    var output: Double
    var boilPoint: Double
}
