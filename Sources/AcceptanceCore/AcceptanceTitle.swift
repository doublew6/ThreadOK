import Foundation

public enum LabelLanguage: String, CaseIterable, Sendable {
    case chinese
    case english

    public func label(accepted: Bool) -> String {
        switch (self, accepted) {
        case (.chinese, false): "【待验收】"
        case (.chinese, true): "【已验收】"
        case (.english, false): "[Pending review]"
        case (.english, true): "[Accepted]"
        }
    }
}

public struct AcceptanceTitle: Equatable, Sendable {
    public let original: String
    public let accepted: Bool
    public let isMarked: Bool

    public init(_ title: String) {
        for language in LabelLanguage.allCases {
            for accepted in [false, true] {
                let label = language.label(accepted: accepted)
                if title.lowercased().hasPrefix(label.lowercased()) {
                    self.init(removing: label.count, from: title, accepted: accepted)
                    return
                }
            }
        }

        for (label, accepted) in [("已验收", true), ("待验收", false), ("未验收", false), ("未检验", false)] {
            if title.hasPrefix(label + " ") {
                self.init(removing: label.count, from: title, accepted: accepted)
                return
            }
        }

        self.init(original: title, accepted: false, isMarked: false)
    }

    private init(removing count: Int, from title: String, accepted: Bool) {
        let remainder = title.dropFirst(count)
        let original = remainder.first == " " ? remainder.dropFirst() : remainder
        self.init(original: String(original), accepted: accepted, isMarked: true)
    }

    private init(original: String, accepted: Bool, isMarked: Bool) {
        self.original = original
        self.accepted = accepted
        self.isMarked = isMarked
    }

    public func formatted(accepted: Bool, in language: LabelLanguage) -> String {
        let prefix = language.label(accepted: accepted)
        return original.isEmpty ? prefix : "\(prefix) \(original)"
    }
}
