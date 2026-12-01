import SwiftUI
import AppKit
import CryptoKit
import IOKit

// MARK: - Identifiant du Mac

enum MachineCode {
    /// Alphabet base32 de Crockford : sans I, L, O ni U, pour éviter les confusions à la lecture.
    static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// Code à 16 caractères propre à ce Mac, par exemple « 7K2M-9QXA-4RTB-H8CD ».
    /// Il est dérivé de l'identifiant matériel, qui ne change pas en copiant l'app ou le compte.
    static let current: String? = {
        guard let uuid = MachineCode.platformUUID() else { return nil }
        return MachineCode.make(fromPlatformUUID: uuid)
    }()

    static func make(fromPlatformUUID uuid: String) -> String {
        let digest = SHA256.hash(data: Data("NASLink-machine-v1:\(uuid.uppercased())".utf8))
        let chars = base32(Array(digest.prefix(10)))
        return stride(from: 0, to: chars.count, by: 4)
            .map { String(chars[$0..<min($0 + 4, chars.count)]) }
            .joined(separator: "-")
    }

    private static func base32(_ bytes: [UInt8]) -> [Character] {
        var output: [Character] = []
        var buffer = 0, bits = 0
        for byte in bytes {
            buffer = (buffer << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                output.append(alphabet[(buffer >> (bits - 5)) & 31])
                bits -= 5
            }
        }
        if bits > 0 { output.append(alphabet[(buffer << (5 - bits)) & 31]) }
        return output
    }

    private static func platformUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? String
    }
}

// MARK: - Vérification

enum LicenseStatus: Equatable {
    case missing
    case valid(customer: String)
    case invalid(String)

    var isValid: Bool {
        if case .valid = self { return true }
        return false
    }
}

enum LicenseVerifier {
    /// Texte signé par l'outil de licence. Doit rester identique dans outils/licence.swift.
    static func signedMessage(customer: String, machineCode: String) -> Data {
        Data("NASLink-licence-v1\n\(customer)\n\(machineCode)".utf8)
    }

    /// Une clé a la forme « nom-encodé.signature », toutes deux en base64url.
    static func verify(_ key: String, machineCode: String) -> LicenseStatus {
        let cleaned = key.filter { !$0.isWhitespace }
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let nameData = Data(base64URL: String(parts[0])),
              let customer = String(data: nameData, encoding: .utf8), !customer.isEmpty,
              let signature = Data(base64URL: String(parts[1])) else {
            return .invalid("Cette clé de licence n'est pas lisible. Vérifiez qu'elle a été copiée en entier.")
        }
        guard let keyData = Data(base64Encoded: LicensePublicKey.base64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
            return .invalid("Cette copie de NASLink est mal construite.")
        }
        let message = signedMessage(customer: customer, machineCode: machineCode)
        guard publicKey.isValidSignature(signature, for: message) else {
            return .invalid("Cette clé de licence ne correspond pas à ce Mac.")
        }
        return .valid(customer: customer)
    }
}

extension Data {
    init?(base64URL text: String) {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64.append("=") }
        self.init(base64Encoded: base64)
    }
}

// MARK: - État de la licence

@MainActor
final class LicenseManager: ObservableObject {
    @Published private(set) var status: LicenseStatus = .missing

    let machineCode: String? = MachineCode.current
    private let fileURL = AppPaths.support.appendingPathComponent("licence.txt")

    var isValid: Bool { status.isValid }

    var customer: String? {
        if case .valid(let customer) = status { return customer }
        return nil
    }

    init() {
        guard let key = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        let result = check(key)
        // Une licence enregistrée mais invalide (app copiée sur un autre Mac) affiche l'écran d'activation.
        status = result.isValid ? result : .missing
    }

    /// Vérifie puis enregistre la clé. Renvoie un message d'erreur en cas d'échec.
    @discardableResult
    func activate(_ key: String) -> String? {
        let result = check(key)
        switch result {
        case .valid:
            try? key.trimmingCharacters(in: .whitespacesAndNewlines)
                .write(to: fileURL, atomically: true, encoding: .utf8)
            status = result
            Log.info("Licence activée", .license)
            return nil
        case .invalid(let message):
            Log.error("Activation refusée : \(message)", .license)
            return message
        case .missing:
            return "Saisissez une clé de licence."
        }
    }

    private func check(_ key: String) -> LicenseStatus {
        guard let code = machineCode else {
            return .invalid("Impossible d'identifier ce Mac.")
        }
        return LicenseVerifier.verify(key, machineCode: code)
    }
}

// MARK: - Écran d'activation

/// Affiche l'écran d'activation tant que la licence n'est pas valide.
struct RootView: View {
    @EnvironmentObject private var license: LicenseManager

    var body: some View {
        if license.isValid {
            ContentView()
        } else {
            ActivationView()
        }
    }
}

struct ActivationView: View {
    @EnvironmentObject private var license: LicenseManager
    @State private var key = ""
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)

            VStack(spacing: 6) {
                Text("Activer NASLink")
                    .font(.largeTitle.weight(.semibold))
                Text("Communiquez le code de ce Mac à votre installateur pour recevoir votre clé de licence.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            VStack(spacing: 8) {
                Text("Code de ce Mac")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Text(license.machineCode ?? "Indisponible")
                        .font(.system(size: 24, weight: .semibold, design: .monospaced))
                        .textSelection(.enabled)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(license.machineCode ?? "", forType: .string)
                        copied = true
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copier le code")
                    .disabled(license.machineCode == nil)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Clé de licence")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextField("", text: $key, prompt: Text("Collez la clé reçue ici"), axis: .vertical)
                    .lineLimit(2...4)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onSubmit(activate)
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            .frame(width: 440)

            Button("Activer", action: activate)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func activate() {
        error = license.activate(key)
    }
}
