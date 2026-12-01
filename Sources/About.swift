import AppKit

/// Éditeur de NASLink et panneau « À propos ».
enum AppAbout {
    static let publisher = "Quentin Fombaron EI"
    static let supportEmail = "quentin@fombaron.fr"
    static let copyright = "© 2026 Quentin Fombaron EI. Tous droits réservés."

    /// Affiche le panneau « À propos » standard de macOS, complété par l'éditeur,
    /// le titulaire de la licence et les composants tiers.
    @MainActor
    static func show(customer: String?) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]

        let credits = NSMutableAttributedString()
        func append(_ text: String, link: URL? = nil) {
            var attributes = base
            if let link { attributes[.link] = link }
            credits.append(NSAttributedString(string: text, attributes: attributes))
        }

        append("Éditeur : \(publisher)\n")
        append("Support : ")
        append(supportEmail, link: URL(string: "mailto:\(supportEmail)"))
        append("\n\n")
        append("Licence accordée à : \(customer ?? "non activée")\n\n")
        append("NASLink utilise ")
        append("rclone", link: URL(string: "https://rclone.org"))
        append(" et ")
        append("fuse-t", link: URL(string: "https://www.fuse-t.org"))
        append(", installés séparément depuis leurs sites officiels.")

        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): copyright,
        ])
    }
}
