import AVFoundation
#if os(iOS)
import UIKit
#endif

/// Keeps TurboHub (and therefore the embedded Node media proxy and its loopback HTTP servers) running while an
/// external player such as Infuse or SenPlayer is in the foreground.
///
/// iOS suspends a backgrounded app a few seconds after it leaves the screen, which tears down loopback listeners and
/// makes the player report "Server is not responding". An active `.playback` audio session with `.mixWithOthers` and
/// silent PCM keeps the app alive without interrupting the player's own audio. The session is stopped when the player
/// returns a callback or after the maximum handoff duration.
@MainActor
final class PlaybackKeepAlive {
    static let shared = PlaybackKeepAlive()

    private static let maxDuration: TimeInterval = 8 * 60 * 60

    private var silentPlayer: AVAudioPlayer?
    private var stopTask: Task<Void, Never>?
#if os(iOS)
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
#endif
    private var interruptionObserver: NSObjectProtocol?
    private(set) var isActive = false
    private(set) var lastMessage: String?

    private init() {}

    @discardableResult
    func start(reason: String) -> Bool {
        lastMessage = nil
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            lastMessage = "无法激活后台音频会话：\(error.localizedDescription)"
            return false
        }
        if silentPlayer == nil {
            do {
                let player = try AVAudioPlayer(data: Self.silentWAVData())
                player.numberOfLoops = -1
                player.volume = 1
                player.prepareToPlay()
                silentPlayer = player
            } catch {
                lastMessage = "无法创建静音播放器：\(error.localizedDescription)"
                return false
            }
        }
        silentPlayer?.play()
        observeInterruptionsIfNeeded()
#if os(iOS)
        beginBackgroundTask()
#endif
        isActive = true
        scheduleAutoStop()
        return true
    }

    func stop() {
        stopTask?.cancel()
        stopTask = nil
        silentPlayer?.stop()
#if os(iOS)
        endBackgroundTask()
#endif
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
        isActive = false
    }

    private func scheduleAutoStop() {
        stopTask?.cancel()
        stopTask = Task { [weak self] in
            let nanoseconds = UInt64(Self.maxDuration * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.stop() }
        }
    }

#if os(iOS)
    private func beginBackgroundTask() {
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "TurboHub.PlaybackProxy") { [weak self] in
            Task { @MainActor in self?.endBackgroundTask() }
        }
        // Once the app is in the background the audio session keeps it running; the background task only bridges
        // the switch from TurboHub to the player.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            await MainActor.run { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
#endif

    private func observeInterruptionsIfNeeded() {
        guard interruptionObserver == nil else { return }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in self?.handleInterruption(notification) }
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard isActive,
              let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
        if type == .began {
            // Infuse or SenPlayer may activate an exclusive playback session when it starts. Reactivate our mixed
            // session shortly afterwards so the silent audio (and the loopback proxy) keeps running in the background.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                await MainActor.run { self?.reactivateSession() }
            }
        } else if type == .ended {
            reactivateSession()
        }
    }

    private func reactivateSession() {
        guard isActive else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        silentPlayer?.play()
    }

    private static func silentWAVData() -> Data {
        let sampleRate: UInt32 = 8000
        let sampleCount = 8000
        let dataSize = UInt32(sampleCount * 2)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        appendLE(UInt32(36) + dataSize, to: &data)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        appendLE(UInt32(16), to: &data)
        appendLE(UInt16(1), to: &data)
        appendLE(UInt16(1), to: &data)
        appendLE(sampleRate, to: &data)
        appendLE(sampleRate * 2, to: &data)
        appendLE(UInt16(2), to: &data)
        appendLE(UInt16(16), to: &data)
        data.append(contentsOf: Array("data".utf8))
        appendLE(dataSize, to: &data)
        data.append(Data(count: sampleCount * 2))
        return data
    }
}

private func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
    var little = value.littleEndian
    withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
}
