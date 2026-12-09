// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import Foundation
import Metal

#if canImport(MLX) && canImport(Qwen3TTS)
import MLX
import Qwen3TTS
#endif

public enum OrionQwen3TTSError: LocalizedError, Equatable {
    case emptyText
    case unsupportedGPU
    case modelNotFound
    case voicePromptNotFound(String)
    case qwenRuntimeNotLinked
    case invalidAudio
    case emptyAudio
    case audioTooLong

    public var errorDescription: String? {
        switch self {
        case .emptyText:
            return "There is no speakable text to synthesize."
        case .unsupportedGPU:
            return "On-device Qwen3-TTS requires an Apple Silicon Metal GPU."
        case .modelNotFound:
            return "Qwen3-TTS model directory was not found. Bundle or pass a Qwen3-TTS model folder."
        case .voicePromptNotFound(let id):
            return "Pre-encoded voice prompt '\(id).safetensors' was not found."
        case .qwenRuntimeNotLinked:
            return "Link the swift-qwen3-tts and mlx-swift packages to run on-device neural TTS."
        case .invalidAudio:
            return "Generated audio contained non-finite samples."
        case .emptyAudio:
            return "TTS generation produced zero audio samples."
        case .audioTooLong:
            return "Generated audio exceeded the maximum WAV container size."
        }
    }
}

/// Configuration for `OrionQwen3TTSEngine`.
public struct OrionQwen3TTSConfiguration: Sendable, Equatable {
    public var modelDirectory: URL?
    public var voicesDirectory: URL?
    public var language: String
    public var temperature: Float
    public var topK: Int
    public var topP: Float
    public var repetitionPenalty: Float
    public var maxTokensPerChunk: Int

    public init(
        modelDirectory: URL? = nil,
        voicesDirectory: URL? = nil,
        language: String = "english",
        temperature: Float = 0.9,
        topK: Int = 50,
        topP: Float = 1.0,
        repetitionPenalty: Float = 1.5,
        maxTokensPerChunk: Int = 2048
    ) {
        self.modelDirectory = modelDirectory
        self.voicesDirectory = voicesDirectory
        self.language = language
        self.temperature = temperature
        self.topK = topK
        self.topP = topP
        self.repetitionPenalty = repetitionPenalty
        self.maxTokensPerChunk = maxTokensPerChunk
    }
}

