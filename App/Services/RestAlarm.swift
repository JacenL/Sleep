import AlarmKit
import Foundation
import SwiftUI

enum AlarmAccess: Sendable { case undecided, allowed, denied }

/// iOS's alarms, as far as a planned rest needs them.
@MainActor
protocol AlarmSource: AnyObject {
    var access: AlarmAccess { get }
    /// Asks the first time. False if alarms are off for the app.
    func authorize() async throws -> Bool
    func schedule(_ id: UUID, at time: Date) async throws
    /// Cancels it, or stops it if it is ringing. Read `list` afterwards to see whether that worked.
    func remove(_ id: UUID)
    /// This app's alarms, set or ringing.
    func list() throws -> Set<UUID>
    func changes() -> AsyncStream<Void>
}

nonisolated private struct RestAlarmData: AlarmMetadata {}

final class SystemAlarms: AlarmSource {
    private var manager: AlarmManager { .shared }

    var access: AlarmAccess {
        switch manager.authorizationState {
        case .authorized: .allowed
        case .denied: .denied
        default: .undecided
        }
    }

    func authorize() async throws -> Bool {
        access == .undecided ? try await Self.ask() : access == .allowed
    }

    func schedule(_ id: UUID, at time: Date) async throws { try await Self.set(id, at: time, tint: Palette.accent) }

    // The manager isn't Sendable, so its async calls are made where it isn't shared with the main actor.
    nonisolated private static func ask() async throws -> Bool {
        try await AlarmManager.shared.requestAuthorization() == .authorized
    }

    nonisolated private static func set(_ id: UUID, at time: Date, tint: Color) async throws {
        // The label can show on a locked screen, so it says nothing about sleep.
        let title: LocalizedStringResource = "Rest time is up"
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = .init(title: title)
        } else {
            alert = .init(title: title, stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle"))
        }
        let attributes = AlarmAttributes<RestAlarmData>(presentation: AlarmPresentation(alert: alert), tintColor: tint)
        do {
            _ = try await AlarmManager.shared.schedule(id: id, configuration: .alarm(schedule: .fixed(time), attributes: attributes))
        } catch AlarmManager.AlarmError.maximumLimitReached {
            throw RestError.alarmLimit
        }
    }

    func remove(_ id: UUID) {
        // Which one applies depends on whether it is ringing, and that can change between asking and acting.
        do { try manager.cancel(id: id) } catch { try? manager.stop(id: id) }
        if (try? list().contains(id)) == true { try? manager.stop(id: id) }
    }

    func list() throws -> Set<UUID> { Set(try manager.alarms.map(\.id)) }

    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await _ in AlarmManager.shared.alarmUpdates { continuation.yield() }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// For previews, tests and invented histories.
final class MemoryAlarms: AlarmSource {
    struct Failure: Error {}
    var access = AlarmAccess.undecided
    var answer = AlarmAccess.allowed
    var set: [UUID: Date] = [:]
    /// Runs while iOS is being asked, for changing something in the middle.
    var whileAsking: () async -> Void = {}
    var whileScheduling: () async -> Void = {}
    var scheduleFailure: (any Error)?
    /// Fails after the alarm was set.
    var failsLate = false
    var listFails = false
    var removeFails = false
    private(set) var requests = 0
    private(set) var schedules = 0
    private var listeners: [AsyncStream<Void>.Continuation] = []

    func authorize() async throws -> Bool {
        if access == .undecided {
            requests += 1
            await whileAsking()
            access = answer
        }
        return access == .allowed
    }

    func schedule(_ id: UUID, at time: Date) async throws {
        schedules += 1
        await whileScheduling()
        if failsLate { set[id] = time }
        if let scheduleFailure { throw scheduleFailure }
        set[id] = time
    }

    func remove(_ id: UUID) { if !removeFails { set[id] = nil } }

    func list() throws -> Set<UUID> {
        if listFails { throw Failure() }
        return Set(set.keys)
    }

    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        listeners.append(continuation)
        return stream
    }

    /// The user stops it on the lock screen.
    func stopOutsideTheApp(_ id: UUID) {
        set[id] = nil
        for listener in listeners { listener.yield() }
    }
}
