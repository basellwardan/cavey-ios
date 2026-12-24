import SwiftUI

/// Laid out in fractions of the screen, measured from the reference design.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var zoom
    @State private var revealed = false
    @State private var suggesting = false
    @State private var showAccount = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                // The logo itself is drawn by RootView. Tapping it opens the account.
                Button { showAccount = true } label: { Color.clear.contentShape(.rect) }
                    .frame(width: 150, height: 52)
                    .accessibilityLabel("Account")
                    .position(x: w / 2, y: h * 0.105)

                if let notice = model.notice {
                    Text(notice)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .position(x: w / 2, y: h * 0.150)
                        .transition(.opacity)
                }

                HStack(spacing: w * 0.092) {
                    ForEach(PlanKind.allCases) { kind in
                        PlanGauge(plan: model.me?.plan(kind), kind: kind, revealed: revealed)
                    }
                }
                .position(x: w / 2, y: h * 0.237)
                .modifier(Rise(shown: revealed, delay: 0.05))

                suggestionCard
                    .frame(width: min(w * 0.54, 230), height: min(h * 0.195, 176))
                    .position(x: w / 2, y: h * 0.700)
                    .modifier(Rise(shown: revealed, delay: 0.16))

                ArcSlider()
                    .frame(width: w, height: h * 0.2)
                    .position(x: w / 2, y: h * 0.9)
                    .modifier(Rise(shown: revealed, delay: 0.26))
            }
        }
        .ignoresSafeArea()
        .sheet(isPresented: $suggesting) {
            SuggestionSheet().navigationTransition(.zoom(sourceID: "suggestion", in: zoom))
        }
        .sheet(isPresented: $showAccount) { AccountSheet() }
        .onAppear {
            revealed = true
            if Launch.screen == "account" { showAccount = true }
        }
        .task {
            if Launch.screen == "suggest" {
                try? await Task.sleep(for: .seconds(1))
                suggesting = true
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if scenePhase == .active { await model.refresh() }
            }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await model.refresh() } }
        }
    }

    private var suggestionCard: some View {
        Button { suggesting = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Text("Suggestion")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.cream)
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondary)
                        .scaleEffect(x: -1)
                }
                Text("What should we add or fix?")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("Write to us")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.cream)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(Theme.cream.opacity(0.14), in: .capsule)
            }
            .padding(18)
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .glassEffect(.clear.tint(Theme.ink.opacity(0.30)).interactive(), in: .rect(cornerRadius: 14))
        .matchedTransitionSource(id: "suggestion", in: zoom)
    }
}

private struct Rise: ViewModifier {
    let shown: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 36)
            .animation(.spring(duration: 0.8, bounce: 0.16).delay(delay), value: shown)
    }
}

struct SuggestionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false
    @State private var sent = false
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var ready: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Group {
                if sent {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Theme.gold)
                        Text("Sent. Thank you.").font(.system(size: 20, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.blurReplace)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("What should we add or fix at Cavey?", text: $text, axis: .vertical)
                            .font(.system(size: 18))
                            .lineLimit(5...10)
                            .focused($focused)
                            .onChange(of: text) { if text.count > 1000 { text = String(text.prefix(1000)) } }
                        if let problem { ErrorLine(text: problem) }
                        Spacer(minLength: 0)
                    }
                    .padding(22)
                }
            }
            .navigationTitle("Suggestion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send", systemImage: "arrow.up", action: send)
                            .disabled(ready.isEmpty || busy)
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .sensoryFeedback(.success, trigger: sent)
        .onAppear { focused = Launch.screen == nil }
    }

    private func send() {
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do {
                try await model.api.sendSuggestion(ready)
                withAnimation(.smooth) { sent = true }
                try? await Task.sleep(for: .seconds(1.6))
                dismiss()
            } catch {
                withAnimation(.smooth) { problem = CaveyError.from(error).text }
            }
        }
    }
}

struct AccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 6) {
            Text(model.me?.fullName ?? "Cavey member")
                .font(.system(size: 24, weight: .semibold))
            Text(model.me?.contact ?? "")
                .font(.system(size: 16))
                .foregroundStyle(Theme.secondary)
            Button {
                dismiss()
                Task { await model.signOut() }
            } label: {
                Text("Sign out")
                    .font(.system(size: 17, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
            }
            .buttonStyle(.glass)
            .padding(.top, 22)
        }
        .padding(24)
        .presentationDetents([.height(220)])
        .presentationDragIndicator(.visible)
    }
}
