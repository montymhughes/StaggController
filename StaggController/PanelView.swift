import SwiftUI

// MARK: - Screen map
fileprivate let screenMap: [String: (label: String, subtitle: String?, type: ScreenType)] = [
    "menu - schedule.png":  ("Schedule",   "off",    .menu),
    "menu - guide.png":     ("Guide",      nil,      .menu),
    "menu - chime.png":     ("Chime",      nil,      .menu),
    "menu - units.png":     ("Units",      nil,      .menu),
    "menu - general.png":   ("General",    nil,      .menu),
    "menu - altitude.png":  ("Altitude",   nil,      .menu),
    "menu - pre-boil.png":  ("Pre-Boil",   nil,      .menu),
    "menu - hold.png":      ("Hold",       nil,      .menu),
    "gmenu - language.png":    ("Language",    nil,  .submenu),
    "gmenu - clock.png":       ("Clock",       nil,  .submenu),
    "gmenu - wireless.png":    ("Wireless",    nil,  .submenu),
    "gmenu - Calibration.png": ("Calibration", nil,  .submenu),
    "clock - select off.png":     ("Off",      "clock",   .setting),
    "clock - select digital.png": ("Digital",  "clock",   .setting),
    "clock - select analog.png":  ("Analog",   "clock",   .setting),
    "units - C":             ("Celsius",    "units",  .setting),
    "units - F":             ("Fahrenheit", "units",  .setting),
    "WiFi/1-01.png":         ("On",         "wifi",   .setting),
    "WiFi/2-01.png":         ("Off",        "wifi",   .setting),
    "Guide/1-01.png":        ("On",         "guide",  .setting),
    "Guide/2-01.png":        ("Off",        "guide",  .setting),
    "Boil 1st/1-01.png":     ("On",         "pre-boil", .setting),
    "Boil 1st/2-01.png":     ("Off",        "pre-boil", .setting),
    "Schedule/2-01.png":     ("Daily",      "schedule", .setting),
    "Schedule/3-01.png":     ("Once",       "schedule", .setting),
    "Schedule/4-01.png":     ("Off",        "schedule", .setting),
    "Language/1-01.png":     ("English",    nil,      .language),
    "Language/2-01.png":     ("French",     nil,      .language),
    "Language/3-01.png":     ("Español",    nil,      .language),
    "Language/4-01.png":     ("Language 4", nil,      .language),
    "Language/5-01.png":     ("Language 5", nil,      .language),
    "Language/6-01.png":     ("Language 6", nil,      .language),
    "Language/7-01.png":     ("Language 7", nil,      .language),
    "error screen - Set confirm water.png": ("Add Water", "to calibrate", .error),
]

fileprivate enum ScreenType { case menu, submenu, setting, language, error }

// MARK: - Panel View

struct PanelView: View {
    @EnvironmentObject var store: KettleStore
    @State private var knobAngle: Double = 0
    @State private var isDragging = false
    @State private var lastDragAngle: Double = 0
    @State private var stepAccum: Double = 0
    @State private var lastKeyTime: Date = .distantPast
    @State private var lastMenuScrname: String? = nil
    private let stepDeg: Double = 20
    private let throttle: TimeInterval = 0.13

