import AVFoundation
import Foundation

/// Native audio for the timer: plays the start and par beeps at exact times and
/// listens to the microphone for shots. Shot times are measured on the audio
/// clock (host time), relative to the moment the start beep is scheduled to play.
final class ShotEngine {
    struct Config {
        var thr: Float = 0.4        // trigger level, 0...1 of full scale
        var dead: Double = 0.06     // echo ignore window, seconds
        var lat: Double = 0         // latency fix, seconds subtracted from each shot
        var tone: Double = 2500     // beep pitch, Hz
        var blen: Double = 0.3      // beep length, seconds
        var vol: Double = 1.0       // beep volume, 0...1 (1 = full scale)
        var warble = false          // alternate two pitches for a trill

        init() {}
        init(_ d: [String: Any]) {
            func num(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
            if let v = num("thr") { thr = Float(max(0.01, min(1, v))) }
            if let v = num("dead") { dead = max(0.005, v) }
            if let v = num("lat") { lat = v }
            if let v = num("tone") { tone = max(100, min(8000, v)) }
            if let v = num("blen") { blen = max(0.05, min(2, v)) }
            if let v = num("vol") { vol = max(0, min(1, v)) }
            if let st = d["style"] as? String { warble = st == "warble" }
        }
    }

    /// Runs JavaScript in the page. Always called on the main thread.
    var send: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var attached = false
    private var running = false      // engine started
    private var listening = false    // mic tap installed

    // Shared with the audio thread; guarded by `lock`.
    private let lock = NSLock()
    private var cfg = Config()
    private var armed = false
    private var beepHost: Double = 0
    private var maskEnd: Double = 0
    private var lastHit: Double = -1
    private var peak: Float = 0
    private var lastLevelSent: Double = 0   // audio thread only
    private var volumeWatch: NSKeyValueObservation?

    init() {
        NotificationCenter.default.addObserver(self, selector: #selector(configurationChanged),
                                               name: .AVAudioEngineConfigurationChange, object: engine)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }

    // MARK: - Commands from the page

    func micOn() { ensureStarted(wantMic: true) { _ in } }

    func micOff() {
        lock.lock(); armed = false; lock.unlock()
        if listening { engine.inputNode.removeTap(onBus: 0); listening = false }
        if running { player.stop(); engine.stop(); running = false }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        call("mic", [false, ""])
    }

    func arm(_ c: Config, delay: Double, pars: [Double]) {
        ensureStarted(wantMic: true) { [weak self] ok in
            guard let self = self, ok else { return }
            let lead = 0.1
            let beepAt = Self.hostSeconds() + lead + max(0, delay)
            self.lock.lock()
            self.cfg = c
            self.beepHost = beepAt
            self.maskEnd = beepAt + c.blen + 0.06
            self.lastHit = -1
            self.armed = self.listening
            self.lock.unlock()

            self.player.stop()
            self.player.play()
            self.schedule(at: beepAt, freq: c.tone, dur: c.blen, vol: c.vol, warble: c.warble)
            for p in pars where p > 0 {
                self.schedule(at: beepAt + p, freq: c.tone * 0.8, dur: 0.2, vol: c.vol)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + lead + max(0, delay)) { [weak self] in
                self?.call("beep", [])
            }
        }
    }

    func stopString() {
        lock.lock(); armed = false; lock.unlock()
        if running { player.stop(); player.play() }
    }

    func update(_ c: Config) {
        lock.lock()
        cfg.thr = c.thr; cfg.dead = c.dead; cfg.lat = c.lat
        lock.unlock()
    }

    func testBeep(_ c: Config) {
        ensureStarted(wantMic: false) { [weak self] ok in
            guard let self = self, ok else { return }
            self.schedule(at: Self.hostSeconds() + 0.05, freq: c.tone, dur: c.blen, vol: c.vol, warble: c.warble)
        }
    }

    // MARK: - Setup

    private func ensureStarted(wantMic: Bool, _ done: @escaping (Bool) -> Void) {
        if running && (listening || !wantMic) { done(true); return }
        let session = AVAudioSession.sharedInstance()
        let proceed: (Bool) -> Void = { granted in
            DispatchQueue.main.async { done(self.start(mic: granted && wantMic)) }
        }
        if !wantMic { proceed(session.recordPermission == .granted && listening); return }
        switch session.recordPermission {
        case .granted: proceed(true)
        case .denied:
            call("mic", [false, "Microphone access is off. Turn it on in Settings > Shot Timer."])
            proceed(false)
        default:
            session.requestRecordPermission { granted in
                if !granted { self.call("mic", [false, "Microphone access was declined. Turn it on in Settings > Shot Timer."]) }
                proceed(granted)
            }
        }
    }

    /// Starts the engine, with the mic tap when `mic` is true. Returns false if audio could not start.
    private func start(mic: Bool) -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            if mic {
                // Default mode, not .measurement: measurement mode makes iPhones play much quieter through the
                // speaker. Default mode has no voice processing, and gunshots clip the mic either way.
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            } else if !listening {
                try session.setCategory(.playback, mode: .default, options: [])
            }
            try? session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
            engine.mainMixerNode.outputVolume = 1
            player.volume = 1
            watchVolume(session)

