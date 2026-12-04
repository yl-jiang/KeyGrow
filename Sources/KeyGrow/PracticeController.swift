import AppKit
import Combine
import Foundation
import KeyGrowCore

@MainActor
final class PracticeController: ObservableObject {
    enum Phase: Equatable {
        case typing
        case result
    }

    enum TextGenerationState: Equatable {
        case idle
        case loading
        case failed(String)
    }

    enum CoachingState: Equatable {
        case idle
        case loading
        case loaded(SessionCoaching)
        case failed(String)
    }

    @Published private(set) var mode: PracticeMode = .smart
    @Published private(set) var duration: Int = 60
    /// 本场使用的训练计划（结算后 store 会派生出下一场计划，不影响此值）
    @Published private(set) var sessionPlan: TrainingPlan?
    @Published private(set) var nextPlan: TrainingPlan?
    @Published private(set) var pageText: String = ""
    @Published private(set) var pageOffset: Int = 0
    @Published private(set) var cursor: Int = 0
    @Published private(set) var engineState: TypingEngine.State = .ready
    @Published private(set) var remainingSeconds: Double = 60
    @Published private(set) var liveWPM: Double = 0
    @Published private(set) var liveAccuracy: Double = 0
    @Published private(set) var result: SessionResult?
    @Published private(set) var phase: Phase = .typing
    @Published private(set) var textGenerationState: TextGenerationState = .idle
    @Published private(set) var coachingState: CoachingState = .idle
    @Published var showLiveMetrics: Bool = true
    @Published var focusToken = UUID()
    @Published var errorMessage: String?

    private var store: SessionStore?
    private var llmSettings: LLMSettingsStore?
    private let llmClient = LLMClient()
    private var generationTask: Task<Void, Never>?
    /// 每次生成请求分配新 id，过期响应到达时直接丢弃
    private var generationID = UUID()
    private var coachingTask: Task<Void, Never>?
    private var coachingID = UUID()
    private var activeSource: SmartPracticeSource = .algorithm
    private var activeConfiguration: LLMConfiguration?
    private let soundPlayer = SoundEffectPlayer()
    private var typingSoundEnabled = false
    private var errorSoundEnabled = true
    private var typingSound: TypingSound = .typewriter
    private var errorSound: ErrorSound = .bell
    private var wordOptions: WordOptions = .plain
    private var engine: TypingEngine?
    private var hasSaved = false
    private var fullText: String = ""
    private var textCharacters: [Character] = []
    private var wordRanges: [Range<Int>] = []
    private var pageRange: Range<Int>?
    private var settingsSynced = false
    /// 首个有效击键的时刻（会话开始），结算时作为 startedAt 保存
    private var sessionStartDate: Date?
    private var lastActivityAt: ContinuousClock.Instant?
    private let inactivityPauseAfter: Duration = .seconds(5)
    private var practiceVisible = false
    private var appActive = true