    var body: some View {
        VStack(spacing: 24) {

            // ── Circular OLED screen ─────────────────────────────────
            OLEDScreen(
                state: store.state,
                screen: store.screen,
                lastMenuScrname: lastMenuScrname
            )
            .frame(width: 220, height: 220)

            // ── Controls ─────────────────────────────────────────────
            HStack(spacing: 24) {
                VStack(spacing: 4) {
                    Button { store.sendKey("1") } label: {
                        Image(systemName: "line.3.horizontal")
                            .font(.title2)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.bordered)
                    Text("menu").font(.caption2).foregroundStyle(.secondary)
                }

                VStack(spacing: 4) {
                    KnobView(angle: knobAngle, isDragging: isDragging)
                        .frame(width: 110, height: 110)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { handleDrag($0) }
                                .onEnded { value in
                                    let dist = sqrt(pow(value.translation.width, 2) + pow(value.translation.height, 2))
                                    if dist < 5 { store.sendKey("2") }
                                    isDragging = false
                                    stepAccum = 0
                                }
                        )
                    Text("drag · tap to select").font(.caption2).foregroundStyle(.secondary)
                }

                VStack(spacing: 4) {
                    Button { store.sendKey("2") } label: {
                        Image(systemName: "circle.circle")
                            .font(.title2)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.bordered)
                    Text("select").font(.caption2).foregroundStyle(.secondary)
                }
            }

            // ── Keyboard shortcuts ────────────────────────────────────
            HStack(spacing: 8) {
                Text("keyboard:").font(.caption).foregroundStyle(.secondary)
                ForEach([("←","q"),("→","w"),("↵","2"),("M","1")], id: \.0) { label, key in
                    Button(label) { store.sendKey(key) }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .font(.caption.monospaced())
                }
            }
            .padding(.bottom, 8)
        }
        .padding()
        .onChange(of: store.screen.scrname) { _, _ in updateLastMenu() }
        .onChange(of: store.screen.mode)    { _, _ in updateLastMenu() }
    }

    private func updateLastMenu() {
        let s = store.screen.scrname
        let inMenu = store.screen.mode.uppercased().contains("MENU")
        if inMenu && s != "wnd" && screenMap[s] != nil { lastMenuScrname = s }
        else if !inMenu { lastMenuScrname = nil }
    }

    private func handleDrag(_ value: DragGesture.Value) {
        let center = CGPoint(x: 55, y: 55)
        let angle = atan2(value.location.y - center.y, value.location.x - center.x) * 180 / .pi
        if !isDragging { isDragging = true; lastDragAngle = angle; return }
        var delta = angle - lastDragAngle
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        lastDragAngle = angle
        knobAngle += delta
        stepAccum += delta
        let now = Date()
        while abs(stepAccum) >= stepDeg {
            if now.timeIntervalSince(lastKeyTime) >= throttle {
                store.sendKey(stepAccum > 0 ? "w" : "q")
                lastKeyTime = now
            }
            stepAccum -= stepAccum > 0 ? stepDeg : -stepDeg
        }
    }
}

// MARK: - OLED Screen

struct OLEDScreen: View {
    let state: KettleState
    let screen: ScreenState
    let lastMenuScrname: String?

    private var inMenu: Bool { screen.mode.uppercased().contains("MENU") }
    private var isWnd: Bool  { screen.scrname == "wnd" }

    var body: some View {
        ZStack {
            // Bezel
            Circle()
                .fill(Color(white: 0.06))
            Circle()
                .strokeBorder(Color(white: 0.15), lineWidth: 2)

            // Screen content
            Group {
                if isWnd && !inMenu {
                    BrewScreen(state: state)
                } else if isWnd && inMenu {
                    if let last = lastMenuScrname, let info = screenMap[last] {
                        MenuItemScreen(label: info.label, subtitle: info.subtitle, type: info.type)
                    } else {
                        NumericScreen(value: screen.value)
                    }
                } else if let info = screenMap[screen.scrname] {
                    MenuItemScreen(label: info.label, subtitle: info.subtitle, type: info.type)
                } else {
                    UnknownScreen(scrname: screen.scrname)
                }
            }
            .clipShape(Circle())
        }
    }
}

// MARK: - Brew screen (image 1)

struct BrewScreen: View {
    let state: KettleState

    private var temp: Double { state.tempr ?? 0 }
    private var target: Double { state.temprT ?? 95 }
    private var progress: Double { min(1, max(0, (temp - 20) / (target - 20))) }

    private var arcColor: Color {
        switch temp {
        case ..<50:  return .blue
        case ..<70:  return Color(red: 0.3, green: 0.76, blue: 0.69)
        case ..<85:  return .orange
        case ..<95:  return Color(red: 0.91, green: 0.38, blue: 0.19)
        default:     return .red
        }
    }

    private var modeLabel: String {
        let m = state.mode.uppercased()
        if m.contains("STARTUP") { return "starting" }
        if m.contains("HEAT")    { return "heating" }
        if m.contains("HOLD")    { return "holding" }
        return ""
    }

