# Qwen3-TTS and Voice Cloning

This directory provides Orion's on-device Qwen3-TTS inference wrapper, zero-shot voice cloning pipeline, and the two open-source reference voice clips (`Ori M` and `Ori F`).

No standalone TTS Playground UI is bundled. The code and audio references are intentionally kept minimal so you can integrate neural speech synthesis and voice cloning into any iOS or macOS application.

## What Is Included

- `OrionQwen3TTSEngine.swift`: On-device Qwen3-TTS actor supporting both zero-shot voice cloning (`generateVoiceClone`) and pre-encoded `.safetensors` voice prompts (`generateWithPreencodedVoice`), along with Markdown/LaTeX sanitization, sentence-aligned chunking, and peak-normalized 24 kHz PCM-16 WAV export.
- `OrionVoiceCloning.swift`: `OrionTTSVoice` (`oriM`, `oriF`), `OrionVoiceReference`, and `OrionReferenceAudioLoader` (decodes MP3/WAV/M4A reference clips into 24 kHz mono Float32 samples via `AVAudioFile` and `AVAudioConverter`).
- `OrionSpeechController.swift`: Minimal `OrionTTSEngine` protocol and `AVAudioPlayer` playback controller.
- `voices/ori_m_intro.mp3` and `voices/ori_f_intro.mp3`: Bundled reference audio clips for `Ori M` and `Ori F`.
- `voices/transcripts.json`: Reference transcripts paired with `ori_m_intro.mp3` and `ori_f_intro.mp3` for in-context voice cloning.

## Running On-Device with Qwen3-TTS

1. Add `swift-qwen3-tts` and `mlx-swift` to your Xcode project or `Package.swift`.
2. Download a Qwen3-TTS Base model (such as `Qwen3-TTS-12Hz-0.6B-Base` or `Qwen3-TTS-12Hz-1.7B-Base`) with its speech tokenizer encoder and speaker encoder weights. Model weights are not stored in this git repository.
3. Point `OrionQwen3TTSConfiguration` to your model directory and voices folder:

```swift
let config = OrionQwen3TTSConfiguration(
    modelDirectory: modelURL,
    voicesDirectory: voicesURL
)
let tts = OrionQwen3TTSEngine(configuration: config)

// Zero-shot voice cloning with Ori F:
let wavURL = try await tts.synthesize(
    text: "Hello! Everything is running locally on your device.",
    voice: .oriF
)
```

To clone a custom voice from your own audio recording:

```swift
let customVoice = OrionVoiceReference(
    id: "custom_speaker",
    audioURL: myRecordingURL,
    transcript: "Exact transcript of the reference clip."
)
let wavURL = try await tts.synthesizeWithVoiceClone(
    text: "This sentence is synthesized in the cloned voice.",
    reference: customVoice
)
```

## License

Licensed under the GNU General Public License v3.0. See `LICENSE` in this directory.
