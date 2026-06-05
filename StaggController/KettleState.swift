import Foundation
import Combine

// MARK: - State models

struct KettleState {
    var tempr: Double?
    var temprT: Double?
    var temprB: Double?
    var mode: String = "S_Off"
    var clock: String = "--:--"
    var bleConn: Bool = false
    var ho: Bool = false
    var wd: Bool = false
    var bf: Bool = false
    var tr: Bool = false
    var ipb: Bool = false

    var baseMode: String { mode.components(separatedBy: "+").first ?? mode }
    var isHeating: Bool  { mode.uppercased().contains("HEAT") }
    var isHolding: Bool  { mode.uppercased().contains("HOLD") }
    var isOff: Bool      { baseMode == "S_Off" }
    var isStarting: Bool { mode.uppercased().contains("STARTUP") }
}

struct KettleSettings {
    var settemprC: Double = 95.0
    var hold: Int = 30
    var chime: Int = 5
    var boil: Bool = false
    var guide: Bool = false
    var altitude: Int = 0
    var schedon: Bool = false
    var schtime: String = "0:0"
    var schtemprC: Double? = nil
    var repeatSched: Bool = false
    var clockmode: Int = 1
    var language: Int = 0
    var bledis: Bool = false
    var units: Int = 1
}

struct ScreenState {
    var scrname: String = "wnd"
    var value: String = "0"
    var mode: String = "S_Off"
}

// MARK: - Store

@MainActor
final class KettleStore: ObservableObject {
    @Published var state     = KettleState()
    @Published var settings  = KettleSettings()
    @Published var screen    = ScreenState()
    @Published var connected = false
    @Published var error: String? = nil
    @Published var lastCommand = ""
    @Published var kettleIP: String {
        didSet {
            UserDefaults.standard.set(kettleIP, forKey: "kettleIP")
            reconnect()
        }
    }

    var logger: SessionLogger?
    private(set) var client: KettleClient
    private var pollTask: Task<Void, Never>?
    private var screenPollTask: Task<Void, Never>?
    private var lastLoggedMode: String = "S_Off"

    init() {
        let saved = UserDefaults.standard.string(forKey: "kettleIP") ?? "192.168.1.112"
        self.kettleIP = saved
        self.client = KettleClient(ip: saved)
        startPolling()
    }

    func reconnect() {
        client = KettleClient(ip: kettleIP)
        startPolling()
    }

    func startPolling() {
        pollTask?.cancel()
        screenPollTask?.cancel()

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                if let self = self {
                    await self.refresh()
                }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }

        screenPollTask = Task { [weak self] in
            while !Task.isCancelled {
                if let self = self {
                    await self.refreshScreen()
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func refresh() async {
        do {
            let s = try await client.fetchState()
            self.state = s
            self.connected = true
            self.error = nil
            await updateLogger(state: s)
        } catch {
            self.connected = false
            self.error = error.localizedDescription
        }
    }

    private func updateLogger(state: KettleState) async {
        guard let logger else { return }
        let wasInactive = lastLoggedMode == "S_Off" || lastLoggedMode == ""
        let isActive    = state.isHeating || state.isHolding || state.isStarting

        // Start new session when heating begins
        if isActive && wasInactive && !logger.isLogging {
            logger.startSession(targetTemp: state.temprT ?? 95)
        }

        // Log reading if session active
        if logger.isLogging {
            let pid = try? await client.fetchPID()
            logger.addReading(state: state, pidData: pid)
        }

        // Only end session after a sustained off state (10+ readings)
        if state.isOff && logger.isLogging {
            logger.incrementOffCount()
        } else if !state.isOff {
            logger.resetOffCount()
        }

        lastLoggedMode = state.baseMode
    }

    func refreshScreen() async {
        do {
            let s = try await client.fetchScreen()
            self.screen = s
        } catch {}
    }

    func loadSettings() async {
        do {
            let s = try await client.fetchSettings()
            self.settings = s
        } catch {}
    }

    // MARK: - Command helper

    func send(_ label: String, _ action: @escaping () async throws -> Void) {
        lastCommand = label
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await action()
                await self.refresh()
                await self.loadSettings()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    // MARK: - Commands

    func heat()    { send("heat")  { try await self.client.setMode("S_Heat") } }
    func hold()    { send("hold")  { try await self.client.setMode("S_Hold") } }
    func turnOff() { send("off")   { try await self.client.setMode("S_Off")  } }

    func setTemp(_ c: Double) {
        send("temp \(Int(c))°C") { try await self.client.setTemperature(c) }
    }

    func setHold(_ minutes: Int) {
        send("hold \(minutes)m") { try await self.client.raw("setsetting hold \(minutes)") }
    }

    func setChime(_ v: Int) {
        send("chime \(v)") { try await self.client.raw("setsetting chime \(v)") }
    }

    func setBoil(_ on: Bool) {
        send("boil \(on ? "on":"off")") {
            try await self.client.raw("setsetting boil \(on ? 1 : 0)")
        }
    }

    func setGuide(_ on: Bool) {
        send("guide \(on ? "on":"off")") {
            try await self.client.raw("setsetting guide \(on ? 1 : 0)")
        }
    }

    func setUnits(_ celsius: Bool) {
        send("units \(celsius ? "°C":"°F")") {
            try await self.client.raw(celsius ? "setunitsc" : "setunitsf")
        }
    }

    func setClockMode(_ mode: Int) {
        let cmd: String
        switch mode {
        case 1:  cmd = "setdigital"
        case 2:  cmd = "setanalog"
        default: cmd = "setsetting clockmode 0"
        }
        send("clock \(mode)") { try await self.client.raw(cmd) }
    }

    func setAltitude(_ feet: Int) {
        send("altitude \(feet)ft") {
            try await self.client.raw("setsetting altitude \(feet)")
        }
    }

    func setSchedule(on: Bool, time: String, tempC: Double, repeat rep: Bool) {
        send("schedule") {
            let tempF = Int(tempC * 9 / 5 + 32)
            try await self.client.raw("setsetting schedon \(on ? 1 : 0)")
            try await self.client.raw("setsettings schtime \(time)")
            try await self.client.raw("setsetting schtempr \(tempF)")
            try await self.client.raw("setsetting Repeat_sched \(rep ? 1 : 0)")
        }
    }

    func syncClock() {
        send("sync clock") {
            let now = Date()
            let cal = Calendar.current
            let h = cal.component(.hour,   from: now)
            let m = cal.component(.minute, from: now)
            let s = cal.component(.second, from: now)
            try await self.client.raw("setclock \(h) \(m) \(s)")
        }
    }

    func buzz() {
        send("buzz") { try await self.client.rawPlus("buz 1000 4000 500") }
    }

    func sendKey(_ key: String) {
        send("key:\(key)") { try await self.client.raw(key) }
    }
}
