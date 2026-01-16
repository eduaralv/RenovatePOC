//
//  ContentView.swift
//  RenovatePOC
//
//  Created by Alvarez, Eddie on 1/15/26.
//

import SwiftUI
import Combine

// MARK: - Model

struct ChatMessage: Identifiable, Equatable {
    enum Role { case bot, user }
    let id = UUID()
    let role: Role
    let text: String

    static func == (lhs: ChatMessage, rhs: ChatMessage) -> Bool {
        lhs.id == rhs.id
    }
}

struct IntakeDraft {
    var projectType: String? = nil
    var location: String? = nil
    var budget: String? = nil
    var timeline: String? = nil
    var contact: String? = nil

    var isComplete: Bool {
        projectType != nil &&
        location != nil &&
        budget != nil &&
        timeline != nil &&
        contact != nil
    }
}

// MARK: - ViewModel

final class IntakeViewModel: ObservableObject {

    enum Step: Int, CaseIterable {
        case greeting
        case collectProject
        case collectLocation
        case collectBudget
        case collectTimeline
        case collectContact
        case confirm
        case done
    }

    @Published var messages: [ChatMessage] = []
    @Published var inputText: String = ""
    @Published var step: Step = .greeting
    @Published var draft = IntakeDraft()

    // For "back" behavior
    private var stepStack: [Step] = []

    init() { start() }

    // MARK: - Public

    func start() {
        messages = []
        inputText = ""
        step = .greeting
        draft = IntakeDraft()
        stepStack = []

        bot("""
        Hey — I’ll help you get a quick remodel quote.
        You can type naturally, or tap quick replies.
        (Tip: type “summary”, “back”, or “restart” anytime.)
        """)
        move(to: .collectProject)
        bot("What project are you working on?")
    }

    func suggestions() -> [String] {
        switch step {
        case .collectProject:
            return ["Bathroom remodel", "Kitchen refresh", "Flooring", "Paint", "Other"]
        case .collectLocation:
            return ["Nashville, TN", "Arlington, VA", "Fairfax, VA", "Other"]
        case .collectBudget:
            return ["<$5k", "$5k–$15k", "$15k–$30k", "$30k+", "Not sure"]
        case .collectTimeline:
            return ["ASAP", "2–4 weeks", "1–3 months", "3+ months", "Not sure"]
        case .collectContact:
            return ["Skip for now"]
        case .confirm:
            return ["Confirm ✅", "Edit project", "Edit location", "Edit budget", "Edit timeline", "Edit contact"]
        case .greeting, .done:
            return ["Restart"]
        }
    }

    func tapSuggestion(_ text: String) {
        send(text)
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        user(trimmed)

        // Global commands
        let cmd = trimmed.lowercased()
        if cmd == "restart" || cmd == "start over" {
            start()
            return
        }
        if cmd == "back" {
            goBack()
            return
        }
        if cmd == "summary" {
            bot(summaryText())
            promptNextIfNeeded()
            return
        }

        // Step handling
        handleInput(trimmed)
    }

    // MARK: - Conversation brain

    private func handleInput(_ input: String) {
        switch step {
        case .greeting:
            move(to: .collectProject)
            bot("What project are you working on?")

        case .collectProject:
            // Try to infer from free text
            let inferred = inferProjectType(from: input) ?? normalizeOther(input)
            draft.projectType = inferred
            bot("Got it: \(inferred).")
            move(to: .collectLocation)
            bot("What city is the job in?")

        case .collectLocation:
            draft.location = normalizeOther(input)
            bot("Cool — \(draft.location ?? "noted").")
            move(to: .collectBudget)
            bot("What’s your rough budget range?")

        case .collectBudget:
            draft.budget = normalizeOther(input)
            bot("Budget: \(draft.budget ?? "—").")
            move(to: .collectTimeline)
            bot("When are you hoping to start?")

        case .collectTimeline:
            draft.timeline = normalizeOther(input)
            bot("Timeline: \(draft.timeline ?? "—").")
            move(to: .collectContact)
            bot("Last step — what’s the best email or phone number to reach you? (or tap Skip)")

        case .collectContact:
            if input.lowercased().contains("skip") {
                draft.contact = "Skipped"
                bot("No problem — skipped.")
                move(to: .confirm)
                bot(confirmPrompt())
            } else if isValidEmail(input) || isValidPhone(input) {
                draft.contact = input
                bot("Perfect — got it.")
                move(to: .confirm)
                bot(confirmPrompt())
            } else {
                bot("That doesn’t look like an email or phone number. Try again, or type “skip”.")
            }

        case .confirm:
            handleConfirmStep(input)

        case .done:
            bot("Type “restart” to start a new request.")
        }
    }

