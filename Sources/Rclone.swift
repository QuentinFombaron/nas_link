import Foundation

struct NASLinkError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Opérations communes autour de rclone.
enum Rclone {
    /// Prépare l'environnement de connexion. Le mot de passe passe par
    /// l'entrée standard de rclone, jamais par un argument de commande.
    static func environment(for config: NASConfig, password: String, rclone: String) async throws -> [String: String] {
        let result = await Shell.run(rclone, ["obscure", "-"], stdin: password + "\n", timeout: 10)
        let obscured = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.status == 0, !obscured.isEmpty else {
            throw NASLinkError("Préparation du mot de passe impossible : \(result.lastErrorLine)")
        }
        return config.environment(obscuredPassword: obscured)
    }

    /// Vérifie l'accès au NAS en listant ses dossiers.
    static func testConnection(_ config: NASConfig, password: String, rclone: String) async -> Result<Int, NASLinkError> {
        let env: [String: String]
        do {
            env = try await environment(for: config, password: password, rclone: rclone)
        } catch {
            return .failure(NASLinkError(error.localizedDescription))
        }
        let result = await Shell.run(
            rclone,
            ["lsd", config.remote, "--contimeout", "10s", "--timeout", "20s",
             "--low-level-retries", "1", "--retries", "1"],
            environment: env, timeout: 40)

        if result.status == 0 {
            return .success(result.stdout.split(separator: "\n").count)
        }
        let line = result.lastErrorLine
        let lower = line.lowercased()
        if line.contains("401") || lower.contains("unauthorized") {
            return .failure(NASLinkError("Identifiant ou mot de passe refusé."))
        }
        if lower.contains("no such host") || lower.contains("timeout") || lower.contains("connection refused") {
            return .failure(NASLinkError("NAS injoignable. Vérifiez l'adresse et le port."))
        }
        if lower.contains("certificate") || lower.contains("x509") {
            return .failure(NASLinkError("Le certificat HTTPS du NAS n'est pas valide."))
        }
        return .failure(NASLinkError(line))
    }
}
