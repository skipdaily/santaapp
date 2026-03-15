import Foundation

/// Represents a single message in the conversation transcript.
struct ConversationMessage: Identifiable, Equatable {
    let id: String
    let role: MessageRole
    var text: String
    let timestamp: Date
    var isComplete: Bool

    enum MessageRole: String, Codable {
        case user
        case assistant
        case system
    }

    init(
        id: String = UUID().uuidString,
        role: MessageRole,
        text: String,
        isComplete: Bool = false
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = Date()
        self.isComplete = isComplete
    }
}