/// On-device Qwen3-TTS synthesis and voice-cloning engine for Apple Silicon.
///
/// Supports two modes:
/// 1. **Zero-shot voice cloning** from a reference audio file (such as the
///    bundled `ori_m_intro.mp3` or `ori_f_intro.mp3`) and its transcript using
///    `Qwen3TTSModel.generateVoiceClone(...)`.
/// 2. **Pre-encoded voice prompts** (`.safetensors` files under `<modelDir>/voices/`)
///    using `Qwen3TTSModel.generateWithPreencodedVoice(...)` for lower latency.
public actor OrionQwen3TTSEngine: OrionTTSEngine {
    public static let sampleRate: Int = 24_000
    public static let interChunkPauseSamples: Int = 5_760 // 0.24 s at 24 kHz
    public static let maxChunkCharacters: Int = 240

    private var configuration: OrionQwen3TTSConfiguration

    #if canImport(MLX) && canImport(Qwen3TTS)
    private var loadedModelInstance: Qwen3TTSModel?
    private var preencodedPrompts: [String: Qwen3TTSModel.PreencodedVoicePrompt] = [:]
    private var referenceWaveforms: [String: MLXArray] = [:]
    #endif

    public init(configuration: OrionQwen3TTSConfiguration = OrionQwen3TTSConfiguration()) {
        self.configuration = configuration
    }

    public func updateConfiguration(_ configuration: OrionQwen3TTSConfiguration) {
        self.configuration = configuration
    }

    /// Probes whether the current device exposes a real Metal GPU architecture
    /// suitable for MLX inference.
    public nonisolated static var supportsNeuralAudio: Bool {
        guard let device = MTLCreateSystemDefaultDevice(),
              let architecture = device.perform(#selector(getter: MTLDevice.architecture))?.takeUnretainedValue() as? MTLArchitecture,
              let name = architecture.perform(#selector(getter: MTLArchitecture.name))?.takeUnretainedValue() as? String
        else { return false }
        return name.utf8.count >= 3
    }

    /// Resolves a Qwen3-TTS model directory containing `model.safetensors`.
    public nonisolated static func resolveModelDirectory(
        explicit: URL? = nil,
        bundle: Bundle = .main
    ) -> URL? {
        if let explicit,
           FileManager.default.fileExists(atPath: explicit.appendingPathComponent("model.safetensors").path) {
            return explicit
        }
        for subpath in ["Resources/Qwen3TTS", "Qwen3TTS"] {
            if let dir = bundle.resourceURL?.appendingPathComponent(subpath),
               FileManager.default.fileExists(atPath: dir.appendingPathComponent("model.safetensors").path) {
                return dir
            }
        }
        return nil
    }

    // MARK: - OrionTTSEngine

    /// Synthesizes `text` in the selected Orion voice (`oriM` or `oriF`).
    /// Prefers a pre-encoded `.safetensors` voice prompt when present, and
    /// automatically falls back to zero-shot voice cloning from the bundled
    /// `ori_m_intro.mp3` / `ori_f_intro.mp3` clip and transcript.
    public func synthesize(text: String, voice: OrionTTSVoice) async throws -> URL {
        if let modelDir = Self.resolveModelDirectory(explicit: configuration.modelDirectory) {
            let preencodedURL = modelDir
                .appendingPathComponent("voices", isDirectory: true)
                .appendingPathComponent("\(voice.rawValue).safetensors")
            if FileManager.default.fileExists(atPath: preencodedURL.path) {
                return try await synthesizeWithPreencodedPrompt(text: text, promptURL: preencodedURL, cacheKey: voice.rawValue)
            }
        }

        let reference = try OrionVoiceReference.bundled(
            voice,
            voicesDirectory: configuration.voicesDirectory
        )
        return try await synthesizeWithVoiceClone(text: text, reference: reference)
    }

    /// Zero-shot voice cloning using any reference audio clip (MP3/WAV/M4A)
    /// and its spoken transcript.
    public func synthesizeWithVoiceClone(
        text: String,
        reference: OrionVoiceReference
    ) async throws -> URL {
        let chunks = Self.speechChunks(from: text)
        guard !chunks.isEmpty else { throw OrionQwen3TTSError.emptyText }
        guard Self.supportsNeuralAudio else { throw OrionQwen3TTSError.unsupportedGPU }

        #if canImport(MLX) && canImport(Qwen3TTS)
        let model = try await ensureModelLoaded()
        let refAudio = try loadReferenceWaveform(for: reference)

        return try renderChunksToWAV(chunks: chunks) { chunk in
            let waveform = try model.generateVoiceClone(
                text: chunk,
                referenceAudio: refAudio,
                referenceText: reference.transcript,
                language: reference.language,
                temperature: configuration.temperature,
                topK: configuration.topK,
                topP: configuration.topP,
                repetitionPenalty: configuration.repetitionPenalty,
                maxTokens: configuration.maxTokensPerChunk
            )
            return waveform.asType(.float32).asArray(Float.self)
        }
        #else
        throw OrionQwen3TTSError.qwenRuntimeNotLinked
        #endif
    }

    /// Fast synthesis using a pre-encoded `.safetensors` voice prompt.
    public func synthesizeWithPreencodedPrompt(
        text: String,
        promptURL: URL,
        cacheKey: String
    ) async throws -> URL {
        let chunks = Self.speechChunks(from: text)
        guard !chunks.isEmpty else { throw OrionQwen3TTSError.emptyText }
        guard Self.supportsNeuralAudio else { throw OrionQwen3TTSError.unsupportedGPU }

        #if canImport(MLX) && canImport(Qwen3TTS)
        let model = try await ensureModelLoaded()
        let prompt: Qwen3TTSModel.PreencodedVoicePrompt
        if let cached = preencodedPrompts[cacheKey] {
            prompt = cached
        } else {
            guard FileManager.default.fileExists(atPath: promptURL.path) else {
                throw OrionQwen3TTSError.voicePromptNotFound(cacheKey)
            }
            let loaded = try Qwen3TTSModel.PreencodedVoicePrompt.load(from: promptURL)
            preencodedPrompts[cacheKey] = loaded
            prompt = loaded
        }

        return try renderChunksToWAV(chunks: chunks) { chunk in
            let waveform = try model.generateWithPreencodedVoice(
                text: chunk,
                voicePrompt: prompt,
                language: configuration.language,
                temperature: configuration.temperature,
                topK: configuration.topK,
                topP: configuration.topP,
                repetitionPenalty: configuration.repetitionPenalty,
                maxTokens: configuration.maxTokensPerChunk,
                shouldCancel: { Task.isCancelled }
            )
            return waveform.asType(.float32).asArray(Float.self)
        }
        #else
        throw OrionQwen3TTSError.qwenRuntimeNotLinked
        #endif
    }

    /// Releases loaded Qwen3-TTS weights and cached voice tensors from GPU memory.
    public func unload() {
        #if canImport(MLX) && canImport(Qwen3TTS)
        loadedModelInstance = nil
        preencodedPrompts.removeAll()
        referenceWaveforms.removeAll()
        GPU.clearCache()
        #endif
    }

    // MARK: - MLX Runtime Helpers

    #if canImport(MLX) && canImport(Qwen3TTS)
    private func ensureModelLoaded() async throws -> Qwen3TTSModel {
        if let loadedModelInstance {
            return loadedModelInstance
        }
        guard let dir = Self.resolveModelDirectory(explicit: configuration.modelDirectory) else {
            throw OrionQwen3TTSError.modelNotFound
        }
        // Keep MLX buffer cache bounded on mobile devices.
        GPU.set(cacheLimit: min(GPU.cacheLimit, 32 * 1024 * 1024))
        let model = try await Qwen3TTSModel.fromPretrained(dir.path)
        loadedModelInstance = model
        return model
    }

    private func loadReferenceWaveform(for reference: OrionVoiceReference) throws -> MLXArray {
        let key = "\(reference.id)|\(reference.audioURL.path)"
        if let cached = referenceWaveforms[key] {
            return cached
        }
        let samples = try OrionReferenceAudioLoader.loadMono24kHzSamples(from: reference.audioURL)
        let array = MLXArray(samples)
        referenceWaveforms[key] = array
        return array
    }

    private func renderChunksToWAV(
        chunks: [String],
        synthesizeChunk: (String) throws -> [Float]
    ) throws -> URL {
        let pause = Array(repeating: Float(0), count: Self.interChunkPauseSamples)
        let tempDir = FileManager.default.temporaryDirectory
        let rawURL = tempDir.appendingPathComponent("orion-qwen3-tts-\(UUID().uuidString).f32")
        try Data().write(to: rawURL)
        defer { try? FileManager.default.removeItem(at: rawURL) }

        let raw = try FileHandle(forUpdating: rawURL)
        defer {
            try? raw.close()
            GPU.clearCache()
        }

        var sampleCount = 0
        var peak: Float = 0

        func append(_ samples: [Float]) throws {
            guard samples.count <= (Int(UInt32.max) - 36) / 2 - sampleCount else {
                throw OrionQwen3TTSError.audioTooLong
            }
            try samples.withUnsafeBytes { try raw.write(contentsOf: $0) }
            sampleCount += samples.count
        }

        for (index, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            let samples = try synthesizeChunk(chunk)
            for sample in samples {
                guard sample.isFinite else { throw OrionQwen3TTSError.invalidAudio }
                peak = max(peak, abs(sample))
            }
            try append(samples)
            if index < chunks.count - 1 {
                try append(pause)
            }
            GPU.clearCache()
        }

        guard sampleCount > 0 else {
            throw OrionQwen3TTSError.emptyAudio
        }

        let outputURL = tempDir
            .appendingPathComponent("orion-qwen3-tts-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        do {
            try raw.seek(toOffset: 0)
            try Self.writePCM16WAV(
                raw: raw,
                count: sampleCount,
                peak: peak,
                sampleRate: Self.sampleRate,
                to: outputURL
            )
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
        return outputURL
    }
    #endif

    // MARK: - Text Sanitization, Chunking, and WAV Serialization

    /// Strips `<think>` blocks, fenced code blocks, Markdown, and LaTeX markup
    /// so Qwen3-TTS speaks natural prose.
    public nonisolated static func sanitized(_ raw: String) -> String {
        var text = raw
        // Strip <think>...</think> blocks if present.
        text = text.replacingOccurrences(
            of: #"<think>[\s\S]*?(?:</think>|$)"#,
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )
        // Remove fenced code blocks.
        text = text.replacingOccurrences(
            of: #"```[\s\S]*?```"#,
            with: " ",
            options: .regularExpression
        )
        // Convert Markdown links [label](url) to label.
        text = text.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^\)]+\)"#,
            with: "$1",
            options: .regularExpression
        )
        // Strip LaTeX delimiters and Markdown formatting tokens.
        for token in ["$$", "\\(", "\\)", "\\[", "\\]"] {
            text = text.replacingOccurrences(of: token, with: "")
        }
        text = text.replacingOccurrences(
            of: #"[*_`~#>]+"#,
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"\s+"#,
            with: " ",
            options: .regularExpression
        )
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Splits sanitized prose into sentence-aligned chunks bounded by `maxChunkCharacters`.
    public nonisolated static func speechChunks(from raw: String) -> [String] {
        let clean = sanitized(raw)
        guard !clean.isEmpty else { return [] }
        if clean.count <= maxChunkCharacters {
            return [clean]
        }

        var sentences: [String] = []
        clean.enumerateSubstrings(in: clean.startIndex..<clean.endIndex, options: .bySentences) { substring, _, _, _ in
            if let sentence = substring?.trimmingCharacters(in: .whitespacesAndNewlines), !sentence.isEmpty {
                sentences.append(sentence)
            }
        }
        if sentences.isEmpty {
            sentences = [clean]
        }

        var chunks: [String] = []
        var current = ""

        for sentence in sentences {
            if sentence.count > maxChunkCharacters {
                if !current.isEmpty {
                    chunks.append(current)
                    current = ""
                }
                for word in sentence.split(separator: " ") {
                    let candidate = current.isEmpty ? String(word) : "\(current) \(word)"
                    if candidate.count > maxChunkCharacters && !current.isEmpty {
                        chunks.append(current)
                        current = String(word)
                    } else {
                        current = candidate
                    }
                }
            } else {
                let candidate = current.isEmpty ? sentence : "\(current) \(sentence)"
                if candidate.count > maxChunkCharacters && !current.isEmpty {
                    chunks.append(current)
                    current = sentence
                } else {
                    current = candidate
                }
            }
        }

        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    /// Writes float32 PCM samples from `raw` into a peak-normalized 16-bit mono WAV file.
    public nonisolated static func writePCM16WAV(
        raw: FileHandle,
        count: Int,
        peak: Float,
        sampleRate: Int,
        to url: URL
    ) throws {
        let dataByteCount = UInt32(count * 2)
        let riffChunkSize = UInt32(36) + dataByteCount
        let byteRate = UInt32(sampleRate * 2)

        var header = Data()
        header.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        header.appendLittleEndian(riffChunkSize)
        header.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        header.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        header.appendLittleEndian(UInt32(16))               // PCM chunk size
        header.appendLittleEndian(UInt16(1))                // PCM audio format
        header.appendLittleEndian(UInt16(1))                // Mono
        header.appendLittleEndian(UInt32(sampleRate))
        header.appendLittleEndian(byteRate)
        header.appendLittleEndian(UInt16(2))                // Block align
        header.appendLittleEndian(UInt16(16))               // Bits per sample
        header.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        header.appendLittleEndian(dataByteCount)

        try header.write(to: url)
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        try output.seekToEnd()

        let scale: Float = peak > 0.99 ? (0.95 / peak) : 1.0
        let batchSamples = 16_384
        var remaining = count

        while remaining > 0 {
            let take = min(remaining, batchSamples)
            let bytes = try raw.read(upToCount: take * MemoryLayout<Float>.size) ?? Data()
            guard !bytes.isEmpty else { break }

            let floatCount = bytes.count / MemoryLayout<Float>.size
            var pcm = Data(capacity: floatCount * 2)
            bytes.withUnsafeBytes { rawBuffer in
                let floats = rawBuffer.bindMemory(to: Float.self)
                for index in 0..<floatCount {
                    let clamped = max(-1.0, min(1.0, floats[index] * scale))
                    let int16 = Int16(clamped * Float(Int16.max))
                    pcm.appendLittleEndian(int16)
                }
            }
            try output.write(contentsOf: pcm)
            remaining -= floatCount
        }
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
