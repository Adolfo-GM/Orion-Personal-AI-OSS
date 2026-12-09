// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import SwiftUI
import UIKit

/// The two voices bundled with Orion Personal AI OSS: Ori M and Ori F.
public enum OrionVoice: String, CaseIterable, Identifiable, Codable, Sendable {
    case oriM = "ori_m"
    case oriF = "ori_f"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .oriM: return "Ori M"
        case .oriF: return "Ori F"
        }
    }

    public var subtitle: String {
        switch self {
        case .oriM: return "Warm, natural"
        case .oriF: return "Warm, expressive"
        }
    }

    public var color: Color {
        OrionColor.adaptive(light: palette.light, dark: palette.dark)
    }

    private var palette: (light: UInt32, dark: UInt32) {
        switch self {
        case .oriM: return (0x2454A7, 0x6B9EFF)
        case .oriF: return (0x6E32A1, 0xBF78FF)
        }
    }

    /// Reference audio filename bundled in `tts/voices/`.
    public var previewAudioFilename: String {
        switch self {
        case .oriM: return "ori_m_intro.mp3"
        case .oriF: return "ori_f_intro.mp3"
        }
    }

    /// Resolves the bundled voice preview audio URL if included in the app bundle.
    public func previewAudioURL(in bundle: Bundle = .main) -> URL? {
        let name = (previewAudioFilename as NSString).deletingPathExtension
        let ext = (previewAudioFilename as NSString).pathExtension
        for subdirectory in ["tts/voices", "voices", "Resources/voices", nil] as [String?] {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: subdirectory) {
                return url
            }
        }
        return nil
    }
}
#endif
