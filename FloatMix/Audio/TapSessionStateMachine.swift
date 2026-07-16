import Foundation

/// Explicit lifecycle for a single-app tap session (testable without Core Audio).
enum TapSessionPhase: Equatable, Sendable {
    case idle
    case creatingTap
    case creatingAggregate
    case startingIO
    case running
    case stopping
    case failed(String)
}

struct TapSessionStateMachine: Equatable, Sendable {
    private(set) var phase: TapSessionPhase = .idle

    mutating func beginStart() throws {
        guard phase == .idle || isFailed else {
            throw TransitionError.invalid(from: phase, event: "beginStart")
        }
        phase = .creatingTap
    }

    mutating func tapCreated() throws {
        guard phase == .creatingTap else {
            throw TransitionError.invalid(from: phase, event: "tapCreated")
        }
        phase = .creatingAggregate
    }

    mutating func aggregateCreated() throws {
        guard phase == .creatingAggregate else {
            throw TransitionError.invalid(from: phase, event: "aggregateCreated")
        }
        phase = .startingIO
    }

    mutating func ioStarted() throws {
        guard phase == .startingIO else {
            throw TransitionError.invalid(from: phase, event: "ioStarted")
        }
        phase = .running
    }

    mutating func beginStop() throws {
        switch phase {
        case .running, .creatingTap, .creatingAggregate, .startingIO, .failed:
            phase = .stopping
        case .idle, .stopping:
            throw TransitionError.invalid(from: phase, event: "beginStop")
        }
    }

    mutating func finishedStop() {
        phase = .idle
    }

    mutating func fail(_ message: String) {
        phase = .failed(message)
    }

    var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    enum TransitionError: Error, Equatable, CustomStringConvertible {
        case invalid(from: TapSessionPhase, event: String)
        var description: String {
            switch self {
            case .invalid(let from, let event):
                return "Invalid transition \(event) from \(from)"
            }
        }
    }
}
