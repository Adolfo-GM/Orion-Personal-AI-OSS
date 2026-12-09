// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import SwiftUI
import UIKit

/// Minimal OSS Settings screen opened from the Apps hub.
/// Includes Profile (username), Voice picker (Ori M and Ori F only),
/// basic 500-character AI Memory, GPL-3.0 license notice, and Delete All Data.
public struct OrionSettingsView: View {
    @Binding public var selectedVoiceRaw: String

    @StateObject private var voicePreview = OrionVoicePreviewController()
    @AppStorage("userName") private var userName = ""
    @AppStorage("orionManualMemory") private var manualMemory = ""

    @State private var draftName = ""
    @State private var isEditingName = false
    @State private var isShowingDeleteConfirmation = false
    @FocusState private var nameFieldFocused: Bool
    @Environment(\.dismiss) private var dismiss

    public init(selectedVoiceRaw: Binding<String>) {
        self._selectedVoiceRaw = selectedVoiceRaw
    }

    private var selectedVoice: OrionVoice {
        OrionVoice(rawValue: selectedVoiceRaw) ?? .oriM
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                OrionBackground(accent: selectedVoice.color)
                    .onTapGesture {
                        nameFieldFocused = false
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil,
                            from: nil,
                            for: nil
                        )
                    }

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        sectionHeader("PROFILE")
                        profileCard

                        sectionHeader("VOICE")
                        VStack(spacing: 0) {
                            ForEach(OrionVoice.allCases) { voice in
                                voiceRow(voice)
                                if voice != OrionVoice.allCases.last {
                                    Divider()
                                        .opacity(0.35)
                                        .padding(.leading, 68)
                                }
                            }
                        }
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                        Text("Orion will use this voice for synthesized speech. Only Ori M and Ori F are bundled in the open source core.")
                            .font(.footnote)
                            .foregroundStyle(OrionColor.secondaryText)
                            .padding(.horizontal, 4)

                        sectionHeader("AI MEMORY")
                        memoryEditor

                        Text("Add anything you want Orion to remember about you. This text is injected into every conversation by the Orion harnesses.")
                            .font(.footnote)
                            .foregroundStyle(OrionColor.secondaryText)
                            .padding(.horizontal, 4)

                        sectionHeader("LICENSE")
                        licenseCard

