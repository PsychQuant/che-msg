import Foundation
import SlackWebLib

/// One workspace as Slack's `localConfig_v2` describes it: an element of the
/// list the console command copies, or a team in the desktop app's own copy.
/// Decoding never fails: a field that is missing or not a string is nil, and
/// a value that is not an object has every field nil.
///
/// An incomplete entry may still hold a token, so it is never printed; what
/// a caller may say about it is `missingFields`, which are fixed names.
struct WorkspaceEntry: Decodable {
    /// The fields, in the order the console command copies them.
    enum Field: String, CodingKey, CaseIterable {
        case id, domain, name, token
        case userID = "user_id"

        /// Every field but `user_id`: an import stores the user id that
        /// `auth.test` answers, never this one.
        static let required = Set(allCases).subtracting([.userID])
    }

    private let values: [Field: String]

    init(from decoder: Decoder) throws {
        let object = try? decoder.container(keyedBy: Field.self)
        var values: [Field: String] = [:]
        for field in Field.allCases {
            if let value = try? object?.decodeIfPresent(String.self, forKey: field) { values[field] = value }
        }
        self.values = values
    }

    /// The required fields that were missing or not a string; empty when
    /// complete.
    var missingFields: Set<Field> { Field.required.subtracting(values.keys) }

    /// The token, whether or not the rest is complete, so that it can be
    /// scrubbed from output.
    var token: String? { values[.token] }

    /// The workspace and its token, or nil when a required field is
    /// missing. Without a `user_id` the workspace has an empty one until
    /// `auth.test` has answered.
    var candidate: ImportCandidate? {
        guard let id = values[.id], let domain = values[.domain], let name = values[.name],
              let token = values[.token] else { return nil }
        let workspace = SlackWorkspace(teamID: id, domain: domain, name: name, userID: values[.userID] ?? "")
        return ImportCandidate(workspace: workspace, token: token)
    }
}
