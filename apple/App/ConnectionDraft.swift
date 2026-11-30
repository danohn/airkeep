import Foundation
import Network

struct ConnectionDraft: Equatable {
    var hosted: Bool
    var host: String
    var port: String

    init(endpoint: String) {
        hosted = endpoint == SharedConfiguration.hostedEndpoint || endpoint.isEmpty
        let url = hosted ? nil : URLComponents(string: endpoint)
        host = url?.host ?? ""
        port = url?.port.map(String.init) ?? ""
    }

    static func saved(from defaults: UserDefaults = .standard) -> Self {
        var draft = Self(endpoint: SharedConfiguration.endpoint)
        if let hosted = defaults.object(forKey: "onboardingHosted") as? Bool {
            draft.hosted = hosted
            draft.host = defaults.string(forKey: "onboardingHost") ?? ""
            draft.port = defaults.string(forKey: "onboardingPort") ?? ""
        }
        return draft
    }

    static func resetOnboarding(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: "onboardingCompleted")
        defaults.removeObject(forKey: "onboardingHosted")
        defaults.removeObject(forKey: "onboardingHost")
        defaults.removeObject(forKey: "onboardingPort")
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(hosted, forKey: "onboardingHosted")
        defaults.set(host, forKey: "onboardingHost")
        defaults.set(port, forKey: "onboardingPort")
    }

    var endpoint: String {
        get throws {
            if hosted { return SharedConfiguration.hostedEndpoint }
            let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
            let ipv6 = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
            let address: String
            if IPv6Address(ipv6) != nil, !ipv6.contains("%") {
                address = "[\(ipv6)]"
            } else if IPv4Address(host) != nil || Self.isHostname(host) {
                address = host
            } else {
                throw AddressError.host
            }
            let port = port.trimmingCharacters(in: .whitespacesAndNewlines)
            if !port.isEmpty {
                guard port.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(port), (1...65535).contains(number) else {
                    throw AddressError.port
                }
                return try RelayOAuth.origin("https://\(address):\(number)")
            }
            return try RelayOAuth.origin("https://\(address)")
        }
    }

    private static func isHostname(_ host: String) -> Bool {
        guard host.utf8.count <= 253, host.utf8.contains(where: { (65...90).contains($0) || (97...122).contains($0) }) else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.allSatisfy { label in
            !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-" && label.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
            }
        }
    }

    enum AddressError: LocalizedError {
        case host, port
        var errorDescription: String? {
            switch self {
            case .host: "Enter a hostname or IP address, without https:// or a path."
            case .port: "Enter a port between 1 and 65535, or leave it blank for 443."
            }
        }
    }
}
