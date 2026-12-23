import Foundation

@MainActor
protocol RestBellAudio: AnyObject {
    func scheduleDing(after delay: TimeInterval, onFailure: @escaping () -> Void) throws
    func stopRest()
    func playSetChime()
}

@MainActor
final class RestBell {
    private let audio: any RestBellAudio
    private let now: () -> Date
    private let notify: (TimeInterval, String?) -> Void
    private let cancelNotification: () -> Void
    private var pendingID: UUID?

    init(audio: any RestBellAudio, now: @escaping () -> Date,
         notify: @escaping (TimeInterval, String?) -> Void, cancelNotification: @escaping () -> Void) {
        self.audio = audio
        self.now = now
        self.notify = notify
        self.cancelNotification = cancelNotification
    }

    func schedule(at deadline: Date, exercise: String?) {
        let delay = deadline.timeIntervalSince(now())
        guard delay > 0 else { cancel(); return }

        cancelNotification()
        let id = UUID()
        pendingID = id
        let onFailure = { [weak self] in
            guard let self, pendingID == id else { return }
            pendingID = nil
            audio.stopRest()
            notify(max(1, deadline.timeIntervalSince(now())), exercise)
        }
        do { try audio.scheduleDing(after: delay, onFailure: onFailure) }
        catch { onFailure() }
    }

    func cancel() {
        pendingID = nil
        audio.stopRest()
        cancelNotification()
    }

    func playSetChime() { audio.playSetChime() }
}
