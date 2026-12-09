// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
@preconcurrency import AVFoundation
import Combine
import Foundation

/// Minimal audio player used by Settings to preview the bundled Ori M and Ori F voices.
@MainActor
public final class OrionVoicePreviewController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published public private(set) var isPlaying = false
    @Published public private(set) var activeVoice: OrionVoice?

    private var player: AVAudioPlayer?

    public override init() {
        super.init()
    }

    public func playPreview(for voice: OrionVoice) {
        stop()
        guard let url = voice.previewAudioURL() else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        do {
            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer.delegate = self
            audioPlayer.prepareToPlay()
            if audioPlayer.play() {
                player = audioPlayer
                activeVoice = voice
                isPlaying = true
            }
        } catch {
            stop()
        }
    }

    public func stop() {
        player?.stop()
        player = nil
        activeVoice = nil
        isPlaying = false
    }

    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.stop()
        }
    }
}
#endif
