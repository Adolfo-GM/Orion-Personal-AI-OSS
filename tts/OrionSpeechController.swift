// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

@preconcurrency import AVFoundation
import Combine
import Foundation

/// Pluggable text-to-speech backend protocol.
public protocol OrionTTSEngine: Sendable {
    /// Synthesizes `text` in `voice` and returns a temporary playable audio file URL.
    func synthesize(text: String, voice: OrionTTSVoice) async throws -> URL
}

public enum OrionSpeechPlaybackError: LocalizedError, Equatable {
    case playbackFailed
    case engineUnavailable

    public var errorDescription: String? {
        switch self {
        case .playbackFailed:
            return "Could not play the synthesized audio."
        case .engineUnavailable:
            return "No text-to-speech engine is configured."
        }
    }
}

/// Lightweight playback controller that coordinates synthesis via an
/// `OrionTTSEngine` and plays the resulting WAV file through `AVAudioPlayer`.
@MainActor
public final class OrionSpeechController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published public private(set) var activeMessageID: UUID?
    @Published public private(set) var isGenerating = false
    @Published public private(set) var isPlaying = false
    @Published public var errorMessage: String?

    private let ttsEngine: (any OrionTTSEngine)?
    private var player: AVAudioPlayer?
    private var currentAudioURL: URL?
    private var generationTask: Task<Void, Never>?
    private var runID = 0

    public init(ttsEngine: (any OrionTTSEngine)? = OrionQwen3TTSEngine()) {
        self.ttsEngine = ttsEngine
        super.init()
    }

    public var isVisible: Bool {
        activeMessageID != nil || isGenerating || isPlaying || errorMessage != nil
    }

    public func speak(messageID: UUID, text: String, voice: OrionTTSVoice) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        generationTask?.cancel()
        stopPlayback(clearVisibleState: false)
        runID += 1
        let activeRun = runID

        activeMessageID = messageID
        isGenerating = true
        errorMessage = nil

        let engine = self.ttsEngine
        generationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                guard let engine else { throw OrionSpeechPlaybackError.engineUnavailable }
                let audioURL = try await engine.synthesize(text: trimmed, voice: voice)
                guard !Task.isCancelled, self.runID == activeRun else {
                    try? FileManager.default.removeItem(at: audioURL)
                    return
                }
                self.currentAudioURL = audioURL
                try self.playAudio(at: audioURL)
            } catch is CancellationError {
                if self.runID == activeRun { self.clear() }
            } catch {
                guard self.runID == activeRun else { return }
                self.clear()
                self.errorMessage = error.localizedDescription
            }
        }
    }

    public func dismiss() {
        generationTask?.cancel()
        generationTask = nil
        stopPlayback(clearVisibleState: true)
    }

    private func playAudio(at url: URL) throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        #endif

        let audioPlayer = try AVAudioPlayer(contentsOf: url)
        audioPlayer.delegate = self
        guard audioPlayer.play() else {
            throw OrionSpeechPlaybackError.playbackFailed
        }
        player = audioPlayer
        isGenerating = false
        isPlaying = true
    }

    private func stopPlayback(clearVisibleState: Bool) {
        runID += 1
        player?.stop()
        player = nil
        removeCurrentAudioFile()
        isPlaying = false
        if clearVisibleState { clear() }
    }

    private func clear() {
        activeMessageID = nil
        isGenerating = false
        isPlaying = false
        errorMessage = nil
        player = nil
        removeCurrentAudioFile()
    }

    private func removeCurrentAudioFile() {
        guard let currentAudioURL else { return }
        try? FileManager.default.removeItem(at: currentAudioURL)
        self.currentAudioURL = nil
    }

    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.clear()
            if !flag {
                self?.errorMessage = OrionSpeechPlaybackError.playbackFailed.localizedDescription
            }
        }
    }
}
