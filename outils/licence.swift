// Outil de licence NASLink, à garder pour vous : ne le donnez jamais au client.
//
//   xcrun swift outils/licence.swift init                    crée votre clé secrète (une seule fois)
//   xcrun swift outils/licence.swift generer "Client" CODE ["note"]  crée la clé de licence d'un Mac
//                                                            et l'inscrit au registre
//   xcrun swift outils/licence.swift registre [recherche]     affiche les licences données
//   xcrun swift outils/licence.swift code                    affiche le code de ce Mac
//   xcrun swift outils/licence.swift signer FICHIER.zip 1.2.0  signe une mise à jour (utilisé par publier.sh)

import Foundation
import CryptoKit
import IOKit

let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
let projectDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let publicKeyFile = projectDir.appendingPathComponent("Sources/LicensePublicKey.swift")
let secretDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/NASLink-Licences", isDirectory: true)
let secretFile = secretDir.appendingPathComponent("cle-secrete.txt")
/// Registre des licences données, rangé avec la clé secrète (et donc sauvegardé avec elle).
/// Format CSV séparé par des points-virgules : il s'ouvre directement dans Numbers ou Excel.
let registryFile = secretDir.appendingPathComponent("registre-licences.csv")
let registryHeader = "date;client;code_mac;version_naslink;note;cle"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("Erreur : \(message)\n".utf8))
    exit(1)
}

func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

// Doit rester identique à MachineCode dans Sources/License.swift.
func machineCode(fromPlatformUUID uuid: String) -> String {
    let digest = SHA256.hash(data: Data("NASLink-machine-v1:\(uuid.uppercased())".utf8))
    var chars: [Character] = []
    var buffer = 0, bits = 0
    for byte in digest.prefix(10) {
        buffer = (buffer << 8) | Int(byte)
        bits += 8
        while bits >= 5 {
            chars.append(alphabet[(buffer >> (bits - 5)) & 31])
            bits -= 5
        }
    }
    return stride(from: 0, to: chars.count, by: 4)
        .map { String(chars[$0..<min($0 + 4, chars.count)]) }
        .joined(separator: "-")
}

func currentPlatformUUID() -> String? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    return IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? String
}

/// Accepte un code tapé à la main : minuscules, espaces, O à la place de 0, etc.
func normalizeCode(_ input: String) -> String? {
    var chars: [Character] = []
    for char in input.uppercased() {
        switch char {
        case "O": chars.append("0")
        case "I", "L": chars.append("1")
        case _ where alphabet.contains(char): chars.append(char)
        case "-", " ": continue
        default: return nil
        }
    }
    guard chars.count == 16 else { return nil }
    return stride(from: 0, to: 16, by: 4).map { String(chars[$0..<$0 + 4]) }.joined(separator: "-")
}

func loadSecretKey() -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOf: secretFile, encoding: .utf8),
          let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else {
        fail("clé secrète introuvable. Lancez d'abord : xcrun swift outils/licence.swift init")
    }
    return key
}

func writePublicKey(_ key: Curve25519.Signing.PrivateKey) {
    let source = """
    // Généré par outils/licence.swift. Ne pas modifier à la main.
    enum LicensePublicKey {
        static let base64 = "\(key.publicKey.rawRepresentation.base64EncodedString())"
    }

    """
    do {
        try source.write(to: publicKeyFile, atomically: true, encoding: .utf8)
    } catch {
        fail("impossible d'écrire \(publicKeyFile.path)")
    }
}

