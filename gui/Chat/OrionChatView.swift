// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 Orion Personal AI Contributors

#if canImport(UIKit)
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Default minimal configuration for Orion Chat OSS.
public enum OrionChatDefaults {
    /// Minimal base system prompt for Orion Chat.
    public static let systemPrompt = "You are Orion, a harmless, helpful AI assistant."
}

/// Request payload delivered to your model or harness handler whenever the user sends a message.
public struct OrionChatRequest: Sendable {
    public let systemPrompt: String
    public let selectedModelID: String?
    public let userName: String
    public let memory: String
    public let prompt: String
    public let history: [ChatMessage]

    public init(
        systemPrompt: String,
        selectedModelID: String?,
        userName: String,
        memory: String,
        prompt: String,
        history: [ChatMessage]
    ) {
        self.systemPrompt = systemPrompt
        self.selectedModelID = selectedModelID
        self.userName = userName
        self.memory = memory
        self.prompt = prompt
        self.history = history
    }
}

/// Core Orion Personal AI OSS chat interface.
///
/// Included by design:
/// - Clean chat view with no dynamic prompt suggestions.
/// - Centered model picker (empty by default; pass `models` to populate).
/// - Top-right toolbar shortcut slot (empty by default when chat is empty;
///   shows New Chat once messages exist).
/// - Slide-over sidebar with Apps at the top, Recent Chats, and the New Chat
///   pill button at the bottom (no Recent Apps section and no Settings button).
/// - Attachment menu (`+`) supporting Files, Photos, and Skills (empty by default).
/// - Fullscreen Apps hub containing Orion Chat, Skills, and Settings.
public struct OrionChatView<TopRightShortcut: View>: View {
    public typealias Responder = @Sendable (OrionChatRequest, @escaping @Sendable (String) async -> Void) async throws -> String

    private let models: [OrionModelOption]
    private let systemPrompt: String
    private let imageAnalyzer: any OrionImageAnalyzer
    private let responder: Responder?
    private let topRightShortcut: () -> TopRightShortcut

    @AppStorage("userName") private var userName = ""
    @AppStorage("orionManualMemory") private var manualMemory = ""
    @AppStorage("orionVoice") private var selectedVoiceRaw = OrionVoice.oriM.rawValue

    @ObservedObject private var skillStore = OrionSkillStore.shared

    @State private var selectedModelID: String?
    @State private var messages: [ChatMessage] = []
    @State private var savedChats: [SavedChat] = []
    @State private var activeChatID: UUID?
    @State private var activeChatCreatedAt = Date()
    @State private var draft = ""
    @State private var pendingAttachments: [OrionChatAttachment] = []
    @State private var isShowingChatHistory = false
    @State private var isShowingApps = false
    @State private var isShowingAttachmentMenu = false
    @State private var isShowingFileImporter = false
    @State private var isShowingPhotosPicker = false
    @State private var isShowingSkillPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var attachmentErrorMessage: String?
    @State private var isGenerating = false
    @State private var responseTask: Task<Void, Never>?
    @State private var copiedMessageID: UUID?
    @FocusState private var composerFocused: Bool

    public init(
        models: [OrionModelOption] = [],
        initialModelID: String? = nil,
        systemPrompt: String = OrionChatDefaults.systemPrompt,
        imageAnalyzer: any OrionImageAnalyzer = AppleVisionImageAnalyzer(),
        responder: Responder? = nil,
        @ViewBuilder topRightShortcut: @escaping () -> TopRightShortcut = { EmptyView() }
    ) {
        self.models = models
        self._selectedModelID = State(initialValue: initialModelID ?? models.first?.id)
        self.systemPrompt = systemPrompt
        self.imageAnalyzer = imageAnalyzer
        self.responder = responder
        self.topRightShortcut = topRightShortcut
    }

    private var canSend: Bool {
        !isGenerating &&
            (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingAttachments.isEmpty)
    }

