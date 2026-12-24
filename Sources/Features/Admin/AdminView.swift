import SwiftUI

/// What an admin account opens into, instead of the member screen.
struct AdminView: View {
    private enum Page { case members, suggestions, account }
    @State private var page: Page = Launch.screen == "suggestions" ? .suggestions : .members

    var body: some View {
        TabView(selection: $page) {
            Tab("Members", systemImage: "person.2.fill", value: .members) { MembersView() }
            Tab("Suggestions", systemImage: "lightbulb.fill", value: .suggestions) { SuggestionsView() }
            Tab("Account", systemImage: "person.crop.circle.fill", value: .account) { AdminAccountView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

private struct AdminBackground: View {
    var body: some View {
        LoungeBackground()
            .overlay { Theme.ink.opacity(0.62).ignoresSafeArea() }
    }
}

private extension View {
    func adminPage(_ title: String) -> some View {
        background { AdminBackground() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    func card() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(Theme.ink.opacity(0.25)), in: .rect(cornerRadius: 24))
    }
}

// MARK: - Members

struct MembersView: View {
    @Environment(AppModel.self) private var model
    @State private var page: MemberPage?
    @State private var search = ""
    @State private var problem: String?
    @State private var path: [Member] = []
    @State private var adding = Launch.screen == "new"

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Stat(value: page?.total, label: "Members")
                        Stat(value: page?.studying, label: "Studying now")
                        Stat(value: page?.gaming, label: "Playing now")
                    }
                    if let problem { ErrorLine(text: problem).padding(.vertical, 4) }
                    ForEach(page?.members ?? []) { member in
                        NavigationLink(value: member) { MemberRow(member: member) }.buttonStyle(.plain)
                    }
                    if let page, page.members.isEmpty {
                        ContentUnavailableView(
                            search.isEmpty ? "No members yet" : "No match",
                            systemImage: "person.crop.circle.badge.questionmark",
                            description: Text(search.isEmpty ? "Tap + to create the first account."
                                                             : "Try a different name or phone number."))
                            .padding(.top, 40)
                    } else if page == nil, problem == nil {
                        ProgressView().padding(.top, 60)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable { await load() }
            .adminPage("Members")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Image("Logo").resizable().scaledToFit().frame(width: 92).accessibilityLabel("Cavey")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New member", systemImage: "plus") { adding = true }
                }
            }
            .sheet(isPresented: $adding) {
                // Straight to the new member, ready for hours to be added.
                NewMemberSheet { path = [$0] }
            }
            .searchable(text: $search, prompt: "Name or phone number")
            .navigationDestination(for: Member.self) { MemberView(member: $0) }
        }
        .task(id: search) {
            if !search.isEmpty {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .onChange(of: path) { if path.isEmpty { Task { await load() } } }
    }

    private func load() async {
        do {
            let fresh = try await model.api.members(search: search)
            if Task.isCancelled { return }
            withAnimation(.smooth) {
                page = fresh
                problem = nil
            }
            if ["member", "custom"].contains(Launch.screen), path.isEmpty, let first = fresh.members.first { path = [first] }
        } catch {
            if Task.isCancelled { return }
            model.handle(error)
            problem = CaveyError.from(error).text
        }
    }
}

private struct Stat: View {
    let value: Int?
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.map(String.init) ?? "–")
                .font(.system(size: 26, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(14)
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct MemberRow: View {
    let member: Member

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(member.fullName).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    if member.isAdmin {
                        Text("Admin").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.gold)
                    }
                }
                Text(PhoneNumber.display(member.phone))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            TimelineView(.periodic(from: .now, by: 5)) { context in
                VStack(alignment: .trailing, spacing: 5) {
                    ForEach(PlanKind.allCases) { kind in
                        let plan = member.plan(kind)
                        let running = plan.isRunning(at: context.date)
                        HStack(spacing: 6) {
                            Text(TimeText.short(plan.remaining(at: context.date))).monospacedDigit()
                            Image(systemName: kind.symbol).font(.system(size: 11)).frame(width: 18)
                        }
                        .font(.system(size: 14, weight: running ? .semibold : .regular))
                        .foregroundStyle(running ? Theme.gold : plan.isLow(at: context.date) ? Theme.red : Theme.cream.opacity(0.75))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(kind.title), \(TimeText.short(plan.remaining(at: context.date))) left\(running ? ", running" : "")")
                    }
                }
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.cream.opacity(0.35))
        }
        .padding(16)
        .contentShape(.rect)
        .card()
    }
}

// MARK: - One member

struct MemberView: View {
    private struct Change: Equatable {
        let kind: PlanKind
        let minutes: Int
    }