/// Met un champ entre guillemets si besoin (point-virgule, guillemet, saut de ligne).
func csvField(_ value: String) -> String {
    guard value.contains(where: { $0 == ";" || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return value }
    return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

/// Découpe une ligne CSV écrite par csvField.
func csvSplit(_ line: String) -> [String] {
    var fields: [String] = [], current = "", quoted = false
    var chars = Array(line)[...]
    while let char = chars.popFirst() {
        if quoted {
            if char == "\"" {
                if chars.first == "\"" { current.append("\""); chars.removeFirst() } else { quoted = false }
            } else { current.append(char) }
        } else if char == "\"" {
            quoted = true
        } else if char == ";" {
            fields.append(current); current = ""
        } else {
            current.append(char)
        }
    }
    fields.append(current)
    return fields
}

func appendToRegistry(customer: String, code: String, note: String, key: String) {
    let version = (try? String(contentsOf: projectDir.appendingPathComponent("VERSION"), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    let date = formatter.string(from: Date())
    let line = [date, customer, code, version, note, key].map(csvField).joined(separator: ";") + "\n"
    let fm = FileManager.default
    do {
        if !fm.fileExists(atPath: registryFile.path) {
            // BOM UTF-8 : Excel affiche alors correctement les accents.
            try ("\u{FEFF}" + registryHeader + "\n").write(to: registryFile, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: registryFile.path)
        }
        let handle = try FileHandle(forWritingTo: registryFile)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
    } catch {
        // La clé est déjà affichée : on prévient sans bloquer.
        FileHandle.standardError.write(Data("Attention : impossible d'écrire dans le registre \(registryFile.path). Notez cette licence à la main.\n".utf8))
        return
    }
    print("Licence inscrite au registre : \(registryFile.path)")
}

let args = Array(CommandLine.arguments.dropFirst())

switch args.first {
case "init":
    let key: Curve25519.Signing.PrivateKey
    if FileManager.default.fileExists(atPath: secretFile.path) {
        key = loadSecretKey()
        print("Clé secrète existante réutilisée (les licences déjà données restent valables).")
    } else {
        key = Curve25519.Signing.PrivateKey()
        try? FileManager.default.createDirectory(at: secretDir, withIntermediateDirectories: true)
        do {
            try key.rawRepresentation.base64EncodedString()
                .write(to: secretFile, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: secretFile.path)
        } catch {
            fail("impossible d'enregistrer la clé secrète.")
        }
        print("Clé secrète créée : \(secretFile.path)")
        print("Sauvegardez ce fichier : sans lui, vous ne pourrez plus créer de licences pour cette version.")
    }
    writePublicKey(key)
    print("Clé publique écrite dans Sources/LicensePublicKey.swift. Vous pouvez lancer ./build.sh.")

case "generer", "générer":
    guard args.count == 3 || args.count == 4 else {
        fail("usage : xcrun swift outils/licence.swift generer \"Nom du client\" CODE-DU-MAC [\"note\"]")
    }
    let customer = args[1].trimmingCharacters(in: .whitespacesAndNewlines)
    guard !customer.isEmpty, !customer.contains("\n") else { fail("nom du client invalide.") }
    guard let code = normalizeCode(args[2]) else {
        fail("le code du Mac doit compter 16 caractères, par exemple 7K2M-9QXA-4RTB-H8CD.")
    }
    let message = Data("NASLink-licence-v1\n\(customer)\n\(code)".utf8)
    guard let signature = try? loadSecretKey().signature(for: message) else { fail("signature impossible.") }
    let licenceKey = base64URL(Data(customer.utf8)) + "." + base64URL(signature)
    let note = args.count == 4 ? args[3].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    print("")
    print("Client : \(customer)")
    print("Mac    : \(code)")
    print("")
    print(licenceKey)
    print("")
    appendToRegistry(customer: customer, code: code, note: note, key: licenceKey)

case "registre":
    guard let text = try? String(contentsOf: registryFile, encoding: .utf8) else {
        print("Aucune licence enregistrée pour l'instant (\(registryFile.path)).")
        exit(0)
    }
    let search = args.count > 1 ? args.dropFirst().joined(separator: " ").lowercased() : nil
    let rows = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        .split(separator: "\n").dropFirst()
        .map { csvSplit(String($0)) }
        .filter { $0.count >= 6 }
        .filter { row in search.map { s in row.contains { $0.lowercased().contains(s) } } ?? true }
    if rows.isEmpty {
        print("Aucune licence ne correspond.")
    }
    for row in rows {
        print("\(row[0])  \(row[1])  \(row[2])  NASLink \(row[3])\(row[4].isEmpty ? "" : "  (\(row[4]))")")
        print("    \(row[5])")
    }
    print("")
    print("\(rows.count) licence(s). Fichier complet : \(registryFile.path)")

case "signer":
    guard args.count == 3 else {
        fail("usage : xcrun swift outils/licence.swift signer build/NASLink.zip 1.2.0")
    }
    let zipURL = URL(fileURLWithPath: args[1])
    let version = args[2]
    let key = loadSecretKey()
    // Une mise à jour signée avec une autre clé serait refusée par les copies installées.
    let committed = (try? String(contentsOf: publicKeyFile, encoding: .utf8)) ?? ""
    guard committed.contains("\"\(key.publicKey.rawRepresentation.base64EncodedString())\"") else {
        fail("la clé secrète ne correspond pas à Sources/LicensePublicKey.swift.")
    }
    guard let zip = try? Data(contentsOf: zipURL, options: .mappedIfSafe) else { fail("fichier introuvable : \(zipURL.path)") }
    let sha = SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined()
    // Doit rester identique à UpdateSignature dans Sources/Updater.swift.
    let message = Data("NASLink-update-v1\n\(version)\n\(sha)".utf8)
    guard let signature = try? key.signature(for: message) else { fail("signature impossible.") }
    let sigURL = zipURL.appendingPathExtension("sig")
    do {
        try (signature.base64EncodedString() + "\n").write(to: sigURL, atomically: true, encoding: .utf8)
    } catch {
        fail("impossible d'écrire \(sigURL.path)")
    }
    print("Mise à jour \(version) signée : \(sigURL.path)")

case "code":
    guard let uuid = currentPlatformUUID() else { fail("identifiant de ce Mac introuvable.") }
    print(machineCode(fromPlatformUUID: uuid))

default:
    print("""
    Outil de licence NASLink

      xcrun swift outils/licence.swift init
          Crée votre clé secrète (une seule fois) et prépare l'application.

      xcrun swift outils/licence.swift generer "Nom du client" CODE-DU-MAC ["note"]
          Crée la clé de licence pour le Mac dont le code est affiché à l'écran d'activation,
          et l'inscrit au registre (date, client, code, version, note, clé).

      xcrun swift outils/licence.swift registre [recherche]
          Affiche les licences données, éventuellement filtrées (nom, code, note…).

      xcrun swift outils/licence.swift code
          Affiche le code de ce Mac, pour tester.

      xcrun swift outils/licence.swift signer build/NASLink.zip 1.2.0
          Signe l'archive d'une mise à jour (fait automatiquement par publier.sh).
    """)
}
