import AppKit
@preconcurrency import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit

enum Err: Error, LocalizedError { case msg(String); var errorDescription: String? { if case .msg(let s) = self { s } else { nil } } }
func jout(_ v: Any) { print(String(data: (try? JSONSerialization.data(withJSONObject: v, options: .sortedKeys)) ?? Data("{}".utf8), encoding: .utf8) ?? "{}") }
func die(_ m: String, _ json: Bool) -> Never { if json { jout(["ok": false, "error": m]) } else { FileHandle.standardError.write(Data("hive-record: \(m)\n".utf8)) }; exit(1) }

final class Writer: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let q = DispatchQueue(label: "hive.record.writer")
    let w: AVAssetWriter, vIn: AVAssetWriterInput, aIn: AVAssetWriterInput?, mIn: AVAssetWriterInput?
    let onErr: (Error) -> Void
    var started = false, stopped = false, err: Error?, t0: CMTime = .invalid, t1: CMTime = .invalid, vf = 0, af = 0, mf = 0

    init(url: URL, type: AVFileType, width: Int, height: Int, codec: AVVideoCodecType, fps: Int, audio: Bool, mic: Bool, onErr: @escaping (Error) -> Void) throws {
        w = try AVAssetWriter(outputURL: url, fileType: type); self.onErr = onErr
        let br = max(4_000_000, min(28_000_000, width * height * max(1, fps / 15)))
        vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: br, AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalKey: fps * 2],
        ])
        vIn.expectsMediaDataInRealTime = true
        guard w.canAdd(vIn) else { throw Err.msg("Cannot add video writer input.") }; w.add(vIn)
        if audio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
            a.expectsMediaDataInRealTime = true; guard w.canAdd(a) else { throw Err.msg("Cannot add audio writer input.") }; w.add(a); aIn = a
        } else { aIn = nil }
        if mic {
            let m = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000])
            m.expectsMediaDataInRealTime = true; guard w.canAdd(m) else { throw Err.msg("Cannot add mic writer input.") }; w.add(m); mIn = m
        } else { mIn = nil }
        super.init()
        guard w.startWriting() else { throw w.error ?? Err.msg("Failed to start writer.") }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid else { return }
        nonisolated(unsafe) let buf = sb
        q.async { [self] in
            guard !stopped, err == nil else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(buf); guard pts.isValid else { return }
            switch type {
            case .screen:
                guard let att = CMSampleBufferGetSampleAttachmentsArray(buf, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                      let raw = att.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
                      CMSampleBufferGetImageBuffer(buf) != nil else { return }
                if !started { w.startSession(atSourceTime: pts); started = true; t0 = pts }
                t1 = pts
                if vIn.isReadyForMoreMediaData {
                    if vIn.append(buf) { vf += 1 } else { err = w.error ?? Err.msg("Video append failed."); onErr(err!) }
                }
            case .audio: if started, let aIn, aIn.isReadyForMoreMediaData, aIn.append(buf) { af += 1 }
            case .microphone: if started, let mIn, mIn.isReadyForMoreMediaData, mIn.append(buf) { mf += 1 }
            @unknown default: break
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { q.async { if !self.stopped { self.err = error; self.onErr(error) } } }

    func finish() async throws -> (Double, Int, Int, Int) {
        try await withCheckedThrowingContinuation { cont in
            q.async { [self] in
                stopped = true
                if let err { w.cancelWriting(); cont.resume(throwing: err); return }
                guard started else { w.cancelWriting(); cont.resume(throwing: Err.msg("No video frames captured.")); return }
                vIn.markAsFinished(); aIn?.markAsFinished(); mIn?.markAsFinished()
                let dur = (t0.isValid && t1.isValid) ? max(0, CMTimeSubtract(t1, t0).seconds) : 0
                let stats = (dur, vf, af, mf)
                w.finishWriting { if let e = self.w.error { cont.resume(throwing: e) } else { cont.resume(returning: stats) } }
            }
        }
    }
}

final class Gate: @unchecked Sendable {
    private let lock = NSLock(); private var cont: CheckedContinuation<Void, Never>?; private var done = false
    func wait() async { await withCheckedContinuation { c in lock.lock(); if done { lock.unlock(); c.resume() } else { cont = c; lock.unlock() } } }
    func signal() { lock.lock(); done = true; let c = cont; cont = nil; lock.unlock(); c?.resume() }
}

func checkPerm(_ req: Bool, _ mic: Bool, _ json: Bool) async {
    var ok = CGPreflightScreenCaptureAccess(); if !ok && req { ok = CGRequestScreenCaptureAccess() }
    var ms = "not_requested"
    if mic {
        let s = AVCaptureDevice.authorizationStatus(for: .audio)
        ms = s == .authorized ? "authorized" : (s == .notDetermined && req ? (await AVCaptureDevice.requestAccess(for: .audio) ? "authorized" : "denied") : (s == .denied ? "denied" : "not_determined"))
    }
    if json { jout(["ok": ok, "screen_recording": ok, "microphone": ms]) } else { print("Screen recording: \(ok ? "granted" : "required")\(mic ? " · Mic: \(ms)" : "")") }
    if !ok { exit(2) }
}

func listSources(_ json: Bool) async {
    guard CGPreflightScreenCaptureAccess() else { die("Screen Recording permission required. Run `hive-record check --request`.", json) }
    do {
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let displays = c.displays.map { ["id": $0.displayID, "width": Int($0.width), "height": Int($0.height), "is_main": $0.displayID == CGMainDisplayID()] as [String: Any] }
        let windows: [[String: Any]] = c.windows.compactMap { w in
            guard w.frame.width >= 50, w.frame.height >= 50 else { return nil }
            let app = w.owningApplication?.applicationName ?? "", title = w.title ?? ""
            guard !app.isEmpty || !title.isEmpty else { return nil }
            return ["id": w.windowID, "app": app, "bundle_id": w.owningApplication?.bundleIdentifier ?? "", "title": title, "width": Int(w.frame.width), "height": Int(w.frame.height)]
        }
        let apps = c.applications.map { ["name": $0.applicationName, "bundle_id": $0.bundleIdentifier, "pid": $0.processID] as [String: Any] }
        if json { jout(["ok": true, "displays": displays, "windows": windows, "apps": apps]) }
        else {
            print("Displays:"); for d in displays { print("  [\(d["id"] ?? 0)] \(d["width"] ?? 0)x\(d["height"] ?? 0)\((d["is_main"] as? Bool == true) ? " (main)" : "")") }
            print("Windows:"); for w in windows.prefix(30) { print("  [\(w["id"] ?? 0)] \(w["app"] ?? "") — \(w["title"] ?? "")") }
        }
    } catch { die(error.localizedDescription, json) }
}

func record(_ args: [String], _ json: Bool) async {
    var outPath: String?; var displayId: UInt32?; var windowId: UInt32?; var appQ: String?; var dur: Double?
    var fps = 60, scale = 2; var maxW: Int?; var cursor = true, sysAudio = true, exSelf = false, mic = false, stdinStop = false
    var micDev: String?; var codec = "h264"; var pidFile: String?
    var i = 1
    func val(_ f: String) -> String { guard i + 1 < args.count else { die("Missing value for \(f)", json) }; i += 1; return args[i] }
    while i < args.count {
        switch args[i] {
        case "--out", "-o": outPath = val(args[i])
        case "--display": displayId = UInt32(val(args[i]))
        case "--window": windowId = UInt32(val(args[i]))
        case "--app": appQ = val(args[i])
        case "--duration", "-d": dur = Double(val(args[i]))
        case "--fps": fps = max(1, min(120, Int(val(args[i])) ?? 60))
        case "--scale": scale = max(1, min(2, Int(val(args[i])) ?? 2))
        case "--max-width": maxW = Int(val(args[i]))
        case "--cursor": cursor = true
        case "--no-cursor": cursor = false
        case "--system-audio": sysAudio = true
        case "--no-system-audio": sysAudio = false
        case "--exclude-self-audio": exSelf = true
        case "--mic": mic = true
        case "--no-mic": mic = false
        case "--mic-device": micDev = val(args[i]); mic = true
        case "--codec": codec = val(args[i]).lowercased()
        case "--pidfile": pidFile = val(args[i])
        case "--stdin-stop": stdinStop = true
        case "--json": break
        default: die("Unknown flag: \(args[i])", json)
        }
        i += 1
    }
    if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess(); die("Screen Recording permission required in System Settings -> Privacy & Security -> Screen & System Audio Recording.", json) }
    if mic {
        let st = AVCaptureDevice.authorizationStatus(for: .audio)
        if st == .notDetermined { guard await AVCaptureDevice.requestAccess(for: .audio) else { die("Microphone permission denied.", json) } }
        else if st != .authorized { die("Microphone permission required.", json) }
    }
    let ts = { let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; return f.string(from: Date()) }()
    let path = NSString(string: outPath ?? "~/Movies/Hive-Recording-\(ts).mp4").expandingTildeInPath
    let url = URL(fileURLWithPath: path), ftype: AVFileType = url.pathExtension.lowercased() == "mov" ? .mov : .mp4
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        if let pidFile { try "\(ProcessInfo.processInfo.processIdentifier)\n".write(toFile: pidFile, atomically: true, encoding: .utf8) }
        defer { if let pidFile { try? FileManager.default.removeItem(atPath: pidFile) } }

        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let filter: SCContentFilter; var bw: CGFloat; var bh: CGFloat; var sc = CGFloat(scale)
        if let wid = windowId {
            guard let w = c.windows.first(where: { $0.windowID == wid }) else { throw Err.msg("Window \(wid) not found.") }
            filter = SCContentFilter(desktopIndependentWindow: w); bw = w.frame.width; bh = w.frame.height
        } else {
            guard let d = c.displays.first(where: { $0.displayID == (displayId ?? CGMainDisplayID()) }) ?? c.displays.first else { throw Err.msg("No display found.") }
            if let scr = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == d.displayID }) { sc = min(sc, scr.backingScaleFactor) }
            bw = CGFloat(d.width); bh = CGFloat(d.height)
            if let q = appQ?.trimmingCharacters(in: .whitespaces).lowercased(), !q.isEmpty {
                let m = c.applications.filter { $0.bundleIdentifier.lowercased() == q || $0.applicationName.lowercased().contains(q) }
                guard !m.isEmpty else { throw Err.msg("No running app matching '\(appQ ?? "")'.") }
                filter = SCContentFilter(display: d, including: m, exceptingWindows: [])
            } else { filter = SCContentFilter(display: d, excludingWindows: []) }
        }
        var ow = Int(round(bw * sc)), oh = Int(round(bh * sc))
        if let mw = maxW, mw >= 160, ow > mw { oh = Int(round(Double(oh) * Double(mw) / Double(ow))); ow = mw }
        ow = max(2, ow & ~1); oh = max(2, oh & ~1)

        let cfg = SCStreamConfiguration()
        cfg.width = ow; cfg.height = oh; cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA; cfg.showsCursor = cursor; cfg.capturesAudio = sysAudio; cfg.excludesCurrentProcessAudio = exSelf
        if sysAudio { cfg.sampleRate = 48_000; cfg.channelCount = 2 }
        var micOn = false
        if mic { if #available(macOS 15.0, *) { cfg.captureMicrophone = true; if let d = micDev, !d.isEmpty { cfg.microphoneCaptureDeviceID = d }; micOn = true } }

        let gate = Gate()
        let writer = try Writer(url: url, type: ftype, width: ow, height: oh, codec: codec == "hevc" ? .hevc : .h264, fps: fps, audio: sysAudio, mic: micOn) { _ in gate.signal() }
        let stream = SCStream(filter: filter, configuration: cfg, delegate: writer)
        let sq = DispatchQueue(label: "hive.record.samples", qos: .userInitiated)
        try stream.addStreamOutput(writer, type: .screen, sampleHandlerQueue: sq)
        if sysAudio { try stream.addStreamOutput(writer, type: .audio, sampleHandlerQueue: sq) }
        if micOn, #available(macOS 15.0, *) { try stream.addStreamOutput(writer, type: .microphone, sampleHandlerQueue: sq) }

        signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
        let s1 = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main), s2 = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        s1.setEventHandler { gate.signal() }; s2.setEventHandler { gate.signal() }; s1.resume(); s2.resume()
        let tIn = stdinStop ? Task.detached { while let l = readLine() { if ["q", "stop", "quit"].contains(l.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) { gate.signal(); break } } } : nil
        let tDur = (dur ?? 0) > 0 ? Task { try? await Task.sleep(nanoseconds: UInt64(dur! * 1_000_000_000)); gate.signal() } : nil

        try await stream.startCapture()
        if !json { FileHandle.standardError.write(Data("Recording \(ow)x\(oh) @ \(fps)fps -> \(url.path)\n".utf8)) }
        await gate.wait()
        tDur?.cancel(); tIn?.cancel(); s1.cancel(); s2.cancel()
        try? await stream.stopCapture()
        let (sec, vf, af, mf) = try await writer.finish()
        let bytes = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
        if json { jout(["ok": true, "path": url.path, "width": ow, "height": oh, "fps": fps, "codec": codec == "hevc" ? "hevc" : "h264", "system_audio": sysAudio, "mic": micOn, "duration_sec": (sec * 100).rounded() / 100, "video_frames": vf, "audio_samples": af, "mic_samples": mf, "size_bytes": bytes]) }
        else { print(url.path) }
    } catch { die(error.localizedDescription, json) }
}

@main struct HiveRecord {
    static func main() async {
        _ = NSApplication.shared
        let a = Array(CommandLine.arguments.dropFirst()), json = a.contains("--json")
        switch a.first ?? "-h" {
        case "-h", "--help", "help":
            print("hive-record check [--request] [--mic] [--json]\nhive-record list [--json]\nhive-record record [--out PATH] [--display ID] [--window ID] [--app QUERY] [--duration SEC] [--fps N] [--scale 1|2] [--max-width PX] [--no-cursor] [--no-system-audio] [--exclude-self-audio] [--mic] [--mic-device ID] [--codec h264|hevc] [--pidfile PATH] [--stdin-stop] [--json]")
        case "check": await checkPerm(a.contains("--request"), a.contains("--mic"), json)
        case "list": await listSources(json)
        case "record": await record(a, json)
        default: die("Unknown command '\(a.first ?? "")'. Run `hive-record --help`.", json)
        }
    }
}
