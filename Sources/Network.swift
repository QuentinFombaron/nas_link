import Foundation

/// Messages clairs pour les erreurs réseau (mises à jour, téléchargement des composants).
enum NetworkErrors {
    /// Vrai si l'erreur montre que ce Mac n'a pas d'accès à Internet.
    static func isOffline(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
                .internationalRoamingOff, .callIsActive].contains(code)
    }

    /// Traduit une erreur en phrase compréhensible. `service` désigne le site visé,
    /// par exemple « GitHub » ou « le site de rclone ».
    /// Les erreurs déjà rédigées pour l'utilisateur (NASLinkError) sont rendues telles quelles.
    static func describe(_ error: Error, service: String) -> String {
        if let error = error as? NASLinkError { return error.message }
        guard let code = (error as? URLError)?.code else { return error.localizedDescription }
        if isOffline(error) {
            return "Ce Mac n'est pas connecté à Internet. Vérifiez le Wi-Fi ou le câble réseau, puis réessayez."
        }
        switch code {
        case .timedOut:
            return "\(service.capitalizedFirst) ne répond pas. La connexion est peut-être lente ou filtrée. Réessayez dans quelques minutes."
        case .cannotFindHost, .dnsLookupFailed:
            return "\(service.capitalizedFirst) est introuvable. Le réseau de ce Mac bloque peut-être ce site (pare-feu, filtrage d'entreprise). Réessayez depuis un autre réseau ou contactez le support."
        case .cannotConnectToHost:
            return "\(service.capitalizedFirst) refuse la connexion. Le réseau de ce Mac bloque peut-être ce site. Réessayez plus tard ou depuis un autre réseau."
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
             .clientCertificateRequired:
            return "\(service.capitalizedFirst) n'a pas pu établir de connexion sécurisée. Vérifiez la date et l'heure du Mac. Un pare-feu ou un proxy du réseau intercepte peut-être les connexions."
        case .cancelled:
            return "Le téléchargement a été interrompu."
        default:
            return "\(service.capitalizedFirst) est injoignable : \(error.localizedDescription)"
        }
    }

    /// Message pour une réponse HTTP inattendue.
    static func describe(status: Int?, service: String) -> String {
        switch status {
        case 403, 429:
            return "\(service.capitalizedFirst) limite les téléchargements pour le moment. Réessayez dans une heure."
        case 404:
            return "Fichier introuvable chez \(service). Contactez le support."
        case let status? where status >= 500:
            return "\(service.capitalizedFirst) rencontre un problème temporaire (erreur \(status)). Réessayez plus tard."
        case let status?:
            return "\(service.capitalizedFirst) a répondu de façon inattendue (erreur \(status)). Réessayez plus tard."
        case nil:
            return "\(service.capitalizedFirst) a envoyé une réponse illisible. Réessayez plus tard."
        }
    }
}

extension String {
    /// « le site de rclone » → « Le site de rclone ».
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
