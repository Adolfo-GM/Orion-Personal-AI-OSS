// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Structured output returned by an `OrionImageAnalyzer` so attached images can
/// be represented in text prompts (or replaced by a local VLM without touching ChatView).
public struct OrionImageAnalysis: Sendable, Equatable {
    public let filename: String
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    public let labels: [String]
    public let recognizedText: String
    public let barcodes: [String]
    public let summaryOverride: String?

    public init(
        filename: String,
        pixelWidth: Int?,
        pixelHeight: Int?,
        labels: [String],
        recognizedText: String,
        barcodes: [String],
        summaryOverride: String? = nil
    ) {
        self.filename = filename
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.labels = labels
        self.recognizedText = recognizedText
        self.barcodes = barcodes
        self.summaryOverride = summaryOverride
    }

    public var formattedForPrompt: String {
        if let summaryOverride, !summaryOverride.isEmpty {
            return summaryOverride
        }

        var lines: [String] = []
        if let pixelWidth, let pixelHeight {
            lines.append("Image file: \(filename) (\(pixelWidth)x\(pixelHeight) px)")
        } else {
            lines.append("Image file: \(filename)")
        }

        if !labels.isEmpty {
            lines.append("Visual elements detected: \(labels.joined(separator: ", "))")
        }

        if !barcodes.isEmpty {
            lines.append("Detected codes: \(barcodes.joined(separator: " | "))")
        }

        if !recognizedText.isEmpty {
            lines.append("Text visible in image:\n\(recognizedText)")
        } else if labels.isEmpty && barcodes.isEmpty {
            lines.append("No text or prominent visual labels were extracted by on-device Vision analysis.")
        }

        return lines.joined(separator: "\n")
    }
}

/// Pluggable image analyzer protocol.
public protocol OrionImageAnalyzer: Sendable {
    func analyze(imageData: Data, filename: String) async -> OrionImageAnalysis
}

/// Default on-device image analyzer built on Apple's Vision framework.
public struct AppleVisionImageAnalyzer: OrionImageAnalyzer {
    public init() {}

    public func analyze(imageData: Data, filename: String) async -> OrionImageAnalysis {
        await Task.detached(priority: .userInitiated) {
            Self.analyzeSync(imageData: imageData, filename: filename)
        }.value
    }

    private static func analyzeSync(imageData: Data, filename: String) -> OrionImageAnalysis {
        guard let cgImage = makeCGImage(from: imageData) else {
            return OrionImageAnalysis(
                filename: filename,
                pixelWidth: nil,
                pixelHeight: nil,
                labels: [],
                recognizedText: "",
                barcodes: [],
                summaryOverride: "Image file: \(filename) (could not decode image data)"
            )
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true

        let classifyRequest = VNClassifyImageRequest()
        let barcodeRequest = VNDetectBarcodesRequest()

        try? handler.perform([textRequest, classifyRequest, barcodeRequest])

        let recognizedText = (textRequest.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let labels = (classifyRequest.results ?? [])
            .filter { $0.confidence >= 0.22 }
            .prefix(8)
            .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }

        let barcodes = (barcodeRequest.results ?? [])
            .compactMap { $0.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return OrionImageAnalysis(
            filename: filename,
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            labels: labels,
            recognizedText: recognizedText,
            barcodes: barcodes
        )
    }

    private static func makeCGImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
