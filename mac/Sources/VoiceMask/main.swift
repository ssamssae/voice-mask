// 목소리 변조 — 창과 시작점.
import AVFoundation
import SwiftUI

let korean = Locale.preferredLanguages.first?.hasPrefix("ko") ?? false
func S(_ ko: String, _ en: String) -> String { korean ? ko : en }

enum Voice: Int, CaseIterable {
    case low, high, mine
    var name: String { [S("낮은 목소리", "Low voice"), S("높은 목소리", "High voice"), S("원래 목소리", "My voice")][rawValue] }
    var preset: Preset? { [Preset(pitch: 0.61, formant: 0.69), Preset(pitch: 1.85, formant: 1.62), nil][rawValue] }
}

@MainActor final class Model: ObservableObject {
    static let blackHole = URL(string: "https://existential.audio/blackhole/")!
    private let engine = Engine(Voice.low.preset!)
    private var timer: Timer?, tick = 0, allowed = false
    @Published var state = Engine.State()
    @Published var denied = false
    @Published var voice = Voice(rawValue: UserDefaults.standard.integer(forKey: "voice")) ?? .low {
        didSet { engine.use(voice.preset); UserDefaults.standard.set(voice.rawValue, forKey: "voice") }
    }
    @Published var listening = false { didSet { engine.listen(listening) } }

    func begin() {
        engine.use(voice.preset)
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            Task { @MainActor in self.allowed = ok; self.denied = !ok; if ok { self.engine.start() } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in Task { @MainActor in self.refresh() } }
    }

    func end() { timer?.invalidate(); engine.stop() }

    private func refresh() {
        let s = engine.now
        if s.running || s.error != nil { state = s }
        tick += 1
        guard allowed, tick % 25 == 0 else { return } // 2초에 한 번
        if !s.running { engine.start(); return }
        // 마이크를 바꿔 끼웠거나 가상 마이크를 새로 깔았으면 다시 연결
        if let m = Device.mic(), m != s.mic { engine.stop(); engine.start() } else if s.out == nil, Device.virtualMic() != nil { engine.stop(); engine.start() }
    }
}

struct ContentView: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Voice.allCases, id: \.self) { v in
                    Button { m.voice = v } label: {
                        Text(v.name).font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(v == m.voice ? Color.white : Color.primary)
                            .background(v == m.voice ? Color(red: 49 / 255, green: 130 / 255, blue: 246 / 255) : Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(v == m.voice ? .isSelected : [])
                }
            }
            Toggle(S("내 귀로 들어 보기 (헤드폰으로)", "Listen to myself (use headphones)"), isOn: $m.listening)
            bar(S("마이크", "Mic"), m.state.inLevel * 1.4)
            bar(S("변조 뒤", "Output"), m.state.outLevel * 1.1)
            Divider()
            status.font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 420, height: 310)
    }

    private func bar(_ name: String, _ level: Float) -> some View {
        HStack {
            Text(name).frame(width: 60, alignment: .leading)
            ProgressView(value: Double(min(1, max(0, level))))
        }
    }

    @ViewBuilder private var status: some View {
        if m.denied {
            VStack(alignment: .leading, spacing: 4) {
                Text(S("마이크를 쓸 수 없어요. 허용한 뒤 앱을 다시 켜 주세요.", "The microphone is not allowed. Allow it, then reopen the app."))
                Link(S("마이크 허용하러 가기", "Open microphone settings"), destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
            }
        } else if let e = m.state.error {
            Text(e + "\n" + S("다시 연결하는 중이에요", "Reconnecting…"))
        } else if let mic = m.state.mic {
            VStack(alignment: .leading, spacing: 4) {
                if let out = m.state.out {
                    Text(S("켜져 있어요 · ", "On · ") + mic.name + " → " + out.name)
                    Text(S("쓸 앱의 마이크를 「\(out.name)」으로 골라 주세요.\n다 쓰면 원래 마이크로 되돌려 주세요.", "Choose \"\(out.name)\" as the microphone in your app.\nSwitch it back when you are done.")).foregroundStyle(.secondary)
                } else {
                    Text(S("가상 마이크(BlackHole)가 아직 없어요. 지금은 들어 보기만 돼요.", "No virtual microphone (BlackHole) yet. You can only listen for now."))
                    Link(S("BlackHole 공식 사이트에서 받기 (2ch)", "Get BlackHole 2ch from its official site"), destination: Model.blackHole)
                }
            }
        } else {
            Text(S("마이크를 켜는 중이에요", "Starting the microphone…"))
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var window: NSWindow!, activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_: Notification) {
        // 게임 뒤에 가려져 있어도 맥이 느리게 돌리지 않게 한다
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "live voice")
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = S("목소리 변조", "Voice Mask")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(m: model))
        window.setContentSize(NSSize(width: 420, height: 310))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.begin()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
    func applicationWillTerminate(_: Notification) { model.end() }
}

