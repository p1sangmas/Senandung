//  LiveActivityManager.swift
//  Owns the one Live Activity, and never updates it faster than iOS will redraw it.

import ActivityKit
import Foundation

@MainActor
final class LiveActivityManager {
    typealias State = LyricsActivityAttributes.ContentState

    /// A card that gets no update for this long says that the lyrics stopped.
    private static let staleAfter: TimeInterval = 10 * 60
    /// So an unchanged card is sent again now and then while the app is alive.
    private static let refreshAfter: TimeInterval = 4 * 60

    /// iOS slows down cards that update too often, at a rate that Apple doesn't publish. This allows
    /// a short burst (a new song, a seek) and an average of one update per 1.8 seconds.
    private static let burst = 5
    private static let burstWindow: TimeInterval = 9

    private var activity: Activity<LyricsActivityAttributes>?
    private var pending: State?
    private var lastSent: State?
    private var sentAt: [Date] = []
    private var sender: Task<Void, Never>?

    var isRunning: Bool { activity.map(Self.isAlive) ?? false }

    static var isAllowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Starts the card, or takes over one that an earlier launch left behind.
    func start(with state: State) throws {
        if !isRunning {
            let running = Activity<LyricsActivityAttributes>.activities.filter(Self.isAlive)
            activity = running.first
            for extra in running.dropFirst() {
                Task { await extra.end(nil, dismissalPolicy: .immediate) }
            }
        }
        if activity == nil {
            activity = try Activity.request(attributes: LyricsActivityAttributes(), content: Self.content(state), pushType: nil)
            lastSent = state
            sentAt = [.now]
        }
        update(state)
    }

    /// Only the newest state counts: fast skipping never queues up old lines.
    func update(_ state: State) {
        guard isRunning else { return }
        let isOld = Date.now.timeIntervalSince(sentAt.last ?? .distantPast) > Self.refreshAfter
        guard state != (pending ?? lastSent) || isOld else { return }
        pending = state
        guard sender == nil else { return }
        sender = Task { [weak self] in await self?.sendPending() }
    }

    /// For a tap on the card, which must show right away. It doesn't count, or the next lines would come late.
    func sendNow() {
        guard let activity, let next = pending else { return }
        sender?.cancel()
        sender = nil
        pending = nil
        lastSent = next
        Task { await activity.update(Self.content(next)) }
    }

    /// Also ends a card that an earlier launch left behind.
    func end() async {
        sender?.cancel()
        sender = nil
        pending = nil
        lastSent = nil
        activity = nil
        for ending in Activity<LyricsActivityAttributes>.activities { await ending.end(nil, dismissalPolicy: .immediate) }
    }

    private func sendPending() async {
        defer { if !Task.isCancelled { sender = nil } }
        while pending != nil {
            if sentAt.count >= Self.burst {
                let wait = Self.burstWindow - Date.now.timeIntervalSince(sentAt[sentAt.count - Self.burst])
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            }
            guard !Task.isCancelled, let activity, let next = pending else { return }
            pending = nil
            lastSent = next
            sentAt = sentAt.suffix(Self.burst) + [.now]
            await activity.update(Self.content(next))
        }
    }

    private static func isAlive(_ activity: Activity<LyricsActivityAttributes>) -> Bool {
        activity.activityState == .active || activity.activityState == .stale
    }

    private static func content(_ state: State) -> ActivityContent<State> {
        ActivityContent(state: state, staleDate: .now + staleAfter, relevanceScore: 100)
    }
}
