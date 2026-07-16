import Foundation

/// Shared runtime refs that AppKit entry points (Dock reopen) can reach.
@MainActor
enum AppRuntime {
    static weak var model: AppModel?
}
