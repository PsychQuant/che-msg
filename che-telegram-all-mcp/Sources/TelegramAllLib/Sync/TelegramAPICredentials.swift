import Foundation

/// The Telegram API credentials in the Keychain, which only the sync process reads (PsychQuant/che-msg#62). They
/// are not cases of `KeychainCredential`: the server cannot ask for them, and its wrapper exports them.
public enum KeychainAPICredential: String, CaseIterable, Sendable {
    case id = "TELEGRAM_API_ID"
    case hash = "TELEGRAM_API_HASH"
}

/// Where the sync process looks the API credentials up; tests inject a fake.
public protocol KeychainAPICredentialSource: Sendable {
    func lookup(_ credential: KeychainAPICredential) async -> KeychainLookup
}

/// The API credentials TDLib needs before it can do anything. A process that launchd starts has no variables
/// from the wrapper, so the Keychain is the other source.
public struct TelegramAPICredentials: Equatable, Sendable, CustomStringConvertible {
    public let apiId: Int
    public let apiHash: String

    public init(apiId: Int, apiHash: String) {
        self.apiId = apiId
        self.apiHash = apiHash
    }

    /// Never shows the hash.
    public var description: String { "TelegramAPICredentials(apiId: \(apiId), apiHash: <redacted>)" }

    /// Why there are no credentials: which item, never its value.
    public struct Missing: LocalizedError, Equatable {
        public let credential: KeychainAPICredential
        let reason: String

        public var errorDescription: String? {
            "the environment has no complete API credentials, and \(credential.rawValue) in the Keychain "
                + "(account \(SecurityCLICredentialSource.account)) \(reason)"
        }
    }

    /// Both from `environment`, or else both from `keychain`: an ID and a hash from two places need not belong to
    /// one Telegram app. The ID is a whole number.
    public static func find(environment: [String: String],
                            keychain: KeychainAPICredentialSource) async throws -> TelegramAPICredentials {
        if let id = environment[KeychainAPICredential.id.rawValue].flatMap(Int.init),
           let hash = environment[KeychainAPICredential.hash.rawValue], !hash.isEmpty {
            return TelegramAPICredentials(apiId: id, apiHash: hash)
        }
        let id = await keychain.lookup(.id), hash = await keychain.lookup(.hash)
        guard let number = Int(try value(id, of: .id)) else { throw Missing(credential: .id, reason: "is not a number") }
        return TelegramAPICredentials(apiId: number, apiHash: try value(hash, of: .hash))
    }

    private static func value(_ lookup: KeychainLookup, of credential: KeychainAPICredential) throws -> String {
        switch lookup {
        case .found(let value): return value
        case .absent: throw Missing(credential: credential, reason: "is not stored")
        case .timedOut: throw Missing(credential: credential, reason: "did not answer in time; the Keychain is probably locked")
        case .unavailable: throw Missing(credential: credential, reason: "could not be read")
        }
    }
}
