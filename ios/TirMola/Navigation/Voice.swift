import AVFoundation

/// Türkçe sesli tarif. Müzik ve radyo konuşurken kısılır, bitince geri açılır.
@MainActor
final class Voice {
    var isMuted = UserDefaults.standard.bool(forKey: "voiceMuted") {
        didSet {
            UserDefaults.standard.set(isMuted, forKey: "voiceMuted")
            if isMuted { speaker.stop() }
        }
    }
    private let speaker = Speaker()

    func say(_ text: String) {
        DebugLog.mark("ses: \(text)")
        if !isMuted { speaker.say(text) }
    }
    func stop() { speaker.stop() }
}

/// Ses oturumunu açmak ve sesi yüklemek ana iş parçacığını saniyelerce tutabildiği için her şey kendi sıralı kuyruğunda yapılır.
/// `@unchecked Sendable`: bütün alanlara yalnızca `queue` üzerinden erişilir.
private final class Speaker: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "voice", qos: .userInitiated)
    private lazy var synthesizer: AVSpeechSynthesizer = { let s = AVSpeechSynthesizer(); s.delegate = self; return s }()
    /// Telefonda yüklü en iyi Türkçe ses.
    private lazy var voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "tr-TR" }.max { $0.quality.rawValue < $1.quality.rawValue }
        ?? AVSpeechSynthesisVoice(language: "tr-TR")
    /// Son cümlenin numarası: kesilen eski cümle, yenisi konuşurken oturumu kapatmasın.
    private var number = 0
    private var active = false

    func say(_ text: String) {
        queue.async { [self] in
            number += 1
            // Yeni tarif eskisinin yerine geçer: geç kalmış cümle yanlış yola sokar.
            if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
            if !active {
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                active = (try? session.setActive(true)) != nil
            }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        queue.async { [self] in
            number += 1
            if active { synthesizer.stopSpeaking(at: .immediate) }
            release()
        }
    }

    private func release() {
        guard active else { return }
        active = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        queue.async { [self] in
            let finished = number
            queue.asyncAfter(deadline: .now() + 0.3) { [self] in if number == finished { release() } }
        }
    }
}
