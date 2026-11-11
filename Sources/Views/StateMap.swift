import SwiftUI
#if canImport(UIKit)
import CoreMotion
#else
import AppKit
#endif

/// Where each language is spoken most, as the states that are drawn while its model downloads. Languages with no single home
/// show every state where they are widely spoken. Names match the keys in `StateShapes`.
enum LanguageStates {
    static func states(_ id: String) -> [String] {
        switch id {
        case "hi": ["Uttar Pradesh", "Madhya Pradesh", "Rajasthan", "Bihar", "Haryana", "Uttarakhand", "Himachal Pradesh", "Jharkhand", "Chhattisgarh", "Delhi"]
        case "bn": ["West Bengal", "Tripura"]
        case "te": ["Telangana", "Andhra Pradesh"]
        case "mr": ["Maharashtra"]
        case "ta": ["Tamil Nadu", "Puducherry"]
        case "ur": ["Jammu and Kashmir", "Uttar Pradesh", "Telangana", "Bihar"]
        case "gu": ["Gujarat", "Dadra and Nagar Haveli and Daman and Diu"]
        case "kn": ["Karnataka"]
        case "or": ["Odisha"]
        case "ml": ["Kerala"]
        case "pa": ["Punjab", "Chandigarh", "Haryana"]
        case "as": ["Assam"]
        case "mai": ["Bihar", "Jharkhand"]
        case "ne": ["Sikkim", "West Bengal"]
        case "sa": ["Uttarakhand", "Himachal Pradesh"]
        case "kok": ["Goa", "Karnataka"]
        case "doi": ["Jammu and Kashmir"]
        case "brx": ["Assam"]
        case "sd": ["Gujarat", "Rajasthan"]
        case "ks": ["Jammu and Kashmir", "Ladakh"]
        case "mni": ["Manipur"]
        case "sat": ["Jharkhand", "Odisha", "West Bengal"]
        case "angami", "ao", "chakhesang", "nagamese", "rengma", "sumi": ["Nagaland"]
        case "angika", "bajjika", "magadhi", "thethi": ["Bihar"]
        case "awadhi": ["Uttar Pradesh"]
        case "bearybashe", "tulu": ["Karnataka", "Kerala"]
        case "bhili": ["Madhya Pradesh", "Gujarat", "Rajasthan", "Maharashtra"]
        case "bhojpuri": ["Bihar", "Uttar Pradesh", "Jharkhand"]
        case "bundeli": ["Madhya Pradesh", "Uttar Pradesh"]
        case "chakma": ["Mizoram", "Tripura"]
        case "chhattisgarhi", "halbi", "surgujia": ["Chhattisgarh"]
        case "en": Array(StateShapes.rings.keys).sorted()
        case "garhwali", "kumaoni": ["Uttarakhand"]
        case "garo": ["Meghalaya"]
        case "gondi": ["Madhya Pradesh", "Chhattisgarh", "Maharashtra", "Telangana"]
        case "haryanvi": ["Haryana"]
        case "idu", "nyishi", "tagin", "wancho": ["Arunachal Pradesh"]
        case "jaipuri", "marwari", "rajasthani": ["Rajasthan"]
        case "karbi": ["Assam"]
        case "khariboli": ["Uttar Pradesh", "Delhi", "Haryana"]
        case "khortha", "nagpuri": ["Jharkhand"]
        case "kokborok": ["Tripura"]
        case "kurukh": ["Jharkhand", "Chhattisgarh", "Odisha"]
        case "malvani": ["Maharashtra", "Goa"]
        case "mizo": ["Mizoram"]
        case "rongmei": ["Manipur", "Nagaland", "Assam"]
        case "sadri": ["Jharkhand", "Chhattisgarh", "West Bengal"]
        case "sambalpuri": ["Odisha"]
        case "surjapuri": ["Bihar", "West Bengal"]
        default: ["Odisha"]
        }
    }
}

/// The outline of a set of states, scaled to fit the frame it is given.
struct StateOutline: Shape {
    let states: [String]
    /// The states the frame is fitted to, when that is more than the ones drawn, so a single state can be drawn at the right
    /// place and scale within a larger map.
    var fit: [String]? = nil

