// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Skills management app shown inside the Apps hub.
/// Ships completely empty with no bundled skills; users can create, edit,
/// export as Markdown, and delete their own skills.
public struct OrionSkillsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store: OrionSkillStore

    @State private var isCreatingSkill = false
    @State private var editingSkill: OrionSkill?

    public init(store: OrionSkillStore? = nil) {
        self.store = store ?? .shared
    }

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        OrionHaptics.firmImpact()
                        isCreatingSkill = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                                .foregroundStyle(OrionBrand.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Create a Skill")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("Add reusable instructions to attach in chat")
                                    .font(.subheadline)
                                    .foregroundStyle(OrionColor.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(OrionColor.secondaryText)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if store.skills.isEmpty {
                    ContentUnavailableView(
                        "No Skills",
                        systemImage: "book",
                        description: Text("Create a skill to attach custom instructions in Orion Chat.")
                    )
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(store.skills) { skill in
                            Button {
                                OrionHaptics.firmImpact()
                                editingSkill = skill
                            } label: {
                                skillRow(skill)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.delete(skill)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("Attach skills directly in chat using the + button.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Skills")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Close Skills")
                }
            }
            .sheet(isPresented: $isCreatingSkill) {
                OrionSkillEditorView(existing: nil) { skill in
                    store.save(skill)
                }
            }
            .sheet(item: $editingSkill) { skill in
                OrionSkillEditorView(existing: skill) { updated in
                    store.save(updated)
                } onDelete: {
                    store.delete(skill)
                }
            }
            .onAppear {
                store.reload()
            }
        }
    }

    private func skillRow(_ skill: OrionSkill) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: skill.iconName)
                .font(.body.weight(.semibold))
                .foregroundStyle(OrionBrand.accent)
                .frame(width: 38, height: 38)
                .background(OrionBrand.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(skill.name)
                    .font(.subheadline.monospaced().weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if !skill.description.isEmpty {
                    Text(skill.description)
                        .font(.footnote)
                        .foregroundStyle(OrionColor.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct OrionSkillEditorView: View {
    let existing: OrionSkill?
    let onSave: (OrionSkill) -> Void
    var onDelete: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var descriptionText: String
    @State private var instructions: String
    @State private var iconName: String

    init(
        existing: OrionSkill?,
        onSave: @escaping (OrionSkill) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.existing = existing
        self.onSave = onSave
        self.onDelete = onDelete
        _name = State(initialValue: existing?.name ?? "")
        _descriptionText = State(initialValue: existing?.description ?? "")
        _instructions = State(initialValue: existing?.instructions ?? "")
        _iconName = State(initialValue: existing?.iconName ?? "book")
    }

    private var canSave: Bool {
        !OrionSkill.normalizeName(name).isEmpty &&
            !instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("skill-name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: name) { _, value in
                            let formatted = OrionSkill.formatNameInput(value)
                            if formatted != value { name = formatted }
                        }

                    TextField("Short description", text: $descriptionText)
                        .onChange(of: descriptionText) { _, value in
                            if value.count > OrionSkill.maxDescriptionLength {
                                descriptionText = String(value.prefix(OrionSkill.maxDescriptionLength))
                            }
                        }
                }

                Section("Icon") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(OrionSkill.curatedIcons, id: \.self) { symbol in
                                Button {
                                    OrionHaptics.firmImpact()
                                    iconName = symbol
                                } label: {
                                    Image(systemName: symbol)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(iconName == symbol ? OrionColor.onAccent : OrionBrand.accent)
                                        .frame(width: 40, height: 40)
                                        .background(
                                            iconName == symbol ? OrionBrand.accent : OrionBrand.accent.opacity(0.14),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    TextEditor(text: $instructions)
                        .frame(minHeight: 160)
                        .onChange(of: instructions) { _, value in
                            if value.count > OrionSkill.maxInstructionsLength {
                                instructions = String(value.prefix(OrionSkill.maxInstructionsLength))
                            }
                        }
                } header: {
                    Text("Instructions")
                } footer: {
                    Text("\(instructions.count)/\(OrionSkill.maxInstructionsLength)")
                        .monospacedDigit()
                }

                if let onDelete {
                    Section {
                        Button("Delete Skill", role: .destructive) {
                            OrionHaptics.firmImpact()
                            onDelete()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "New Skill" : "Edit Skill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        OrionHaptics.firmImpact()
                        let skill = OrionSkill(
                            id: existing?.id ?? UUID(),
                            name: name,
                            description: descriptionText,
                            instructions: instructions,
                            iconName: iconName
                        )
                        onSave(skill)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
#endif
