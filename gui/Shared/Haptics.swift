// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import UIKit

@MainActor
public enum OrionHaptics {
    private static let firmGenerator = UIImpactFeedbackGenerator(style: .heavy)
    private static let typingGenerator = UIImpactFeedbackGenerator(style: .light)
    private static var lastTypingImpact = Date.distantPast

    public static func prepare() {
        firmGenerator.prepare()
        typingGenerator.prepare()
    }

    public static func firmImpact() {
        firmGenerator.impactOccurred(intensity: 0.9)
        firmGenerator.prepare()
    }

    public static func typingTick() {
        let now = Date()
        guard now.timeIntervalSince(lastTypingImpact) > 0.045 else { return }
        typingGenerator.impactOccurred(intensity: 0.78)
        typingGenerator.prepare()
        lastTypingImpact = now
    }
}
#endif