    func path(in rect: CGRect) -> Path {
        let rings = states.flatMap { StateShapes.rings[$0] ?? [] }
        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
        for r in (fit ?? states).flatMap({ StateShapes.rings[$0] ?? [] }) {
            for i in stride(from: 0, to: r.count - 1, by: 2) {
                minX = min(minX, r[i]); maxX = max(maxX, r[i])
                minY = min(minY, r[i + 1]); maxY = max(maxY, r[i + 1])
            }
        }
        guard maxX > minX, maxY > minY else { return Path() }
        let w = CGFloat(maxX - minX), h = CGFloat(maxY - minY)
        let s = min(rect.width / w, rect.height / h)
        let ox = rect.midX - w * s / 2, oy = rect.midY - h * s / 2
        var path = Path()
        for r in rings where r.count >= 6 {
            for i in stride(from: 0, to: r.count - 1, by: 2) {
                let p = CGPoint(x: ox + (CGFloat(r[i] - minX)) * s, y: oy + (CGFloat(r[i + 1] - minY)) * s)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
        return path
    }
}

/// A rectangle whose top edge is a gentle wave, so a fill rising through it looks like liquid.
private struct WaveFill: Shape {
    var level: Double
    var phase: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let top = rect.maxY - rect.height * level
        // The wave settles to a flat edge at empty and full, where it would otherwise be seen poking out.
        let amp = 5.0 * min(1, min(level, 1 - level) * 8)
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: top))
        var x = rect.minX
        while x <= rect.maxX {
            p.addLine(to: CGPoint(x: x, y: top + sin(x / 26 + phase) * amp))
            x += 4
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// The phone's tilt, from the motion sensors, smoothed. On a device with none (the simulator) it sways slowly by itself, and
/// with Reduce Motion on it holds still.
@MainActor @Observable
final class Tilt {
    var x = 0.0
    var y = 0.0
    #if canImport(UIKit)
    @ObservationIgnored private let manager = CMMotionManager()
    #endif
    @ObservationIgnored private var reference: (roll: Double, pitch: Double)?
    @ObservationIgnored private var sway: Task<Void, Never>?

    func start() {
        #if canImport(UIKit)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        if manager.isDeviceMotionAvailable {
            manager.deviceMotionUpdateInterval = 1.0 / 60
            manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let self, let a = motion?.attitude else { return }
                // Tilt is measured from how the phone was held when the screen appeared, so any grip feels level.
                if self.reference == nil { self.reference = (a.roll, a.pitch) }
                let r = self.reference!
                let tx = max(-1, min(1, (a.roll - r.roll) / 0.45))
                let ty = max(-1, min(1, (a.pitch - r.pitch) / 0.45))
                self.x += (tx - self.x) * 0.18
                self.y += (ty - self.y) * 0.18
            }
        } else {
            startSway()
        }
        #else
        // A Mac has no motion sensors, so the map sways slowly by itself, unless Reduce Motion is on.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        startSway()
        #endif
    }

    private func startSway() {
        do {
            sway = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    let t = Date.timeIntervalSinceReferenceDate
                    self?.x = sin(t * 0.8) * 0.7
                    self?.y = cos(t * 0.6) * 0.5
                    try? await Task.sleep(for: .milliseconds(33))
                }
            }
        }
    }

    func stop() {
        #if canImport(UIKit)
        manager.stopDeviceMotionUpdates()
        #endif
        sway?.cancel()
        reference = nil
    }
}

/// The language's home states: the outline first, then the shape filling from the bottom as the model arrives. It sits slightly
/// above the screen and leans with the phone.
struct StateProgress: View {
    let language: String
    /// 0 to 1.
    let progress: Double
    var done = false
    /// Draw these states instead of the language's own, for example all of them for the whole map of India.
    var states: [String]? = nil
    /// Silver chrome instead of blue (or green when done).
    var silver = false
    /// Thin lines between the states.
    var borders = false
    /// Space left round the map inside its frame, for the shadow and the lean.
    var inset: CGFloat = 36
    /// A tilt shared with other maps on the screen. Without one, the map reads the sensors itself.
    var sharedTilt: Tilt?
    /// False for a still picture (no moving wave), as in the language picker.
    var animated = true
    @State private var ownTilt = Tilt()