                        deleteAllDataButton
                            .padding(.top, 8)
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Close Settings")
                }
            }
        }
        .tint(selectedVoice.color)
        .onDisappear { voicePreview.stop() }
        .onAppear { draftName = userName }
        .alert("Delete all data?", isPresented: $isShowingDeleteConfirmation) {
            Button("Delete all data", role: .destructive) {
                deleteAllData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears saved chats, custom skills, username, voice preference, and AI memory.")
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .tracking(1.6)
            .foregroundStyle(selectedVoice.color)
            .padding(.horizontal, 4)
    }

    private var profileCard: some View {
        VStack(spacing: 0) {
            if isEditingName {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Your name", text: $draftName)
                        .font(.title3.weight(.medium))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .focused($nameFieldFocused)
                        .submitLabel(.done)
                        .onChange(of: draftName) { _, value in sanitizeName(value) }
                        .onSubmit { if canSaveName { saveName() } }

                    HStack {
                        Text(draftName.count < 2 && !draftName.isEmpty ? "At least 2 letters" : "Letters only")
                        Spacer()
                        Text("\(draftName.count)/18")
                    }
                    .font(.caption)
                    .foregroundStyle(OrionColor.secondaryText)

                    HStack(spacing: 10) {
                        Button("Cancel") {
                            OrionHaptics.firmImpact()
                            withAnimation { isEditingName = false }
                            draftName = userName
                            nameFieldFocused = false
                        }
                        .buttonStyle(.bordered)
                        .tint(.secondary)

                        Button {
                            saveName()
                        } label: {
                            Text("Save")
                                .foregroundStyle(canSaveName ? OrionColor.onAccent : OrionColor.secondaryText)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(selectedVoice.color)
                        .disabled(!canSaveName)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(16)
                .transition(.opacity)
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(selectedVoice.color)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Your name")
                            .font(.caption)
                            .foregroundStyle(OrionColor.secondaryText)
                        Text(userName.isEmpty ? "Not set" : userName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(userName.isEmpty ? OrionColor.secondaryText : .primary)
                    }
                    Spacer()
                    Button {
                        OrionHaptics.firmImpact()
                        draftName = userName
                        withAnimation { isEditingName = true }
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: 36, height: 36)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit name")
                }
                .padding(16)
                .frame(height: 72)
                .transition(.opacity)
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func voiceRow(_ voice: OrionVoice) -> some View {
        Button {
            OrionHaptics.firmImpact()
            withAnimation(.easeInOut(duration: 0.35)) {
                selectedVoiceRaw = voice.rawValue
            }
            voicePreview.playPreview(for: voice)
        } label: {
            HStack(spacing: 14) {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [voice.color.opacity(0.95), voice.color.opacity(0.35)],
                            center: .center,
                            startRadius: 2,
                            endRadius: 22
                        )
                    )
                    .frame(width: 40, height: 40)
                    .overlay {
                        Image(systemName: voicePreview.activeVoice == voice ? "waveform" : "speaker.wave.2.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                VStack(alignment: .leading, spacing: 3) {
                    Text(voice.title)
                        .font(.body.weight(.semibold))
                    Text(voice.subtitle)
                        .font(.caption)
                        .foregroundStyle(OrionColor.secondaryText)
                }

                Spacer()

                if selectedVoice == voice {
                    Image(systemName: "checkmark")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(voice.color)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 16)
            .frame(height: 70)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Select \(voice.title)")
        .accessibilityValue(selectedVoice == voice ? "Selected" : "Not selected")
    }

    private var memoryEditor: some View {
        VStack(alignment: .trailing, spacing: 7) {
            TextEditor(text: $manualMemory)
                .font(.body)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 150)
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .onChange(of: manualMemory) { _, value in
                    if value.count > 500 {
                        manualMemory = String(value.prefix(500))
                    }
                }
            Text("\(manualMemory.count)/500")
                .font(.caption.monospacedDigit())
                .foregroundStyle(OrionColor.secondaryText)
                .padding(.horizontal, 4)
        }
    }

    private var licenseCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "doc.text.fill")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(selectedVoice.color)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text("Orion Personal AI OSS")
                    .font(.body.weight(.semibold))
                Text("Licensed under GNU GPL v3.0")
                    .font(.caption)
                    .foregroundStyle(OrionColor.secondaryText)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(height: 70)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var deleteAllDataButton: some View {
        Button(role: .destructive) {
            OrionHaptics.firmImpact()
            isShowingDeleteConfirmation = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(OrionColor.error)
                    .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Delete all data")
                        .font(.body.weight(.semibold))
                    Text("Clear local chats, skills, profile, and memory")
                        .font(.caption)
                        .foregroundStyle(OrionColor.secondaryText)
                }

                Spacer()
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 16)
            .frame(height: 70)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(OrionColor.error.opacity(0.35), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var canSaveName: Bool {
        draftName.count >= 2 && draftName.count <= 18 && draftName != userName
    }

    private func sanitizeName(_ value: String) {
        let lettersAndSpaces = value.filter { $0.isLetter || $0 == " " }
        let collapsed = lettersAndSpaces.split(separator: " ").joined(separator: " ")
        let limited = String(collapsed.prefix(18))
        if limited != value { draftName = limited }
    }

    private func saveName() {
        guard canSaveName else { return }
        OrionHaptics.firmImpact()
        userName = draftName
        nameFieldFocused = false
        withAnimation { isEditingName = false }
    }

    private func deleteAllData() {
        OrionHaptics.firmImpact()
        voicePreview.stop()
        isEditingName = false
        nameFieldFocused = false
        draftName = ""

        ChatHistoryStore.clear()
        OrionSkillStore.shared.clearAll()
        userName = ""
        manualMemory = ""
        selectedVoiceRaw = OrionVoice.oriM.rawValue

        NotificationCenter.default.post(name: .orionAllDataDeleted, object: nil)
        dismiss()
    }
}
#endif