    var body: some View {
        ZStack {
            // Background
            Circle().fill(Color.black)

            // Progress arc — matches real device
            Circle()
                .trim(from: 0.1, to: 0.1 + 0.8 * progress)
                .stroke(arcColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(126))
                .animation(.linear(duration: 1.2), value: progress)
                .padding(6)

            // Track arc (dim)
            Circle()
                .trim(from: 0.1, to: 0.9)
                .stroke(Color(white: 0.12), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(126))
                .padding(6)

            VStack(spacing: 2) {
                // Target at top
                Text("\(Int(target))")
                    .font(.system(size: 13, weight: .regular, design: .monospaced))
                    .foregroundStyle(Color(white: 0.55))

                if !modeLabel.isEmpty {
                    Text(modeLabel)
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundStyle(arcColor.opacity(0.8))
                        .padding(.bottom, 2)
                }

                // Current temp — large
                HStack(alignment: .lastTextBaseline, spacing: 1) {
                    Text(state.tempr.map { String(format: "%.1f", $0) } ?? "--.-")
                        .font(.system(size: 44, weight: .light, design: .monospaced))
                        .foregroundStyle(.white)
                    Text("°C")
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color(white: 0.5))
                        .offset(y: -4)
                }
                .padding(.top, modeLabel.isEmpty ? 8 : 0)
            }
        }
    }
}

// MARK: - Menu item screen (images 2, 3)

struct MenuItemScreen: View {
    let label: String
    let subtitle: String?
    fileprivate let type: ScreenType

    private var itemColor: Color {
        switch type {
        case .menu:     return .red
        case .submenu:  return .green
        case .setting:  return .green
        case .language: return .green
        case .error:    return .red
        }
    }

    // Dots around the ring — 8 positions like the real device
    private let dotCount = 8
    private let dotRadius: Double = 88

    var body: some View {
        ZStack {
            Circle().fill(Color.black)

            // Ring dots
            ForEach(0..<dotCount, id: \.self) { i in
                let angle = Double(i) / Double(dotCount) * 360 - 90
                let rad = angle * .pi / 180
                let x = cos(rad) * dotRadius
                let y = sin(rad) * dotRadius
                Circle()
                    .fill(itemColor.opacity(i == 0 ? 1 : 0.25))
                    .frame(width: 5, height: 5)
                    .offset(x: x, y: y)
            }

            // Label
            VStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                    .foregroundStyle(itemColor)
                if let sub = subtitle {
                    Text(sub)
                        .font(.system(size: 11, weight: .regular, design: .rounded))
                        .foregroundStyle(Color(white: 0.4))
                }
            }
        }
    }
}

// MARK: - Numeric setting screen

struct NumericScreen: View {
    let value: String

    var body: some View {
        ZStack {
            Circle().fill(Color.black)
            VStack(spacing: 4) {
                Text(value)
                    .font(.system(size: 44, weight: .light, design: .monospaced))
                    .foregroundStyle(.white)
            }
        }
    }
}

// MARK: - Clock screen (image 6)

struct ClockScreen: View {
    let clock: String  // "H:M" format

    private var parts: (String, String) {
        let components = clock.split(separator: ":").map(String.init)
        guard components.count == 2,
              let h = Int(components[0]),
              let m = Int(components[1]) else {
            return (clock, "")
        }
        let hour12 = h == 0 ? 12 : (h > 12 ? h - 12 : h)
        let ampm = h < 12 ? "am" : "pm"
        return (String(format: "%d:%02d", hour12, m), ampm)
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.black)
            VStack(spacing: 2) {
                Text(parts.0)
                    .font(.system(size: 40, weight: .light, design: .monospaced))
                    .foregroundStyle(.white)
                Text(parts.1)
                    .font(.system(size: 14, weight: .regular, design: .monospaced))
                    .foregroundStyle(Color(white: 0.5))
            }
        }
    }
}

// MARK: - Unknown screen

struct UnknownScreen: View {
    let scrname: String
    var body: some View {
        ZStack {
            Circle().fill(Color.black)
            Text(scrname
                .replacingOccurrences(of: ".png", with: "")
                .replacingOccurrences(of: "menu - ", with: "")
                .replacingOccurrences(of: "gmenu - ", with: ""))
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Color(white: 0.35))
                .padding()
                .multilineTextAlignment(.center)
        }
    }
}

// MARK: - Knob

struct KnobView: View {
    let angle: Double
    let isDragging: Bool
    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color(white: isDragging ? 0.4 : 0.2), lineWidth: 1)
                .background(Circle().fill(Color(white: 0.08)))
            Circle()
                .strokeBorder(Color(white: isDragging ? 0.5 : 0.25), lineWidth: 1)
                .background(Circle().fill(Color(white: 0.13)))
                .padding(10)
                .rotationEffect(.degrees(angle))
            Circle()
                .fill(Color(white: 0.2))
                .frame(width: 10, height: 10)
        }
    }
}