@MainActor func menu() -> NSMenu {
    let bar = NSMenu(), item = NSMenuItem(), sub = NSMenu()
    sub.addItem(withTitle: S("목소리 변조 숨기기", "Hide Voice Mask"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    sub.addItem(withTitle: S("목소리 변조 종료", "Quit Voice Mask"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.submenu = sub; bar.addItem(item)
    return bar
}

let args = Array(CommandLine.arguments.dropFirst())
if args.count == 5, args[0] == "--wav", let pitch = Double(args[3]), let formant = Double(args[4]) {
    // 시험용: --wav 넣을파일 나올파일 높낮이 굵기 (48kHz 1채널 16비트)
    let x = try Wav.read(args[1]), n = x.count / Shifter.hop * Shifter.hop, s = Shifter(Preset(pitch: pitch, formant: formant))
    var y = [Float](repeating: 0, count: n)
    x.withUnsafeBufferPointer { i in y.withUnsafeMutableBufferPointer { o in
        for k in stride(from: 0, to: n, by: Shifter.hop) { s.process(i.baseAddress! + k, o.baseAddress! + k) }
    } }
    try Wav.write(args[2], y)
} else if args.count == 2, args[0] == "--probe", let sec = Double(args[1]) {
    // 시험용: 창 없이 마이크를 켜 보고 숫자만 찍는다
    let e = Engine(Voice.low.preset!); e.start(); Thread.sleep(forTimeInterval: sec)
    let s = e.now; e.stop()
    print("running=\(s.running) error=\(s.error ?? "-") mic=\(s.mic?.name ?? "-") out=\(s.out?.name ?? "-") hops=\(s.hops) msAvg=\(String(format: "%.3f", s.msSum / Double(max(1, s.hops)))) msMax=\(String(format: "%.2f", s.msMax)) gaps=\(s.gaps) drops=\(s.drops)")
} else if args.count == 4, args[0] == "--resample", let rate = Double(args[3]) {
    // 시험용: --resample 넣을파일 나올파일 속도 — 파일을 그 속도의 마이크 소리로 보고 48kHz 로 바꾼다
    let x = try Wav.read(args[1]), r = try Resampler(from: rate)
    var y: [Float] = []
    for k in stride(from: 0, to: x.count, by: 480) { try r.run(x[k..<min(k + 480, x.count)], into: &y) }
    try Wav.write(args[2], y)
} else if args.count == 3, args[0] == "--loop", let v = Device.virtualMic() {
    Thread.current.qualityOfService = .userInteractive
    // 시험용: --loop 넣을파일 나올파일 — 파일을 변조해 가상 마이크로 실제 속도로 보내고, 그 가상 마이크를 다시 녹음한다
    let x = try Wav.read(args[1]), H = Shifter.hop, n = x.count / H * H, s = Shifter(Voice.low.preset!)
    let rec = try Recorder(v), out = try Player(v)
    var y = [Float](repeating: 0, count: H), got: [Float] = [], buf = [Float](repeating: 0, count: 9600)
    let t0 = DispatchTime.now().uptimeNanoseconds
    var i = 0, worst = 0.0
    while i < n {
        while i < n, DispatchTime.now().uptimeNanoseconds - t0 >= UInt64(i) * 1_000_000_000 / 48000 {
            let a = DispatchTime.now().uptimeNanoseconds
            x.withUnsafeBufferPointer { s.process($0.baseAddress! + i, &y) }
            worst = max(worst, Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6)
            out.write(y, H); i += H
        }
        got.append(contentsOf: buf[0..<rec.ring.take(&buf, buf.count)])
        usleep(2000)
    }
    print("rate=\(rec.rate) sent=\(n) got=\(got.count) gaps=\(out.gaps) drops=\(out.drops) msMax=\(String(format: "%.2f", worst))")
    out.stop(); rec.stop()
    try Wav.write(args[2], got)
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared, delegate = AppDelegate()
        app.setActivationPolicy(.regular)
        app.mainMenu = menu()
        app.delegate = delegate
        // NSApplication 은 delegate 를 약하게만 쥔다 — 붙들지 않으면 곧 사라져, 창을 닫아도 앱이 안 꺼지고 마이크가 계속 켜져 있다
        withExtendedLifetime(delegate) { app.run() }
    }
}
