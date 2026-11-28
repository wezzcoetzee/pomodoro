import Foundation

enum TicketKind: String, Codable {
    case jira
    case github
    case none
}

struct TicketRef: Equatable {
    let raw: String
    let kind: TicketKind
    let displayBadge: String
    let deepLink: URL?
}

enum TicketRefParser {
    private static let jiraKeyPattern = "^[A-Z][A-Z0-9]*-[0-9]+$"
    private static let jiraBrowseURLPattern = "^https://[A-Za-z0-9.-]+\\.atlassian\\.net/browse/([A-Z][A-Z0-9]*-[0-9]+)/?$"
    private static let githubURLPattern = "^https://github\\.com/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)/(?:issues|pull)/([0-9]+)/?$"
    private static let githubShorthandPattern = "^([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)#([0-9]+)$"

    /// Bare keys (`IV-123`) only get a link when `jiraSite` is known; pasted
    /// browse URLs and GitHub references carry their own.
    static func parse(_ input: String, jiraSite: URL? = nil) -> TicketRef? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let key = firstMatch(jiraKeyPattern, in: trimmed) {
            return TicketRef(
                raw: trimmed,
                kind: .jira,
                displayBadge: key,
                deepLink: jiraSite?.appendingPathComponent("browse").appendingPathComponent(key)
            )
        }

        if let key = capturedGroups(jiraBrowseURLPattern, in: trimmed, count: 1)?[0] {
            return TicketRef(
                raw: trimmed,
                kind: .jira,
                displayBadge: key,
                deepLink: URL(string: trimmed)
            )
        }

        if let groups = capturedGroups(githubURLPattern, in: trimmed, count: 3) {
            let repo = groups[1]
            let number = groups[2]
            return TicketRef(
                raw: trimmed,
                kind: .github,
                displayBadge: "\(repo)#\(number)",
                deepLink: URL(string: trimmed)
            )
        }

        if let groups = capturedGroups(githubShorthandPattern, in: trimmed, count: 3) {
            let owner = groups[0]
            let repo = groups[1]
            let number = groups[2]
            return TicketRef(
                raw: trimmed,
                kind: .github,
                displayBadge: "\(repo)#\(number)",
                deepLink: URL(string: "https://github.com/\(owner)/\(repo)/issues/\(number)")
            )
        }

        return nil
    }

    /// Normalizes a Jira site as typed in Settings: `team.atlassian.net`,
    /// `https://team.atlassian.net/` and a self-hosted `https://jira.corp.com/jira`
    /// all work. Anything that isn't an https URL with a host is rejected.
    static func siteURL(from input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme, encodingInvalidCharacters: false), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }

    private static func firstMatch(_ pattern: String, in string: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(string.startIndex..., in: string)
        guard let match = regex.firstMatch(in: string, range: range),
            let matchRange = Range(match.range, in: string)
        else { return nil }
        return String(string[matchRange])
    }

    private static func capturedGroups(_ pattern: String, in string: String, count: Int) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(string.startIndex..., in: string)
        guard let match = regex.firstMatch(in: string, range: range), match.numberOfRanges > count else { return nil }
        var result: [String] = []
        for i in 1...count {
            guard let groupRange = Range(match.range(at: i), in: string) else { return nil }
            result.append(String(string[groupRange]))
        }
        return result
    }
}