    public var body: some View {
        ZStack(alignment: .top) {
            NavigationStack {
                ZStack {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 18) {
                                ForEach(messages) { message in
                                    messageRow(message)
                                        .id(message.id)
                                }

                                Color.clear
                                    .frame(height: 6)
                                    .id("bottom")
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 20)
                            .frame(maxWidth: 760)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: messages.count) { _, _ in
                            scrollToBottom(proxy)
                        }
                        .onChange(of: messages.last?.text) { _, _ in
                            scrollToBottom(proxy)
                        }
                    }

                    if messages.isEmpty {
                        emptyState
                    }
                }
                .contentShape(Rectangle())
                .simultaneousGesture(
                    TapGesture().onEnded {
                        composerFocused = false
                        isShowingAttachmentMenu = false
                        dismissKeyboard()
                    }
                )
                .navigationTitle("Orion")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        OrionModelPicker(
                            models: models,
                            selectedModelID: $selectedModelID
                        ) {
                            composerFocused = false
                            dismissKeyboard()
                        }
                    }

                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button(action: openChatSidebar) {
                            Image(systemName: "sidebar.left")
                        }
                        .accessibilityLabel("Open chat history")
                    }

                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if !messages.isEmpty {
                            Button(action: startNewChat) {
                                Image(systemName: "square.and.pencil")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(OrionBrand.accent)
                            }
                            .accessibilityLabel("Start a new chat")
                        } else {
                            topRightShortcut()
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    composer
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                }
                .background {
                    OrionChatBackground()
                }
            }

            if isShowingChatHistory {
                chatSidebar
                    .transition(.move(edge: .leading))
                    .zIndex(30)
            }
        }
        .tint(OrionBrand.accent)
        .onAppear {
            savedChats = ChatHistoryStore.load()
        }
        .onReceive(NotificationCenter.default.publisher(for: .orionAllDataDeleted)) { _ in
            responseTask?.cancel()
            isGenerating = false
            messages = []
            savedChats = []
            activeChatID = nil
            pendingAttachments = []
            draft = ""
        }
        .fullScreenCover(isPresented: $isShowingApps) {
            OrionAppsView(rootFeature: .orionChat) { app, onClose in
                switch app {
                case .orionChat:
                    Color.clear.onAppear { onClose() }
                case .skills:
                    OrionSkillsView()
                case .settings:
                    OrionSettingsView(selectedVoiceRaw: $selectedVoiceRaw)
                }
            }
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: OrionChatAttachment.supportedContentTypes,
            allowsMultipleSelection: true
        ) { result in
            handleFileImport(result)
        }
        .photosPicker(
            isPresented: $isShowingPhotosPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: max(1, OrionChatAttachment.maxCount - pendingAttachments.count),
            matching: .images
        )
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            Task { await loadPhotoItems(items) }
        }
        .sheet(isPresented: $isShowingSkillPicker) {
            skillAttachmentSheet
        }
        .alert(
            "Attachment Error",
            isPresented: Binding(
                get: { attachmentErrorMessage != nil },
                set: { if !$0 { attachmentErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { attachmentErrorMessage = nil }
        } message: {
            Text(attachmentErrorMessage ?? "")
        }
    }

    // MARK: - Empty State (Minimal, No Dynamic Prompt Suggestions)

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text(greetingText)
                .font(.system(.title, design: .rounded, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var greetingText: String {
        let trimmed = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "What can I help with?" : "What can I help with, \(trimmed)?"
    }

    // MARK: - Sidebar (Apps at Top, Recent Chats, Chat Pill; No Recent Apps, No Settings Button)

    private var chatSidebar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        OrionLogoGlyph(size: 31)

                        Text("Orion")
                            .font(.system(size: 31, weight: .semibold, design: .rounded))

                        Spacer()

                        Button(action: closeChatSidebar) {
                            Image(systemName: "xmark")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                                .orionSurface(in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close sidebar")
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, max(geometry.safeAreaInsets.top + 22, 72))
                    .padding(.bottom, 20)

                    VStack(spacing: 4) {
                        sidebarFeatureButton(
                            title: "Apps",
                            systemImage: "square.stack.3d.up.fill"
                        ) {
                            closeChatSidebar()
                            isShowingApps = true
                        }
                    }
                    .padding(.horizontal, 12)

                    HStack(spacing: 12) {
                        Text("Recent Chats")
                            .font(.headline)
                        Rectangle()
                            .fill(Color.primary.opacity(0.15))
                            .frame(height: 1)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 20)
                    .padding(.bottom, 10)

                    ZStack(alignment: .bottom) {
                        Group {
                            if savedChats.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("No recent chats")
                                        .font(.body.weight(.medium))
                                    Text("Your conversations will appear here.")
                                        .font(.subheadline)
                                        .foregroundStyle(OrionColor.secondaryText)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(.horizontal, 24)
                                .padding(.top, 8)
                            } else {
                                ScrollView(showsIndicators: false) {
                                    LazyVStack(alignment: .leading, spacing: 2) {
                                        ForEach(savedChats) { chat in
                                            sidebarRecentRow(chat)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, max(geometry.safeAreaInsets.bottom + 84, 96))
                                }
                                .mask {
                                    VStack(spacing: 0) {
                                        Color.black
                                        LinearGradient(
                                            colors: [.black, .clear],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                        .frame(height: max(geometry.safeAreaInsets.bottom + 78, 90))
                                    }
                                }
                            }
                        }

                        HStack(alignment: .center) {
                            Button(action: startNewChat) {
                                Label("Chat", systemImage: "square.and.pencil")
                                    .font(.headline)
                                    .foregroundStyle(OrionColor.onAccent)
                                    .padding(.horizontal, 22)
                                    .frame(height: 54)
                                    .orionAccentSurface(in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Start a new chat")

                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, max(geometry.safeAreaInsets.bottom + 12, 24))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                .background(Color(uiColor: .systemBackground))
            }
        }
        .ignoresSafeArea()
    }

    private func sidebarFeatureButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            OrionHaptics.firmImpact()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(OrionBrand.accent)
                    .frame(width: 28)
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OrionColor.secondaryText)
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func sidebarRecentRow(_ chat: SavedChat) -> some View {
        Button {
            OrionHaptics.firmImpact()
            openChat(chat)
        } label: {
            Text(chat.title)
                .font(.body)
                .lineLimit(1)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .frame(height: 48)
                .background(
                    chat.id == activeChatID ? Color.primary.opacity(0.09) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                deleteChat(chat)
            } label: {
                Label("Delete Chat", systemImage: "trash")
            }
        }
    }

    // MARK: - Message Row

    private func messageRow(_ message: ChatMessage) -> some View {
        HStack {
            if message.role == .user {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 6) {
                    if !message.attachments.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(message.attachments) { badge in
                                Label(badge.filename, systemImage: badge.symbolName)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                        }
                    }

                    if !message.text.isEmpty {
                        Text(message.text)
                            .font(.body)
                            .foregroundStyle(OrionColor.onAccent)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 10)
                            .background(OrionBrand.accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if message.text.isEmpty && isGenerating {
                        ProgressView()
                            .tint(OrionBrand.accent)
                    } else {
                        Text(message.text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }

                    if !message.text.isEmpty && !isGenerating {
                        Button {
                            UIPasteboard.general.string = message.text
                            copiedMessageID = message.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                if copiedMessageID == message.id {
                                    copiedMessageID = nil
                                }
                            }
                        } label: {
                            Label(
                                copiedMessageID == message.id ? "Copied" : "Copy",
                                systemImage: copiedMessageID == message.id ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(OrionColor.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 24)
            }
        }
    }

    // MARK: - Composer & Attachments (Files, Photos, Skills)

    private var composer: some View {
        let canAttachMore = pendingAttachments.count < OrionChatAttachment.maxCount

        return VStack(alignment: .leading, spacing: 8) {
            if isShowingAttachmentMenu {
                HStack(spacing: 4) {
                    attachmentMenuButton(title: "Files", systemImage: "doc") {
                        isShowingAttachmentMenu = false
                        isShowingFileImporter = true
                    }
                    attachmentMenuButton(title: "Photos", systemImage: "photo") {
                        isShowingAttachmentMenu = false
                        isShowingPhotosPicker = true
                    }
                    attachmentMenuButton(title: "Skill", systemImage: "book") {
                        isShowingAttachmentMenu = false
                        skillStore.reload()
                        isShowingSkillPicker = true
                    }
                }
                .padding(6)
                .orionSurface(in: Capsule())
                .padding(.horizontal, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { attachment in
                            HStack(spacing: 6) {
                                if case .image(let data) = attachment.kind, let uiImage = UIImage(data: data) {
                                    Image(uiImage: uiImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 22, height: 22)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                } else {
                                    Image(systemName: attachment.symbolName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(OrionBrand.accent)
                                }

                                Text(attachment.filename)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)

                                Button {
                                    withAnimation(.easeOut(duration: 0.15)) {
                                        pendingAttachments.removeAll { $0.id == attachment.id }
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(OrionColor.secondaryText)
                                        .frame(width: 18, height: 18)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(attachment.filename)")
                            }
                            .padding(.leading, 10)
                            .padding(.trailing, 6)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    OrionHaptics.firmImpact()
                    withAnimation(.snappy(duration: 0.22)) {
                        isShowingAttachmentMenu.toggle()
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(canAttachMore ? OrionBrand.accent : OrionColor.secondaryText)
                        .rotationEffect(.degrees(isShowingAttachmentMenu ? 45 : 0))
                        .frame(width: 34, height: 40)
                }
                .buttonStyle(.plain)
                .disabled(isGenerating || !canAttachMore)
                .accessibilityLabel("Attach files, photos, or skills")
                .padding(.leading, 4)

                TextField(
                    "Message Orion",
                    text: $draft,
                    prompt: Text("Message Orion").foregroundStyle(OrionColor.secondaryText),
                    axis: .vertical
                )
                .lineLimit(1...5)
                .focused($composerFocused)
                .submitLabel(.send)
                .onSubmit {
                    if canSend { sendMessage() }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 10)
                .disabled(isGenerating)

                if isGenerating {
                    Button {
                        OrionHaptics.firmImpact()
                        responseTask?.cancel()
                        isGenerating = false
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(OrionColor.onAccent)
                            .frame(width: 40, height: 40)
                            .background(OrionBrand.accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop generating")
                } else {
                    Button(action: sendMessage) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(canSend ? OrionColor.onAccent : OrionColor.secondaryText)
                            .frame(width: 40, height: 40)
                            .background(canSend ? OrionBrand.accent : Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel("Send message")
                }
            }
            .padding(6)
            .orionSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 6)
    }

    private func attachmentMenuButton(
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            OrionHaptics.firmImpact()
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }

    private var skillAttachmentSheet: some View {
        NavigationStack {
            Group {
                if skillStore.skills.isEmpty {
                    ContentUnavailableView(
                        "No Skills",
                        systemImage: "book",
                        description: Text("Create custom skills in Apps > Skills to attach them here.")
                    )
                } else {
                    List(skillStore.skills) { skill in
                        Button {
                            OrionHaptics.firmImpact()
                            attachSkill(skill)
                            isShowingSkillPicker = false
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: skill.iconName)
                                    .foregroundStyle(OrionBrand.accent)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(skill.name)
                                        .font(.subheadline.monospaced().weight(.semibold))
                                        .foregroundStyle(.primary)
                                    if !skill.description.isEmpty {
                                        Text(skill.description)
                                            .font(.caption)
                                            .foregroundStyle(OrionColor.secondaryText)
                                            .lineLimit(2)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Attach Skill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { isShowingSkillPicker = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Actions

    private func openChatSidebar() {
        OrionHaptics.firmImpact()
        composerFocused = false
        dismissKeyboard()
        savedChats = ChatHistoryStore.load()
        withAnimation(.easeInOut(duration: 0.25)) {
            isShowingChatHistory = true
        }
    }

    private func closeChatSidebar() {
        withAnimation(.easeInOut(duration: 0.25)) {
            isShowingChatHistory = false
        }
    }

    private func startNewChat() {
        OrionHaptics.firmImpact()
        responseTask?.cancel()
        isGenerating = false
        messages = []
        activeChatID = nil
        activeChatCreatedAt = Date()
        pendingAttachments = []
        draft = ""
        closeChatSidebar()
    }

    private func openChat(_ chat: SavedChat) {
        responseTask?.cancel()
        isGenerating = false
        activeChatID = chat.id
        activeChatCreatedAt = chat.createdAt
        messages = chat.messages
        pendingAttachments = []
        closeChatSidebar()
    }

    private func deleteChat(_ chat: SavedChat) {
        ChatHistoryStore.delete(id: chat.id)
        savedChats.removeAll { $0.id == chat.id }
        if activeChatID == chat.id {
            messages = []
            activeChatID = nil
        }
    }

    private func sendMessage() {
        guard canSend else { return }
        OrionHaptics.firmImpact()

        let outgoingText = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = pendingAttachments
        draft = ""
        pendingAttachments = []
        isShowingAttachmentMenu = false

        let userMessage = ChatMessage(
            role: .user,
            text: outgoingText,
            attachments: attachments.map(\.badge)
        )
        let assistantID = UUID()
        messages.append(userMessage)
        messages.append(ChatMessage(id: assistantID, role: .orion, text: ""))
        persistActiveChat()

        isGenerating = true
        let currentHistory = Array(messages.dropLast())
        let activeModel = selectedModelID
        let currentName = userName
        let currentMemory = manualMemory
        let promptHeader = systemPrompt
        let analyzer = imageAnalyzer
        let activeResponder = responder

        responseTask = Task {
            let compiledPrompt = await OrionChatAttachment.buildPrompt(
                userText: outgoingText,
                attachments: attachments,
                imageAnalyzer: analyzer
            )
            let request = OrionChatRequest(
                systemPrompt: promptHeader,
                selectedModelID: activeModel,
                userName: currentName,
                memory: currentMemory,
                prompt: compiledPrompt,
                history: currentHistory
            )

            do {
                let finalReply: String
                if let activeResponder {
                    finalReply = try await activeResponder(request) { partial in
                        await MainActor.run {
                            self.updateAssistantMessage(id: assistantID, text: partial)
                        }
                    }
                } else {
                    finalReply = "No model backend is connected yet. Pass a `responder` closure to `OrionChatView` to connect OrionDirectHarness, OrionToolsHarness, OrionLiteHarness, or any custom model."
                }
                await MainActor.run {
                    self.updateAssistantMessage(id: assistantID, text: finalReply)
                    self.isGenerating = false
                    self.persistActiveChat()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isGenerating = false
                    self.persistActiveChat()
                }
            } catch {
                await MainActor.run {
                    self.updateAssistantMessage(id: assistantID, text: "Error: \(error.localizedDescription)")
                    self.isGenerating = false
                    self.persistActiveChat()
                }
            }
        }
    }

    private func updateAssistantMessage(id: UUID, text: String) {
        if let index = messages.firstIndex(where: { $0.id == id }) {
            messages[index].text = text
        }
    }

    private func persistActiveChat() {
        guard !messages.isEmpty else { return }
        let id = activeChatID ?? UUID()
        if activeChatID == nil {
            activeChatID = id
            activeChatCreatedAt = Date()
        }
        let record = SavedChat(
            id: id,
            createdAt: activeChatCreatedAt,
            updatedAt: Date(),
            messages: messages
        )
        ChatHistoryStore.save(record)
        savedChats = ChatHistoryStore.load()
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                guard pendingAttachments.count < OrionChatAttachment.maxCount else { break }
                do {
                    let loaded = try OrionChatAttachment.load(from: url)
                    pendingAttachments.append(loaded)
                } catch {
                    attachmentErrorMessage = error.localizedDescription
                }
            }
        case .failure(let error):
            attachmentErrorMessage = error.localizedDescription
        }
    }

    private func loadPhotoItems(_ items: [PhotosPickerItem]) async {
        defer { selectedPhotoItems = [] }
        for (index, item) in items.enumerated() {
            guard pendingAttachments.count < OrionChatAttachment.maxCount else { break }
            if let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty {
                let attachment = OrionChatAttachment(
                    filename: "photo-\(index + 1).jpg",
                    kind: .image(data)
                )
                pendingAttachments.append(attachment)
            }
        }
    }

    private func attachSkill(_ skill: OrionSkill) {
        guard pendingAttachments.count < OrionChatAttachment.maxCount else { return }
        let attachment = OrionChatAttachment(
            filename: skill.name,
            kind: .skill(name: skill.name, iconName: skill.iconName, instructions: skill.instructions)
        )
        pendingAttachments.append(attachment)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}

// MARK: - Adaptive Surface Helpers (Liquid Glass on iOS 26+, Ultra Thin Material fallback)

private extension View {
    @ViewBuilder
    func orionSurface<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }

    @ViewBuilder
    func orionAccentSurface<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(OrionBrand.accent).interactive(), in: shape)
        } else {
            self.background(OrionBrand.accent, in: shape)
        }
        #else
        self.background(OrionBrand.accent, in: shape)
        #endif
    }
}
#endif
