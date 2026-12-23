import AVFoundation

extension RestBell {
    static func live() -> RestBell {
        RestBell(audio: SetChime(), now: Date.init, notify: RestNotifier.schedule, cancelNotification: RestNotifier.cancel)
    }
}

/// Shares the playback session between the short set chime and the rest alarm.
@MainActor
final class SetChime: NSObject, RestBellAudio, AVAudioPlayerDelegate {
    private enum PlaybackError: Error { case couldNotStart }
    private var silence: AVAudioPlayer?
    private var ding: AVAudioPlayer?
    private var chime: AVAudioPlayer?
    private var restFailure: (() -> Void)?
    private var hasPlaybackSession = false
    private let session = AVAudioSession.sharedInstance()
    private var interruptionObserver: (any NSObjectProtocol)?

    override init() {
        super.init()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.interrupted() }
        }
    }

    isolated deinit {
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        chime?.stop()
        chime = nil
        stopRest()
    }

    func scheduleDing(after delay: TimeInterval, onFailure: @escaping () -> Void) throws {
        let uptime = ProcessInfo.processInfo.systemUptime
        ding?.stop()
        try activatePlayback()
        let player = try AVAudioPlayer(data: Self.dingSound)
        player.delegate = self
        ding = player
        restFailure = onFailure
        if silence?.isPlaying != true {
            let loop = try AVAudioPlayer(data: Self.silentSound)
            loop.numberOfLoops = -1
            loop.delegate = self
            silence = loop
            guard loop.play() else { throw PlaybackError.couldNotStart }
        }
        guard let silence, player.prepareToPlay() else { throw PlaybackError.couldNotStart }
        let remaining = delay - (ProcessInfo.processInfo.systemUptime - uptime)
        let started = remaining > 0 ? player.play(atTime: silence.deviceCurrentTime + remaining) : player.play()
        guard started else { throw PlaybackError.couldNotStart }
    }

    func stopRest() {
        restFailure = nil
        ding?.stop()
        silence?.stop()
        ding = nil
        silence = nil
        deactivateIfIdle()
    }

    func playSetChime() {
        do {
            try activatePlayback()
            let player = try AVAudioPlayer(data: Self.setSound)
            player.delegate = self
            chime?.stop()
            chime = player
            guard player.play() else { throw PlaybackError.couldNotStart }
        } catch {
            chime = nil
            deactivateIfIdle()
        }
    }

    private var sessionMatchesPlayback: Bool {
        session.category == .playback && session.mode == .default && session.categoryOptions == .mixWithOthers
    }

    private func activatePlayback() throws {
        if hasPlaybackSession, sessionMatchesPlayback, silence?.isPlaying == true || chime?.isPlaying == true { return }
        try session.setCategory(.playback, mode: .default, options: .mixWithOthers)
        try session.setActive(true)
        hasPlaybackSession = true
    }

    private func deactivateIfIdle() {
        guard hasPlaybackSession, silence == nil, ding == nil, chime == nil else { return }
        hasPlaybackSession = false
        // Voice features use their own audio session category or mode.
        if sessionMatchesPlayback { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
    }

    private func interrupted() {
        chime?.stop()
        chime = nil
        restFailure?()
        deactivateIfIdle()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        complete(ObjectIdentifier(player), successfully: flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        complete(ObjectIdentifier(player), successfully: false)
    }

    private nonisolated func complete(_ id: ObjectIdentifier, successfully: Bool) {
        Task { @MainActor in
            if silence.map(ObjectIdentifier.init) == id {
                restFailure?()
            } else if ding.map(ObjectIdentifier.init) == id {
                if successfully { stopRest() }
                else { restFailure?() }
            } else if chime.map(ObjectIdentifier.init) == id {
                chime = nil
                deactivateIfIdle()
            }
        }
    }

    private static let silentSound = tone(frequency: 0, volume: 0, duration: 1)
    private static let dingSound = tone(frequency: 880, volume: 0.45, duration: 0.55)
    private static let setSound = tone(frequency: 660, volume: 0.20, duration: 0.12)

    /// A mono PCM WAV. A short attack and decaying envelope keep the tones click-free.
    private static func tone(frequency: Double, volume: Double, duration: TimeInterval) -> Data {
        let sampleRate: UInt32 = 22_050
        let sampleCount = Int(Double(sampleRate) * duration)
        let byteCount = UInt32(sampleCount * MemoryLayout<Int16>.size)
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        text("RIFF"); append(36 + byteCount); text("WAVE")
        text("fmt "); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(sampleRate); append(sampleRate * 2); append(UInt16(2)); append(UInt16(16))
        text("data"); append(byteCount)
        for index in 0..<sampleCount {
            let time = Double(index) / Double(sampleRate)
            let envelope = min(1, time / 0.01) * pow(1 - time / duration, 2)
            let wave = sin(2 * .pi * frequency * time) + 0.3 * sin(4 * .pi * frequency * time)
            append(Int16(Double(Int16.max) * volume * envelope * wave))
        }
        return data
    }
}