    let member: Member
    @Environment(AppModel.self) private var model
    @State private var detail: MemberDetail?
    @State private var busy = false
    @State private var problem: String?
    @State private var customKind: PlanKind?
    @State private var undo: Change?
    @State private var resetting = false
    @State private var newPassword = ""
    @State private var resetDone = false

    private var current: Member { detail?.member ?? member }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 3) {
                    Text(current.fullName).font(.system(size: 26, weight: .semibold)).multilineTextAlignment(.center)
                    Text(PhoneNumber.display(current.phone))
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.secondary)
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
                .padding(.vertical, 8)

                if let problem { ErrorLine(text: problem) }

                ForEach(PlanKind.allCases) { kind in
                    PlanCard(plan: current.plan(kind), kind: kind, busy: busy,
                             add: { add(kind, $0) },
                             custom: { customKind = kind },
                             run: { on in update { try await $0.setSession(member.id, kind: kind, running: on) } })
                }

                if let entries = detail?.entries, !entries.isEmpty { History(entries: entries) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 90)
        }
        .adminPage("")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Reset password", systemImage: "key") {
                        newPassword = ""
                        resetting = true
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { undoBar }
        .sheet(item: $customKind) { kind in
            CustomTimeSheet(kind: kind) { add(kind, $0) }
        }
        .alert("Reset password", isPresented: $resetting) {
            SecureField("New password", text: $newPassword)
            Button("Cancel", role: .cancel) {}
            Button("Reset") { reset() }
        } message: {
            Text("\(current.fullName) will be signed out and needs the new password to get back in. Use at least 8 characters.")
        }
        .alert("Password changed", isPresented: $resetDone) {
            Button("OK") {}
        }
        .sensoryFeedback(.success, trigger: undo) { $1 != nil }
        .sensoryFeedback(.error, trigger: problem) { $1 != nil }
        .task {
            while !Task.isCancelled {
                if !busy, let fresh = try? await model.api.member(member.id), !Task.isCancelled, !busy {
                    withAnimation(.smooth) { detail = fresh }
                }
                if Launch.screen == "custom", customKind == nil { customKind = .gaming }
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .task(id: undo) {
            guard undo != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { withAnimation(.smooth) { undo = nil } }
        }
    }

    @ViewBuilder private var undoBar: some View {
        if let undo {
            HStack(spacing: 14) {
                Text("\(TimeText.signed(undo.minutes * 60)) \(undo.kind.title.lowercased())")
                    .font(.system(size: 16, weight: .medium))
                    .monospacedDigit()
                Button("Undo") { add(undo.kind, -undo.minutes, offerUndo: false) }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.gold)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 20)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.bottom, 14)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func add(_ kind: PlanKind, _ minutes: Int, offerUndo: Bool = true) {
        let before = current.plan(kind).remaining(at: .now)
        update({ try await $0.addTime(member.id, kind: kind, minutes: minutes) }, then: {
            // Taking away more than is left can't be undone exactly, so don't offer it.
            let exact = minutes > 0 || before >= -minutes * 60
            undo = offerUndo && exact ? Change(kind: kind, minutes: minutes) : nil
        })
    }

    private func update(_ work: @escaping (any CaveyAPI) async throws -> MemberDetail, then: @escaping () -> Void = {}) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let fresh = try await work(model.api)
                withAnimation(.smooth) {
                    detail = fresh
                    problem = nil
                    then()
                }
            } catch {
                model.handle(error)
                withAnimation(.smooth) { problem = CaveyError.from(error).text }
            }
        }
    }

    private func reset() {
        guard newPassword.count >= 8 else {
            withAnimation(.smooth) { problem = CaveyError.weakPassword.text }
            return
        }
        Task {
            do {
                try await model.api.resetPassword(member.id, to: newPassword)
                newPassword = ""
                problem = nil
                resetDone = true
            } catch {
                model.handle(error)
                withAnimation(.smooth) { problem = CaveyError.from(error).text }
            }
        }
    }
}

private struct PlanCard: View {
    let plan: Plan
    let kind: PlanKind
    let busy: Bool
    let add: (Int) -> Void
    let custom: () -> Void
    let run: (Bool) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = plan.remaining(at: context.date)
            let running = plan.isRunning(at: context.date)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(kind.title, systemImage: kind.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.gold)
                        Text(TimeText.short(left))
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(plan.isLow(at: context.date) ? Theme.red : Theme.cream)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(running ? "Clock is running" : left > 0 ? "Paused" : "No time left")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    if left > 0 {
                        Button { run(!running) } label: {
                            Label(running ? "Stop" : "Start", systemImage: running ? "stop.fill" : "play.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(running ? Theme.cream : Theme.ink)
                                .frame(minHeight: 32)
                                .padding(.horizontal, 4)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(running ? Theme.red.opacity(0.75) : Theme.gold)
                    }
                }
                ProgressView(value: plan.fraction(at: context.date))
                    .tint(plan.isLow(at: context.date) ? Theme.red : Theme.gold)
                    .accessibilityHidden(true)
                HStack(spacing: 8) {
                    ForEach([30, 60, 120, 300], id: \.self) { minutes in
                        chip(minutes < 60 ? "+\(minutes)m" : "+\(minutes / 60)h",
                             spoken: "Add \(TimeText.short(minutes * 60)) of \(kind.title.lowercased())") { add(minutes) }
                    }
                    chip("Other", spoken: "Add or take away another amount of \(kind.title.lowercased())", action: custom)
                }
            }
        }
        .padding(18)
        .card()
        .disabled(busy)
    }

    private func chip(_ title: String, spoken: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(Theme.cream)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Theme.cream.opacity(0.13), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
    }
}