    init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pauseFromSystem() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.resumeFromSystem() }
        }
    }

    func attach(_ store: SessionStore, llmSettings: LLMSettingsStore) {
        self.store = store
        self.llmSettings = llmSettings
        activeSource = llmSettings.smartSource
        activeConfiguration = llmSettings.configuration
        if !settingsSynced {
            sessionPlan = store.loadLatestPlan()
        }
    }

    func syncSettings(
        defaultDuration: Int,
        showLiveMetrics: Bool,
        typingSoundEnabled: Bool,
        typingSound: TypingSound,
        errorSoundEnabled: Bool,
        errorSound: ErrorSound,
        wordOptions: WordOptions
    ) {
        let optionsChanged = settingsSynced && self.wordOptions != wordOptions
        let source = llmSettings?.smartSource ?? activeSource
        let configuration = llmSettings?.configuration ?? activeConfiguration
        let generationSourceChanged = settingsSynced && (source != activeSource || configuration != activeConfiguration)
        self.showLiveMetrics = showLiveMetrics
        self.typingSoundEnabled = typingSoundEnabled
        self.typingSound = typingSound
        self.errorSoundEnabled = errorSoundEnabled
        self.errorSound = errorSound
        self.wordOptions = wordOptions
        self.activeSource = source
        self.activeConfiguration = configuration
        if typingSoundEnabled {
            soundPlayer.prepare(typingSound)
            if errorSoundEnabled {
                soundPlayer.prepareError(errorSound)
            }
        }
        if !settingsSynced {
            settingsSynced = true
            duration = max(60, defaultDuration)
            sessionPlan = store?.loadLatestPlan() ?? sessionPlan
            begin(keepText: false)
        } else if optionsChanged || generationSourceChanged {
            begin(keepText: false)
        }
    }

    // MARK: - 会话控制

    func setMode(_ newMode: PracticeMode) {
        guard newMode != mode else { return }
        mode = newMode
        begin(keepText: false)
    }

    func setDuration(_ newDuration: Int) {
        let normalized = max(60, newDuration)
        guard normalized != duration else { return }
        duration = normalized
        begin(keepText: false)
    }

    /// Cmd+R / 重开按钮：同模式同时长重新生成文本。
    func restart() {
        begin(keepText: false)
    }

    /// 结算页"继续智能练习"：以最新派生的计划生成新文本。
    func continueSmart() {
        mode = .smart
        sessionPlan = store?.latestPlan ?? sessionPlan
        begin(keepText: false)
    }

    /// 结算页"同文重试"：不换词、不重复保存旧结果。
    func retrySameText() {
        begin(keepText: true)
    }

    private func begin(keepText: Bool) {
        generationTask?.cancel()
        generationTask = nil
        generationID = UUID()
        coachingTask?.cancel()
        coachingTask = nil
        coachingID = UUID()
        coachingState = .idle
        textGenerationState = .idle
        errorMessage = nil
        // 同文重试必须直接复用已有文本，不请求网络
        if keepText, !textCharacters.isEmpty {
            startSession(text: fullText)
            return
        }
        sessionPlan = mode == .smart ? (store?.latestPlan ?? sessionPlan) : nil
        if mode == .smart, activeSource == .llm {
            beginLLMGeneration(plan: sessionPlan)
        } else {
            startSession(text: makeText())
        }
    }

    private func startSession(text: String) {
        fullText = text
        textCharacters = Array(text)
        wordRanges = computeWordRanges(textCharacters)
        engine = TypingEngine(targetText: fullText, timeLimit: .seconds(duration))
        hasSaved = false
        result = nil
        sessionStartDate = nil
        lastActivityAt = nil
        phase = .typing
        pageRange = nil
        syncPublished(now: ContinuousClock.now)
        refreshPage()
        requestFocus()
    }

    /// LLM 生成期间 engine=nil、pageText 清空；result phase 保留旧 result 供失败后返回。
    private func beginLLMGeneration(plan: TrainingPlan?) {
        guard let configuration = activeConfiguration else {
            failGeneration("尚未配置 LLM 服务，请在设置中完成配置或改用算法。")
            return
        }
        let requestID = UUID()
        generationID = requestID
        engine = nil
        pageText = ""
        pageOffset = 0
        cursor = 0
        textGenerationState = .loading
        let recentSessions: [SessionSnapshot]
        do {
            recentSessions = try store?.recentSnapshots(limit: LLMPracticePromptBuilder.sessionWindow) ?? []
        } catch {
            failGeneration("读取历史练习数据失败：\(error.localizedDescription)")
            return
        }
        let prompt = LLMPracticePromptBuilder().makePrompt(
            currentResult: phase == .result ? result : nil,
            recentSessions: recentSessions,
            plan: plan,
            duration: duration,
            options: wordOptions
        )
        let requestDuration = duration
        let requestOptions = wordOptions
        let targetCharacters = plan?.targetCharacters ?? []
        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await llmClient.complete(
                    configuration: configuration,
                    systemPrompt: prompt.systemPrompt,
                    userPrompt: prompt.userPrompt,
                    maxTokens: prompt.maxTokens
                )
                let text = try LLMPracticeTextParser.parse(
                    content,
                    duration: requestDuration,
                    options: requestOptions,
                    targetCharacters: targetCharacters
                )
                guard !Task.isCancelled, generationID == requestID else { return }
                textGenerationState = .idle
                startSession(text: text)
            } catch is CancellationError {
                return
            } catch let error as URLError where error.code == .cancelled {
                return
            } catch {
                guard generationID == requestID else { return }
                failGeneration(error.localizedDescription)
            }
        }
    }

    private func failGeneration(_ message: String) {
        textGenerationState = .failed(message)
        if phase == .result {
            errorMessage = message
        }
    }

    /// 取消进行中的 LLM 生成；result phase 回到 result 且不弹 alert。
    func cancelTextGeneration() {
        generationTask?.cancel()
        generationTask = nil
        generationID = UUID()
        switch phase {
        case .result:
            textGenerationState = .idle
        case .typing:
            textGenerationState = .failed("已取消生成。可重试或在设置中改用算法。")
        }
    }

    func retryCoaching() {
        guard phase == .result, let result, mode == .smart, activeSource == .llm else { return }
        beginCoaching(for: result)
    }

    private func beginCoaching(for result: SessionResult) {
        coachingTask?.cancel()
        let requestID = UUID()
        coachingID = requestID
        coachingState = .loading
        guard let configuration = activeConfiguration else {
            coachingState = .failed("尚未配置 LLM 服务，无法生成训练建议。")
            return
        }
        let recentSessions: [SessionSnapshot]
        do {
            recentSessions = try store?.recentSnapshots(limit: LLMPracticePromptBuilder.sessionWindow) ?? []
        } catch {
            coachingState = .failed("读取历史练习数据失败：\(error.localizedDescription)")
            return
        }
        let prompt = LLMCoachingPromptBuilder().makePrompt(
            currentResult: result,
            recentSessions: recentSessions,
            nextPlan: nextPlan
        )
        coachingTask = Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await llmClient.complete(
                    configuration: configuration,
                    systemPrompt: prompt.systemPrompt,
                    userPrompt: prompt.userPrompt,
                    maxTokens: prompt.maxTokens
                )
                let coaching = try LLMCoachingParser.parse(content)
                guard !Task.isCancelled, coachingID == requestID else { return }
                coachingState = .loaded(coaching)
            } catch is CancellationError {
                return
            } catch let error as URLError where error.code == .cancelled {
                return
            } catch {
                guard coachingID == requestID else { return }
                coachingState = .failed(error.localizedDescription)
            }
        }
    }

    private func makeText() -> String {
        let count = max(220, Int((Double(duration) / 60 * 220).rounded(.up)))
        let seed = UInt64(Date.now.timeIntervalSince1970 * 1000) ^ UInt64.random(in: .min ... .max)
        let generator = WordGenerator(seed: seed)
        let targets = mode == .smart ? (sessionPlan?.targetCharacters ?? []) : []
        let ratio = mode == .smart ? (sessionPlan?.targetRatio ?? 0.1) : 0
        let level = sessionPlan?.level ?? .beginner
        return generator.makeWords(
            count: count,
            targetCharacters: targets,
            targetRatio: ratio,
            level: level,
            options: wordOptions
        ).joined(separator: " ")
    }

    // MARK: - 输入事件（由 InputCapture 在主线程回调）

    func handleInsert(_ string: String) {
        guard phase == .typing, let engine else { return }
        let now = ContinuousClock.now
        resumeForInput(at: now)
        let previousCounts = engine.liveCounts
        engine.insert(string, at: now)
        let counts = engine.liveCounts
        if counts.total > previousCounts.total {
            lastActivityAt = now
            playTypingSound(isError: counts.errors > previousCounts.errors)
        }
        afterInput()
    }

    func handleDelete() {
        guard phase == .typing, let engine else { return }
        let now = ContinuousClock.now
        resumeForInput(at: now)
        let previousCursor = engine.cursor
        engine.deleteBackward(at: now)
        if engine.cursor != previousCursor {
            lastActivityAt = now
            playTypingSound()
        }
        afterInput()
    }

    private func playTypingSound(isError: Bool = false) {
        guard typingSoundEnabled else { return }
        if isError && errorSoundEnabled, soundPlayer.playError(errorSound) { return }
        soundPlayer.play(typingSound)
    }

    func actualCharacter(at position: Int) -> Character? {
        engine?.actualCharacter(at: position)
    }

    func errorCount(at position: Int) -> Int {
        engine?.errorCount(at: position) ?? 0
    }

    private func afterInput() {
        if let engine, sessionStartDate == nil, engine.state == .running {
            sessionStartDate = Date()
        }
        syncPublished(now: ContinuousClock.now)
        if engine?.state == .finished {
            finalize()
        }
    }

    /// Timer 每 100ms 驱动；有效时间始终以 ContinuousClock 为准。
    func tick() {
        guard phase == .typing, let engine else { return }
        let now = ContinuousClock.now
        if engine.state == .running,
           let lastActivityAt,
           now - lastActivityAt >= inactivityPauseAfter {
            engine.pause(at: now)
        }
        engine.timeoutIfNeeded(at: now)
        syncPublished(now: now)
        if engine.state == .finished {
            finalize()
        }
    }

    private func syncPublished(now: ContinuousClock.Instant) {
        guard let engine else { return }
        cursor = engine.cursor
        engineState = engine.state
        let elapsed = engine.effectiveElapsed(at: now)
        remainingSeconds = max(0, Double(duration) - PracticeSession.seconds(elapsed))
        let minutes = PracticeSession.seconds(elapsed) / 60
        liveWPM = minutes > 0 ? Double(cursor) / 5 / minutes : 0
        let counts = engine.liveCounts
        liveAccuracy = counts.total > 0 ? Double(counts.correct) / Double(counts.total) : 1
        refreshPage()
    }

    /// 结果只生成/保存一次；ready 无输入的场次不落盘。
    private func finalize() {
        guard let engine, let sessionResult = engine.result, !hasSaved else { return }
        hasSaved = true
        result = sessionResult
        phase = .result
        nextPlan = store?.latestPlan
        guard sessionResult.metrics.totalKeystrokes > 0 else { return }
        do {
            try store?.save(
                result: sessionResult,
                plan: sessionPlan,
                mode: mode,
                timeLimit: .seconds(duration),
                startedAt: sessionStartDate ?? Date()
            )
            nextPlan = store?.latestPlan
        } catch {
            errorMessage = "保存练习结果失败：\(error.localizedDescription)"
        }
        if mode == .smart, activeSource == .llm {
            beginCoaching(for: sessionResult)
        }
    }

    /// 清空数据后的重置：丢弃旧计划并开始无目标新练习，不影响默认设置。
    func resetAfterClear() {
        sessionPlan = nil
        nextPlan = nil
        begin(keepText: false)
    }

    /// 离开练习页暂停计时；回到页面只恢复焦点，等下次有效输入再继续。
    /// ready/result 状态不受影响。
    func setPracticeVisible(_ visible: Bool) {
        practiceVisible = visible
        if visible {
            restoreFocusForPausedSession()
            requestFocus()
        } else {
            pauseRunningSession()
        }
    }

    // MARK: - 焦点与系统暂停

    func requestFocus() {
        focusToken = UUID()
    }

    private func pauseFromSystem() {
        appActive = false
        pauseRunningSession()
    }

    private func resumeFromSystem() {
        appActive = true
        restoreFocusForPausedSession()
    }

    private func pauseRunningSession() {
        guard phase == .typing, let engine, engine.state == .running else { return }
        engine.pause(at: ContinuousClock.now)
        syncPublished(now: ContinuousClock.now)
    }

    private func resumeForInput(at instant: ContinuousClock.Instant) {
        guard practiceVisible, appActive, engine?.state == .paused else { return }
        engine?.resume(at: instant)
    }

    private func restoreFocusForPausedSession() {
        guard practiceVisible, appActive, phase == .typing, engine?.state == .paused else { return }
        requestFocus()
    }

    // MARK: - 分页

    private func refreshPage() {
        let maximumCharactersPerPage = 360
        guard !wordRanges.isEmpty else { pageText = ""; pageOffset = 0; return }
        if let range = pageRange, cursor >= range.lowerBound, cursor < range.upperBound {
            // 当前页仍包含光标，保持稳定不翻页
        } else {
            let currentWord = wordIndex(containing: cursor)
            let startWord = max(0, min(currentWord, wordRanges.count - 1) - 2)
            let startIndex = wordRanges[startWord].lowerBound
            var endWord = startWord
            var upper = startIndex
            while endWord < wordRanges.count {
                let lastWordEnd = wordRanges[endWord].upperBound
                let candidate = min(textCharacters.count, lastWordEnd + 1)
                if candidate - startIndex > maximumCharactersPerPage, endWord > startWord { break }
                upper = candidate
                endWord += 1
            }
            pageRange = startIndex..<upper
        }
        if let range = pageRange {
            pageOffset = range.lowerBound
            pageText = String(textCharacters[range])
        }
    }

    private func wordIndex(containing position: Int) -> Int {
        var low = 0, high = wordRanges.count - 1
        while low < high {
            let mid = (low + high) / 2
            if position < wordRanges[mid].lowerBound { high = mid } else { low = mid + 1 }
        }
        return max(0, low - (position < wordRanges[low].lowerBound ? 1 : 0))
    }

    private func computeWordRanges(_ characters: [Character]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var start: Int? = nil
        for (index, ch) in characters.enumerated() {
            if ch == " " {
                if let s = start { ranges.append(s..<index); start = nil }
            } else if start == nil {
                start = index
            }
        }
        if let s = start { ranges.append(s..<characters.count) }
        return ranges
    }
}
