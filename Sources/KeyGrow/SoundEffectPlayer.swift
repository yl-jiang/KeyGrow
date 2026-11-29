import AVFoundation

enum TypingSound: String, CaseIterable, Identifiable, Sendable {
    case typewriter
    case mxBlue = "mx-blue"
    case cherryBrown = "cherry-brown"
    case cherryRed = "cherry-red"
    case topre

    var id: String { rawValue }

    var title: String {
        switch self {
        case .typewriter: "打字机"
        case .mxBlue: "青轴"
        case .cherryBrown: "茶轴"
        case .cherryRed: "红轴"
        case .topre: "静电容"
        }
    }

    var detail: String {
        switch self {
        case .typewriter: "经典打字机的短促敲击与金属回弹"
        case .mxBlue: "Cherry MX Blue，清晰脆亮的段落点击"
        case .cherryBrown: "Cherry Brown PBT，温和扎实的段落感"
        case .cherryRed: "Cherry Red，干净利落的线性敲击"
        case .topre: "Topre，低沉圆润的橡胶碗回弹"
        }
    }

    var variantCount: Int {
        switch self {
        case .typewriter: 1
        case .mxBlue: 6
        case .cherryBrown, .cherryRed, .topre: 4
        }
    }
}

enum ErrorSound: String, CaseIterable, Identifiable, Sendable {
    case bell = "error-bell"
    case basso = "Basso"
    case glass = "Glass"
    case ping = "Ping"
    case pop = "Pop"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bell: "铃声"
        case .basso: "低沉"
        case .glass: "玻璃"
        case .ping: "清亮"
        case .pop: "轻快"
        }
    }
}

@MainActor
final class SoundEffectPlayer {
    private var sampleData: [TypingSound: [Data]] = [:]
    private var nextVariant: [TypingSound: Int] = [:]
    private var activePlayers: [AVAudioPlayer] = []
    private var errorData: [ErrorSound: Data] = [:]
    private var warmupPlayers: [TypingSound: AVAudioPlayer] = [:]
    private var warmupErrorPlayers: [ErrorSound: AVAudioPlayer] = [:]

    /// 提前初始化音频链路，避免首个输入事件承担 AVAudioPlayer 冷启动。
    func prepare(_ effect: TypingSound) {
        guard warmupPlayers[effect] == nil,
              let sample = samples(for: effect)?.first,
              let player = Self.preparedPlayer(with: sample) else { return }
        warmupPlayers[effect] = player
    }

    func prepareError(_ effect: ErrorSound) {
        guard warmupErrorPlayers[effect] == nil,
              let data = data(for: effect),
              let player = Self.preparedPlayer(with: data) else { return }
        warmupErrorPlayers[effect] = player
    }

    @discardableResult
    func play(_ effect: TypingSound, volume: Float = 0.75) -> Bool {
        guard let samples = samples(for: effect), !samples.isEmpty else { return false }
        let index = nextVariant[effect] ?? 0
        nextVariant[effect] = (index + 1) % samples.count
        return play(samples[index], volume: volume)
    }

    @discardableResult
    func playError(_ effect: ErrorSound) -> Bool {
        guard let data = data(for: effect) else { return false }
        return play(data, volume: 0.35)
    }

    private func data(for effect: ErrorSound) -> Data? {
        if errorData[effect] == nil {
            let url = effect == .bell
                ? Bundle.module.url(forResource: effect.rawValue, withExtension: "wav")
                : URL(fileURLWithPath: "/System/Library/Sounds/\(effect.rawValue).aiff")
            if let url {
                errorData[effect] = try? Data(contentsOf: url)
            }
        }
        return errorData[effect]
    }

    private static func preparedPlayer(with data: Data) -> AVAudioPlayer? {
        guard let player = try? AVAudioPlayer(data: data), player.prepareToPlay() else { return nil }
        player.volume = 0
        guard player.play() else { return nil }
        return player
    }

    private func play(_ data: Data, volume: Float) -> Bool {
        do {
            let player = try AVAudioPlayer(data: data)
            player.volume = volume
            player.prepareToPlay()
            activePlayers.removeAll { !$0.isPlaying }
            activePlayers.append(player)
            if !player.play() {
                activePlayers.removeAll { $0 === player }
                return false
            }
            return true
        } catch {
            return false
        }
    }

    private func samples(for effect: TypingSound) -> [Data]? {
        if let cached = sampleData[effect] { return cached }
        let loaded = (1...effect.variantCount).compactMap { index -> Data? in
            guard let url = Bundle.module.url(
                forResource: "\(effect.rawValue)-\(index)",
                withExtension: "wav"
            ) else { return nil }
            return try? Data(contentsOf: url)
        }
        guard loaded.count == effect.variantCount else { return nil }
        sampleData[effect] = loaded
        return loaded
    }
}