private struct History: View {
    let entries: [TimeEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("History").font(.system(size: 17, weight: .semibold)).padding(.bottom, 6)
            ForEach(entries) { entry in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(entry)).font(.system(size: 15))
                        Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Text(TimeText.signed(entry.seconds))
                        .font(.system(size: 15, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(entry.seconds > 0 ? Theme.gold : Theme.cream.opacity(0.75))
                }
                .padding(.vertical, 9)
                if entry.id != entries.last?.id { Divider().overlay(Theme.cream.opacity(0.1)) }
            }
        }
        .padding(18)
        .card()
    }

    private func title(_ entry: TimeEntry) -> String {
        switch entry.reason {
        case .added: "\(entry.kind.title) time added"
        case .removed: "\(entry.kind.title) time taken away"
        case .session: entry.kind == .study ? "Study session" : "Gaming session"
        }
    }
}

private struct CustomTimeSheet: View {
    let kind: PlanKind
    let apply: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var takingAway = false
    @State private var hours = 1
    @State private var minutes = 0

    private var total: Int { hours * 60 + minutes }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("Action", selection: $takingAway) {
                    Text("Add").tag(false)
                    Text("Take away").tag(true)
                }
                .pickerStyle(.segmented)
                HStack(spacing: 0) {
                    Picker("Hours", selection: $hours) {
                        ForEach(0...100, id: \.self) { Text("\($0) h").tag($0) }
                    }
                    Picker("Minutes", selection: $minutes) {
                        ForEach(Array(stride(from: 0, through: 55, by: 5)), id: \.self) { Text("\($0) min").tag($0) }
                    }
                }
                .pickerStyle(.wheel)
                .frame(height: 170)
                Button {
                    apply(takingAway ? -total : total)
                    dismiss()
                } label: {
                    Text(total == 0 ? "Choose a time" : "\(takingAway ? "Take away" : "Add") \(TimeText.short(total * 60))")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(total == 0 ? Theme.secondary : takingAway ? .white : Theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                }
                .buttonStyle(.glassProminent)
                .tint(takingAway ? Theme.red : Theme.gold)
                .disabled(total == 0)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 12)
            .navigationTitle("\(kind.title) time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
            }
        }
        .presentationDetents([.height(390)])
    }
}

// MARK: - Suggestions and account

struct SuggestionsView: View {
    @Environment(AppModel.self) private var model
    @State private var items: [Suggestion]?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let problem { ErrorLine(text: problem) }
                    ForEach(items ?? []) { item in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(item.body).font(.system(size: 17)).textSelection(.enabled)
                            Text("\(item.fullName), \(item.createdAt.formatted(.relative(presentation: .named)))")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(18)
                        .card()
                    }
                    if items?.isEmpty == true {
                        ContentUnavailableView("No suggestions yet", systemImage: "lightbulb",
                                               description: Text("What members write in the app shows up here."))
                            .padding(.top, 60)
                    } else if items == nil, problem == nil {
                        ProgressView().padding(.top, 60)
                    }
                }
                .padding(16)
            }
            .refreshable { await load() }
            .adminPage("Suggestions")
        }
        .task { await load() }
    }

    private func load() async {
        do {
            items = try await model.api.suggestions()
            problem = nil
        } catch {
            if Task.isCancelled { return }
            model.handle(error)
            problem = CaveyError.from(error).text
        }
    }
}

struct AdminAccountView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.me?.fullName ?? "Admin").font(.system(size: 20, weight: .semibold))
                    Text(model.me.map { PhoneNumber.display($0.phone) } ?? "")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.secondary)
                }
                .padding(18)
                .card()
                Button { Task { await model.signOut() } } label: {
                    Text("Sign out").font(.system(size: 17, weight: .medium)).frame(maxWidth: .infinity).frame(height: 38)
                }
                .buttonStyle(.glass)
                Spacer()
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .adminPage("Account")
        }
    }
}
