import Foundation

enum KettleError: LocalizedError {
    case badURL
    case httpError(Int)
    case parseError(String)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .badURL:              return "Bad URL"
        case .httpError(let c):    return "HTTP \(c)"
        case .parseError(let m):   return "Parse error: \(m)"
        case .networkError(let e): return e.localizedDescription
        }
    }
}

class KettleClient {
    let ip: String
    private let session: URLSession
    private let requestQueue = AsyncQueue()

    init(ip: String) {
        self.ip = ip
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 5
        config.httpMaximumConnectionsPerHost = 1
        self.session = URLSession(configuration: config)
    }

    // MARK: - Raw CLI

    @discardableResult
    func raw(_ cmd: String) async throws -> String {
        try await requestQueue.enqueue {
            try await self._raw(cmd)
        }
    }

    /// Send command using + for spaces instead of %20 — needed for multi-arg commands like buz
    @discardableResult
    func rawPlus(_ cmd: String) async throws -> String {
        try await requestQueue.enqueue {
            let encoded = cmd.replacingOccurrences(of: " ", with: "+")
            guard let url = URL(string: "http://\(self.ip)/cli?cmd=\(encoded)") else {
                throw KettleError.badURL
            }
            do {
                let (data, resp) = try await self.session.data(from: url)
                let body = String(data: data, encoding: .utf8) ?? ""
                if let http = resp as? HTTPURLResponse {
                    if http.statusCode != 200 { throw KettleError.httpError(http.statusCode) }
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
                return body
            } catch let e as KettleError { throw e }
            catch { throw KettleError.networkError(error) }
        }
    }

    private func _raw(_ cmd: String) async throws -> String {
        // Use + for spaces — kettle parser handles + but not %20 for multi-arg commands
        let encoded = cmd.replacingOccurrences(of: " ", with: "+")
        guard let url = URL(string: "http://\(ip)/cli?cmd=\(encoded)") else {
            throw KettleError.badURL
        }

        do {
            let (data, resp) = try await session.data(from: url)
            let body = String(data: data, encoding: .utf8) ?? ""
            if let http = resp as? HTTPURLResponse {
                if http.statusCode != 200 {
                    throw KettleError.httpError(http.statusCode)
                }
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
            return body
        } catch let e as KettleError {
            throw e
        } catch {
            throw KettleError.networkError(error)
        }
    }

    // MARK: - Parsing helpers

    private func find(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = re.firstMatch(in: text, range: range) else { return nil }
        guard let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    private func findDouble(_ pattern: String, in text: String) -> Double? {
        guard let s = find(pattern, in: text) else { return nil }
        return Double(s)
    }

    private func findInt(_ pattern: String, in text: String) -> Int? {
        guard let s = find(pattern, in: text) else { return nil }
        return Int(s)
    }

    // MARK: - Fetch state

    func fetchState() async throws -> KettleState {
        let raw = try await self.raw("state")
        var s = KettleState()
        s.tempr   = findDouble(#"tempr=([\d.]+)"#,  in: raw)
        s.temprT  = findDouble(#"temprT=([\d.]+)"#, in: raw)
        s.temprB  = findDouble(#"temprB=([\d.]+)"#, in: raw)
        s.mode    = find(#"mode=(\S+)"#, in: raw) ?? "S_Off"
        s.clock   = find(#"clock=(\S+)"#, in: raw) ?? "--:--"
        s.bleConn = (findInt(#"ble conn=(\d+)"#, in: raw) ?? 0) == 1
        s.ho      = (findInt(#"ketl=.*?ho (\d+)"#, in: raw) ?? 0) == 1
        s.wd      = (findInt(#"ketl=.*?wd (\d+)"#, in: raw) ?? 0) == 1
        s.bf      = (findInt(#"ketl=.*?bf (\d+)"#, in: raw) ?? 0) == 1
        s.tr      = (findInt(#"ketl=.*?tr (\d+)"#, in: raw) ?? 0) == 1
        s.ipb     = (findInt(#"ketl=.*?ipb (\d+)"#, in: raw) ?? 0) == 1
        return s
    }

    // MARK: - Fetch settings

    func fetchSettings() async throws -> KettleSettings {
        let raw = try await self.raw("prtsettings")
        var s = KettleSettings()
        s.settemprC   = findDouble(#"settempr=\d+ F \(([\d.]+) C"#,   in: raw) ?? 95.0
        s.hold        = findInt(#"hold=(\d+)"#,                         in: raw) ?? 30
        s.chime       = findInt(#"chime=(\d+)"#,                        in: raw) ?? 5
        s.boil        = (findInt(#"boil=(\d+)"#,                        in: raw) ?? 0) == 1
        s.guide       = (findInt(#"guide=(\d+)"#,                       in: raw) ?? 0) == 1
        s.altitude    = findInt(#"altitude=(\d+)"#,                     in: raw) ?? 0
        s.schedon     = (findInt(#"schedon=(\d+)"#,                     in: raw) ?? 0) == 1
        s.schtime     = find(#"schtime=(\S+)"#,                         in: raw) ?? "0:0"
        s.repeatSched = (findInt(#"Repeat_sched=(\d+)"#,                in: raw) ?? 0) == 1
        s.clockmode   = findInt(#"clockmode=(\d+)"#,                    in: raw) ?? 1
        s.language    = findInt(#"language=(\d+)"#,                     in: raw) ?? 0
        s.bledis      = (findInt(#"bledis=(\d+)"#,                      in: raw) ?? 0) == 1
        s.units       = findInt(#"units=(\d+)"#,                        in: raw) ?? 1

        // Schedule temp — sentinel check (-17.8°C = uninitialised)
        if let c = findDouble(#"schtempr=\d+ F \((-?[\d.]+) C"#, in: raw), c > -10 {
            s.schtemprC = c
        }
        return s
    }

    // MARK: - Commands

    func setMode(_ mode: String) async throws {
        try await raw("ss \(mode)")
    }

    func setTemperature(_ celsius: Double) async throws {
        let fahrenheit = celsius * 9.0 / 5.0 + 32.0
        try await raw(String(format: "setsettingd settempr %.1f", fahrenheit))
    }

    func fetchPID() async throws -> PIDData? {
        let raw = try await self.raw("pwmprt")
        // Format: PID cnt N err F int F out N tempr F C setp F boil F C
        guard let err  = findDouble(#"\berr ([-\d.]+)"#,  in: raw),
              let int_ = findDouble(#"\bint ([-\d.]+)"#,  in: raw),
              let out  = findDouble(#"\bout ([-\d.]+)"#,  in: raw),
              let boil = findDouble(#"\bboil ([\d.]+) C"#, in: raw)
        else {
            return nil
        }
        return PIDData(error: err, integral: int_, output: out, boilPoint: boil)
    }

    func fetchScreen() async throws -> ScreenState {
        let raw = try await self.raw("prtsaved")
        var s = ScreenState()
        s.scrname = find(#"scrname=(\S+)"#, in: raw) ?? "wnd"
        s.value   = find(#"value=(\d+)"#,   in: raw) ?? "0"
        s.mode    = find(#"mode=(\S+)"#,    in: raw) ?? "S_Off"
        return s
    }
}
