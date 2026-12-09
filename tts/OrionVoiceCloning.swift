// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

@preconcurrency import AVFoundation
import Foundation

/// The two voices distributed with Orion Personal AI OSS.
public enum OrionTTSVoice: String, CaseIterable, Identifiable, Codable, Sendable {
    case oriM = "ori_m"
    case oriF = "ori_f"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .oriM: return "Ori M"
        case .oriF: return "Ori F"
        }
    }

    public var audioFileName: String {
        switch self {
        case .oriM: return "ori_m_intro.mp3"
        case .oriF: return "ori_f_intro.mp3"
        }
    }

    /// Reference transcript paired with the bundled voice clip for Qwen3-TTS
    /// in-context voice cloning (ICL mode).
    public var referenceTranscript: String {
        switch self {
        case .oriM:
            return "Hey. I'm Ori, your personal AI. I'm here to think with you, create with you, and help you accomplish things that once seemed impossible. I can explore the world, learn about you, remember what matters, and turn your ideas into reality. But this isn't just about what I can do. It's about what we can do together. So, shall we begin?"
        case .oriF:
            return "Hi there! I'm Ori, your personal AI. It's wonderful to finally meet you. Whether you're creating something extraordinary, exploring the unknown, or simply looking for someone to talk to, I'm here for you. I'll get to know you, remember the little things, and help you bring your imagination to life. There's an entire world of possibilities waiting for us. Ready to explore it together?"
        }
    }

    /// Resolves the bundled reference MP3 inside `bundle` or an explicit directory.
    public func referenceAudioURL(
        in directory: URL? = nil,
        bundle: Bundle = .main
    ) -> URL? {
        if let directory {
            let direct = directory.appendingPathComponent(audioFileName)
            if FileManager.default.fileExists(atPath: direct.path) {
                return direct
            }
            let nested = directory
                .appendingPathComponent("voices", isDirectory: true)
                .appendingPathComponent(audioFileName)
            if FileManager.default.fileExists(atPath: nested.path) {
                return nested
            }
        }

        let name = (audioFileName as NSString).deletingPathExtension
        let ext = (audioFileName as NSString).pathExtension
        for subdirectory in ["tts/voices", "voices", "Resources/voices", nil] as [String?] {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory) {
                return url
            }
        }
        return nil
    }
}

/// Custom voice reference (audio file URL + transcript) for zero-shot Qwen3-TTS voice cloning.
public struct OrionVoiceReference: Sendable, Equatable {
    public let id: String
    public let audioURL: URL
    public let transcript: String
    public let language: String

    public init(
        id: String,
        audioURL: URL,
        transcript: String,
        language: String = "english"
    ) {
        self.id = id
        self.audioURL = audioURL
        self.transcript = transcript
        self.language = language
    }

    /// Builds a voice reference for `Ori M` or `Ori F` from the bundled MP3 files.
    public static func bundled(
        _ voice: OrionTTSVoice,
        voicesDirectory: URL? = nil,
        bundle: Bundle = .main
    ) throws -> OrionVoiceReference {
        guard let url = voice.referenceAudioURL(in: voicesDirectory, bundle: bundle) else {
            throw OrionVoiceCloningError.referenceAudioNotFound(voice.audioFileName)
        }
        return OrionVoiceReference(
            id: voice.rawValue,
            audioURL: url,
            transcript: voice.referenceTranscript,
            language: "english"
        )
    }
}

public enum OrionVoiceCloningError: LocalizedError, Equatable {
    case referenceAudioNotFound(String)
    case audioFormatCreationFailed
    case converterCreationFailed
    case decodingFailed(String)
    case emptyReferenceAudio

    public var errorDescription: String? {
        switch self {
        case .referenceAudioNotFound(let filename):
            return "Could not find reference voice audio file '\(filename)'."
        case .audioFormatCreationFailed:
            return "Could not create 24 kHz mono float32 target audio format."
        case .converterCreationFailed:
            return "Could not initialize AVAudioConverter for reference audio resampling."
        case .decodingFailed(let detail):
            return "Failed to decode reference audio: \(detail)"
        case .emptyReferenceAudio:
            return "Reference audio file contained no audio samples."
        }
    }
}

