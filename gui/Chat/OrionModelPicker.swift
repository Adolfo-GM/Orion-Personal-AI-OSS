// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import SwiftUI

/// Descriptor for a selectable model or harness shown in the top model picker.
public struct OrionModelOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let icon: String

    public init(id: String, title: String, subtitle: String = "", icon: String = "sparkles") {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
    }
}

/// Centered navigation-bar model picker (`Orion >`).
///
/// Empty by default in the OSS UI so developers can plug in their own models
/// and harnesses without removing proprietary presets.
public struct OrionModelPicker: View {
    public let models: [OrionModelOption]
    @Binding public var selectedModelID: String?
    public var onMenuInteraction: () -> Void

    public init(
        models: [OrionModelOption] = [],
        selectedModelID: Binding<String?>,
        onMenuInteraction: @escaping () -> Void = {}
    ) {
        self.models = models
        self._selectedModelID = selectedModelID
        self.onMenuInteraction = onMenuInteraction
    }

    private var activeModel: OrionModelOption? {
        guard let selectedModelID else { return models.first }
        return models.first(where: { $0.id == selectedModelID }) ?? models.first
    }

    public var body: some View {
        Menu {
            if models.isEmpty {
                Section("Models") {
                    Text("No models configured")
                }
            } else {
                Section("Models") {
                    ForEach(models) { model in
                        Button {
                            OrionHaptics.firmImpact()
                            selectedModelID = model.id
                        } label: {
                            Label(
                                model.title,
                                systemImage: model.id == activeModel?.id ? "checkmark" : model.icon
                            )
                            if !model.subtitle.isEmpty {
                                Text(model.subtitle)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(activeModel?.title ?? "Orion")
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(OrionColor.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0).onChanged { _ in
                onMenuInteraction()
            }
        )
        .accessibilityLabel("Select model")
        .accessibilityValue(activeModel?.title ?? "Orion")
    }
}
#endif