    private func handleConfirmStep(_ input: String) {
        let lower = input.lowercased()

        if lower.contains("confirm") {
            move(to: .done, pushToStack: false)
            bot("""
            ✅ Confirmed. Your request is ready.

            Next we can:
            • generate a ballpark quote (rules-based), or
            • package this into a “job request” to send to contractors.
            """)
            return
        }

        // Quick edit intents
        if lower.contains("edit project") {
            draft.projectType = nil
            move(to: .collectProject)
            bot("Sure — what’s the project type?")
            return
        }
        if lower.contains("edit location") {
            draft.location = nil
            move(to: .collectLocation)
            bot("Sure — what city is the job in?")
            return
        }
        if lower.contains("edit budget") {
            draft.budget = nil
            move(to: .collectBudget)
            bot("Sure — what’s your rough budget range?")
            return
        }
        if lower.contains("edit timeline") {
            draft.timeline = nil
            move(to: .collectTimeline)
            bot("Sure — when are you hoping to start?")
            return
        }
        if lower.contains("edit contact") {
            draft.contact = nil
            move(to: .collectContact)
            bot("Sure — what’s the best email or phone?")
            return
        }

        bot("Tap “Confirm ✅” or choose what you want to edit.")
    }

    // MARK: - Helpers

    private func move(to next: Step, pushToStack: Bool = true) {
        if pushToStack {
            stepStack.append(step)
        }
        step = next
    }

    private func goBack() {
        guard let prev = stepStack.popLast() else {
            bot("You’re already at the start. Type “restart” to begin again.")
            return
        }
        step = prev
        bot("Back — what would you like to answer for this step?")
        promptStepQuestion()
    }

    private func promptStepQuestion() {
        switch step {
        case .collectProject: bot("What project are you working on?")
        case .collectLocation: bot("What city is the job in?")
        case .collectBudget: bot("What’s your rough budget range?")
        case .collectTimeline: bot("When are you hoping to start?")
        case .collectContact: bot("What’s the best email or phone to reach you? (or type “skip”)")
        case .confirm: bot(confirmPrompt())
        default: break
        }
    }

    private func promptNextIfNeeded() {
        // If user asked for summary mid-flow, continue naturally
        if step == .confirm {
            bot("If that looks right, tap Confirm ✅.")
        }
    }

    private func confirmPrompt() -> String {
        """
        Here’s the summary — does this look right?

        \(summaryText())
        """
    }

    private func summaryText() -> String {
        let p = draft.projectType ?? "—"
        let l = draft.location ?? "—"
        let b = draft.budget ?? "—"
        let t = draft.timeline ?? "—"
        let c = draft.contact ?? "—"
        return """
        • Project: \(p)
        • Location: \(l)
        • Budget: \(b)
        • Timeline: \(t)
        • Contact: \(c)
        """
    }

    private func normalizeOther(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "—" : trimmed
    }

    private func inferProjectType(from input: String) -> String? {
        let s = input.lowercased()
        if s.contains("bath") || s.contains("shower") || s.contains("tub") || s.contains("vanity") {
            return "Bathroom remodel"
        }
        if s.contains("kitchen") || s.contains("cabinet") || s.contains("counter") {
            return "Kitchen refresh"
        }
        if s.contains("floor") || s.contains("tile") || s.contains("lvp") || s.contains("hardwood") {
            return "Flooring"
        }
        if s.contains("paint") || s.contains("drywall") {
            return "Paint"
        }
        return nil
    }

    private func isValidEmail(_ s: String) -> Bool {
        // lightweight check for POC
        s.contains("@") && s.contains(".") && s.count >= 6
    }

    private func isValidPhone(_ s: String) -> Bool {
        let digits = s.filter { $0.isNumber }
        return digits.count >= 10 && digits.count <= 15
    }

    // MARK: - Message helpers

    private func bot(_ text: String) {
        messages.append(ChatMessage(role: .bot, text: text))
    }

    private func user(_ text: String) {
        messages.append(ChatMessage(role: .user, text: text))
    }
}

// MARK: - Views

struct ContentView: View {
    @StateObject private var vm = IntakeViewModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(vm.messages) { msg in
                                MessageBubble(message: msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                    .onChange(of: vm.messages) { _, _ in
                        if let last = vm.messages.last {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }

                Divider()

                // Quick reply chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(vm.suggestions(), id: \.self) { s in
                            Button {
                                vm.tapSuggestion(s)
                            } label: {
                                Text(s)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Color(.secondarySystemBackground))
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }

                // Input bar
                HStack(spacing: 10) {
                    TextField("Type your message…", text: $vm.inputText)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit {
                            vm.send(vm.inputText)
                            vm.inputText = ""
                        }

                    Button {
                        vm.send(vm.inputText)
                        vm.inputText = ""
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(12)
                .background(Color(.systemBackground))
            }
            .navigationTitle("Renovate POC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Restart") { vm.start() }
                }
            }
        }
    }
}

struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .bot {
                bubble(text: message.text, isUser: false)
                Spacer(minLength: 40)
            } else {
                Spacer(minLength: 40)
                bubble(text: message.text, isUser: true)
            }
        }
    }

    private func bubble(text: String, isUser: Bool) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(isUser ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isUser ? Color.accentColor : Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color(.separator).opacity(isUser ? 0 : 0.35), lineWidth: 1)
            )
    }
}

#Preview {
    ContentView()
}