    var body: some View {
        let tilt = sharedTilt ?? ownTilt
        let names = states ?? LanguageStates.states(language)
        let shape = StateOutline(states: names)
        GeometryReader { geo in
            let size = geo.size
            Group {
                if animated {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                        map(shape, names: names, phase: ctx.date.timeIntervalSinceReferenceDate * 2.2, size: size, tilt: tilt)
                    }
                } else {
                    map(shape, names: names, phase: 0, size: size, tilt: tilt)
                }
            }
        }
        .animation(.smooth(duration: 0.5), value: progress)
        .onAppear { if sharedTilt == nil { ownTilt.start() } }
        .onDisappear { if sharedTilt == nil { ownTilt.stop() } }
        .accessibilityHidden(true)
    }

    private func map(_ shape: StateOutline, names: [String], phase: Double, size: CGSize, tilt: Tilt) -> some View {
        ZStack {
            shape.fill(Color.white.opacity(0.06))
            // The fill is liquid metal (from Libraries.dev's Metal). It flows with the clock and leans with the phone: the
            // tilt shifts which part of the metal sheet shows and speeds it up a little, so turning the phone swirls it.
            shape
                .fill(Color.white)
                .colorEffect(liquidMetal(size: size, time: phase / 2.2, tilt: tilt))
                // The metal is silver; this tints it, so it reads as blue chrome (green once the model is ready).
                .overlay {
                    shape.fill(LinearGradient(colors: silver ? [Color(white: 0.98), Color(red: 0.6, green: 0.66, blue: 0.82)] : done ? [Color(red: 0.55, green: 1, blue: 0.8), Color(red: 0.1, green: 0.75, blue: 0.45)] : [Color(red: 0.62, green: 0.68, blue: 1), Color(red: 0.2, green: 0.24, blue: 0.9)], startPoint: .top, endPoint: .bottom))
                        .blendMode(.multiply)
                }
                .compositingGroup()
                .mask { WaveFill(level: progress, phase: phase) }
            shape.stroke(Color.white.opacity(done || silver ? 0.9 : 0.55), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        }
        .padding(inset)
        .layerEffect(
            ShaderLibrary.liftedShape(.float2(size.width, size.height), .float2(tilt.x, tilt.y), .float(1)),
            maxSampleOffset: CGSize(width: 40, height: 40)
        )
        // The shadow under the lifted piece moves against the tilt, so the gap to the screen opens and closes.
        .shadow(color: .black.opacity(0.55), radius: 10, x: -tilt.x * 14, y: 12 - tilt.y * 14)
        .overlay {
            // The borders between states are laid on after the lighting, so the lit rim does not pick them out as ridges.
            if borders {
                ZStack {
                    ForEach(names, id: \.self) { n in
                        StateOutline(states: [n], fit: names).stroke(Color.black.opacity(0.4), style: StrokeStyle(lineWidth: 0.8, lineJoin: .round))
                    }
                }
                .padding(inset)
            }
        }
        .rotation3DEffect(.degrees(tilt.y * 14), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
        .rotation3DEffect(.degrees(-tilt.x * 14), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
    }

    /// The "chromatic" look in dark mode from Metal's presets.
    private func liquidMetal(size: CGSize, time: Double, tilt: Tilt) -> Shader {
        let w = max(1, Float(size.width)), h = max(1, Float(size.height))
        return ShaderLibrary.mfxLiquidMetal(
            // Most of the metal sheet, panned a little by the phone's tilt, so the stripes slide across the shape as it turns.
            .float2(Double(0.1 + tilt.x * 0.12), Double(0.1 + tilt.y * 0.12)),
            .float2(Double(0.8 / w), Double(0.8 / h)),
            .float(time * 0.55 + tilt.x * 1.2 + tilt.y * 0.8),
            .float4(0, 0, 0, 0),
            .float4(0.30, 0.45, 1, 0.0),
            .float(3), .float(0.1), .float(1), .float(1), .float(0.6), .float(0.35), .float(90),
            .float(1), .float(2)
        )
    }
}