            if !attached {
                engine.attach(player)
                let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
                let fmt = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48000, channels: 1)
                engine.connect(player, to: engine.mainMixerNode, format: fmt)
                attached = true
            }
            if mic && !listening {
                if running { engine.stop(); running = false }
                let input = engine.inputNode
                let fmt = input.outputFormat(forBus: 0)
                guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
                    call("mic", [false, "No microphone input is available."])
                    return false
                }
                input.installTap(onBus: 0, bufferSize: 512, format: fmt) { [weak self] buffer, when in
                    self?.process(buffer, when)
                }
                listening = true
            }
            if !running {
                engine.prepare()
                try engine.start()
                running = true
            }
            player.play()
            if mic { call("mic", [true, ""]) }
            return true
        } catch {
            call("mic", [false, "Audio could not start: \(error.localizedDescription)"])
            return false
        }
    }

    @objc private func configurationChanged() {
        // Route changed (headphones, Bluetooth). Rebuild the tap and restart.
        DispatchQueue.main.async {
            let hadMic = self.listening
            if self.listening { self.engine.inputNode.removeTap(onBus: 0); self.listening = false }
            self.running = false
            if hadMic { _ = self.start(mic: true) }
        }
    }

    @objc private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        DispatchQueue.main.async {
            if type == .began {
                self.lock.lock(); self.armed = false; self.lock.unlock()
                self.running = false
            } else if self.listening {
                self.engine.inputNode.removeTap(onBus: 0); self.listening = false
                _ = self.start(mic: true)
            }
        }
    }

    // MARK: - Audio

    /// Reports the phone's volume to the page so it can warn when it is low (apps cannot change it).
    private func watchVolume(_ session: AVAudioSession) {
        call("volume", [Double(session.outputVolume)])
        if volumeWatch == nil {
            volumeWatch = session.observe(\.outputVolume, options: [.new]) { [weak self] s, _ in
                self?.call("volume", [Double(s.outputVolume)])
            }
        }
    }

    private func schedule(at host: Double, freq: Double, dur: Double, vol: Double, warble: Bool = false) {
        let fmt = player.outputFormat(forBus: 0)
        let rate = fmt.sampleRate > 0 ? fmt.sampleRate : 48000
        let frames = AVAudioFrameCount(rate * dur)
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames),
              let data = buf.floatChannelData else { return }
        buf.frameLength = frames
        let count = Int(frames), ramp = max(1, Int(rate * 0.004)), amp = Float(min(1, vol))
        let hop = max(1, Int(rate * 0.04))   // warble switches pitch every 40 ms
        for ch in 0..<Int(fmt.channelCount) {
            let out = data[ch]
            for i in 0..<count {
                let f = warble && (i / hop) % 2 == 1 ? freq * 1.26 : freq
                let phase = (Double(i) * f / rate).truncatingRemainder(dividingBy: 1)
                var v: Float = phase < 0.5 ? amp : -amp
                let edge = min(i, count - 1 - i)
                if edge < ramp { v *= Float(edge) / Float(ramp) }
                out[i] = v
            }
        }
        let when = AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: host))
        player.scheduleBuffer(buf, at: when, options: [], completionHandler: nil)
    }

    /// Audio thread: find shots in one buffer of mic input.
    private func process(_ buffer: AVAudioPCMBuffer, _ when: AVAudioTime) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        let rate = buffer.format.sampleRate
        let t0 = when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime) : Self.hostSeconds()

        lock.lock()
        let c = cfg, isArmed = armed, bh = beepHost, mask = maskEnd
        var last = lastHit
        lock.unlock()

        var pk: Float = 0
        var hits: [Double] = []
        for i in 0..<count {
            let a = abs(samples[i])
            if a > pk { pk = a }
            if isArmed && a >= c.thr {
                let t = t0 + Double(i) / rate
                if t > mask && t - last >= c.dead {
                    last = t
                    hits.append(t - bh - c.lat)
                }
            }
        }

        lock.lock()
        if armed { lastHit = last }
        peak = max(pk, peak * 0.8)
        let level = Double(peak)
        lock.unlock()

        for h in hits where h >= 0 && h.isFinite { call("shot", [h]) }
        if t0 - lastLevelSent > 0.05 {
            lastLevelSent = t0
            call("level", [level.isFinite ? level : 0])
        }
    }

    // MARK: - Helpers

    static func hostSeconds() -> Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    /// Calls `window.stNative.<fn>(...args)` in the page on the main thread.
    private func call(_ fn: String, _ args: [Any]) {
        guard JSONSerialization.isValidJSONObject(args),
              let data = try? JSONSerialization.data(withJSONObject: args),
              let json = String(data: data, encoding: .utf8) else { return }
        let js = "window.stNative && window.stNative.\(fn).apply(null, \(json))"
        DispatchQueue.main.async { [weak self] in self?.send?(js) }
    }
}
