// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import SwiftUI

/// Launchable core apps included in the Orion Personal AI OSS Apps hub.
public enum OrionAppFeature: String, CaseIterable, Identifiable, Codable, Sendable {
    case orionChat
    case skills
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .orionChat: return "Orion Chat"
        case .skills: return "Skills"
        case .settings: return "Settings"
        }
    }

    public var subtitle: String {
        switch self {
        case .orionChat: return "Core chat interface"
        case .skills: return "Custom instructions"
        case .settings: return "Profile, voice and memory"
        }
    }

    public var systemImage: String {
        switch self {
        case .orionChat: return "bubble.left.and.bubble.right.fill"
        case .skills: return "book"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Fullscreen Apps hub presenting the open-source core apps in a clean
/// two-column grid: Orion Chat, Skills, and Settings.
public struct OrionAppsView<AppContent: View>: View {
    public let rootFeature: OrionAppFeature
    public let appContent: (OrionAppFeature, @escaping () -> Void) -> AppContent

    @Environment(\.dismiss) private var dismiss
    @State private var activeApp: OrionAppFeature?

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    public init(
        rootFeature: OrionAppFeature = .orionChat,
        @ViewBuilder appContent: @escaping (OrionAppFeature, @escaping () -> Void) -> AppContent
    ) {
        self.rootFeature = rootFeature
        self.appContent = appContent
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                OrionBackground(accent: OrionBrand.accent)

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(OrionAppFeature.allCases) { app in
                            Button {
                                OrionHaptics.firmImpact()
                                open(app)
                            } label: {
                                appCard(app)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 20)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        OrionHaptics.firmImpact()
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("Close Apps")
                }
            }
        }
        .fullScreenCover(item: $activeApp) { app in
            appContent(app) {
                activeApp = nil
            }
        }
    }

    private func open(_ app: OrionAppFeature) {
        if app == rootFeature {
            dismiss()
            return
        }
        activeApp = app
    }

    private func appCard(_ app: OrionAppFeature) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Group {
                    if app == .orionChat {
                        OrionLogoGlyph(size: 32)
                    } else {
                        Image(systemName: app.systemImage)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(OrionBrand.accent)
                    }
                }
                .frame(width: 50, height: 50)
                .background(OrionBrand.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Spacer(minLength: 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(app.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)

                Text(app.subtitle)
                    .font(.caption)
                    .foregroundStyle(OrionColor.secondaryText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 132, maxHeight: 132, alignment: .topLeading)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    }
}
#endif
