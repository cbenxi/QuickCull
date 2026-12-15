import Foundation

/// Rules for changing the clean-up scope. A scope change clears every mark and the undo history,
/// so the page asks for confirmation whenever it holds at least one mark.
enum ScopeSwitchPolicy {
    static func needsConfirmation(_ session: CullSession) -> Bool {
        session.keepCount > 0 || session.deleteCount > 0
    }

    static func confirmationMessage(_ session: CullSession) -> String {
        "切换范围会清空当前 \(session.markCount) 项标记，是否继续？"
    }
}
