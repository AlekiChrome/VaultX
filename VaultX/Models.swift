//
//  Models.swift
//  VaultX
//
//  Shared data types. VaultItem and VaultCategory are Codable for encrypted persistence.
//

import Foundation
import SwiftUI

// MARK: - Contact

struct Contact: Identifiable {
    let id    = UUID()
    let name: String
    let initials: String
    let color: Color
}

// MARK: - Messages

struct MessageThread: Identifiable {
    let id         = UUID()
    let contact:     Contact
    let lastMessage: String
    let timestamp:   Date
    let unreadCount: Int
}

struct ChatMessage: Identifiable {
    let id        = UUID()
    let text:       String
    let isSent:     Bool
    let timestamp:  Date
}

// MARK: - Vault Category

enum VaultCategory: String, CaseIterable, Hashable, Codable {
    case password = "Passwords"
    case note     = "Notes"
    case card     = "Cards"
    case document = "Documents"

    var icon: String {
        switch self {
        case .password: return "key.fill"
        case .note:     return "note.text"
        case .card:     return "creditcard.fill"
        case .document: return "doc.fill"
        }
    }

    var color: Color {
        switch self {
        case .password: return .vxAccent
        case .note:     return .vxOrange
        case .card:     return .vxPurple
        case .document: return .vxRed
        }
    }
}

// MARK: - Vault Item

struct VaultItem: Identifiable, Codable {
    let id:        UUID
    let title:     String
    let subtitle:  String
    /// The password, or the full text of a note or document.
    /// Nil for items saved before this field existed.
    let content:   String?
    let category:  VaultCategory
    var isFavorite: Bool
    let dateAdded:  Date

    init(
        id:         UUID          = UUID(),
        title:      String,
        subtitle:   String,
        content:    String?       = nil,
        category:   VaultCategory,
        isFavorite: Bool          = false
    ) {
        self.id         = id
        self.title      = title
        self.subtitle   = subtitle
        self.content    = content
        self.category   = category
        self.isFavorite = isFavorite
        self.dateAdded  = Date()
    }
}

// MARK: - Calls

enum CallType {
    case incoming, outgoing, missed

    var icon: String {
        switch self {
        case .incoming: return "phone.arrow.down.left.fill"
        case .outgoing: return "phone.arrow.up.right.fill"
        case .missed:   return "phone.arrow.down.left.fill"
        }
    }

    var label: String {
        switch self {
        case .incoming: return "Incoming"
        case .outgoing: return "Outgoing"
        case .missed:   return "Missed"
        }
    }

    var color: Color {
        switch self {
        case .incoming: return .vxAccent
        case .outgoing: return .vxPurple
        case .missed:   return .vxRed
        }
    }
}

struct CallRecord: Identifiable {
    let id:       UUID = UUID()
    let contact:  Contact
    let type:     CallType
    let timestamp: Date
    let duration: TimeInterval?
}