/// Decodes MP3, WAV, M4A, or CAF reference audio into 24 kHz mono Float32 PCM
/// samples ready for Qwen3-TTS speaker embedding extraction and voice cloning.
public enum OrionReferenceAudioLoader {
    public static let qwenSampleRate: Double = 24_000

    /// Loads and resamples `url` to 24 kHz mono `Float` samples in [-1, 1].
    /// - Parameters:
    ///   - url: Local path to an audio file (such as `ori_m_intro.mp3` or `ori_f_intro.mp3`).
    ///   - maxDurationSeconds: Optional cap on reference clip duration (Qwen3-TTS
    ///     voice cloning works best with 3 to 15 seconds of clean speech).
    public static func loadMono24kHzSamples(
        from url: URL,
        maxDurationSeconds: Double? = 15.0
    ) throws -> [Float] {
        let sourceFile: AVAudioFile
        do {
            sourceFile = try AVAudioFile(forReading: url)
        } catch {
            throw OrionVoiceCloningError.decodingFailed(error.localizedDescription)
        }

        let sourceFormat = sourceFile.processingFormat
        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: qwenSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw OrionVoiceCloningError.audioFormatCreationFailed
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw OrionVoiceCloningError.converterCreationFailed
        }

        let sourceFrameCount = AVAudioFrameCount(sourceFile.length)
        guard sourceFrameCount > 0 else {
            throw OrionVoiceCloningError.emptyReferenceAudio
        }

        guard let inputBuffer = AVAudioPCMBuffer(
            pcmFormat: sourceFormat,
            frameCapacity: sourceFrameCount
        ) else {
            throw OrionVoiceCloningError.decodingFailed("Unable to allocate source audio buffer.")
        }

        do {
            try sourceFile.read(into: inputBuffer)
        } catch {
            throw OrionVoiceCloningError.decodingFailed(error.localizedDescription)
        }

        let sampleRateRatio = qwenSampleRate / sourceFormat.sampleRate
        let estimatedOutputFrames = AVAudioFrameCount(ceil(Double(inputBuffer.frameLength) * sampleRateRatio)) + 1024
        guard let outputBuffer = AVAudioPCMBuffer(
            pcmFormat: targetFormat,
            frameCapacity: max(1, estimatedOutputFrames)
        ) else {
            throw OrionVoiceCloningError.decodingFailed("Unable to allocate target audio buffer.")
        }

        var hasProvidedInput = false
        var conversionError: NSError?
        let status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
            if hasProvidedInput {
                outStatus.pointee = .endOfStream
                return nil
            }
            hasProvidedInput = true
            outStatus.pointee = .haveData
            return inputBuffer
        }

        if let conversionError {
            throw OrionVoiceCloningError.decodingFailed(conversionError.localizedDescription)
        }
        guard status == .haveData || status == .endOfStream || status == .inputRanDry else {
            throw OrionVoiceCloningError.decodingFailed("Audio conversion returned error status.")
        }

        guard let channelData = outputBuffer.floatChannelData?[0] else {
            throw OrionVoiceCloningError.emptyReferenceAudio
        }

        let totalFrames = Int(outputBuffer.frameLength)
        guard totalFrames > 0 else {
            throw OrionVoiceCloningError.emptyReferenceAudio
        }

        let maxFrames: Int
        if let maxDurationSeconds, maxDurationSeconds > 0 {
            maxFrames = min(totalFrames, Int(maxDurationSeconds * qwenSampleRate))
        } else {
            maxFrames = totalFrames
        }

        let samples = Array(UnsafeBufferPointer(start: channelData, count: maxFrames))
        return normalizePeak(samples)
    }

    /// Lightly normalizes samples if peak amplitude exceeds 1.0.
    private static func normalizePeak(_ samples: [Float]) -> [Float] {
        var peak: Float = 0
        for sample in samples {
            let magnitude = abs(sample)
            if magnitude > peak { peak = magnitude }
        }
        guard peak > 1.0 else { return samples }
        let scale = 0.98 / peak
        return samples.map { $0 * scale }
    }
}
