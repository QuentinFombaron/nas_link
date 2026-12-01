# Historique des versions

## 1.4.0

- rclone : NASLink installe désormais la version testée avec lui (v1.76.0). Si une autre version est présente, elle est remplacée automatiquement au lancement. En cas d'indisponibilité du site de rclone, le téléchargement passe par GitHub.
- Messages clairs quand Internet est coupé ou qu'un site est bloqué par le réseau, pour l'installation des composants comme pour les mises à jour. Les réglages indiquent depuis quand les vérifications échouent, et la barre des menus le signale après 30 jours.
- Nouveau bouton « Désinstaller… » dans les réglages : déconnecte les NAS et supprime l'application, ses réglages, ses mots de passe et sa licence. Les fichiers des NAS ne sont pas touchés.

## 1.3.0

- **Si vous avez la version 1.2.0 ou une plus ancienne, déconnectez vos NAS avant d'installer cette mise à jour.** Sinon, NASLink peut rester bloqué sur « Installation… ». Si c'est le cas, forcez-le à quitter (⌥⌘Échap) : la nouvelle version s'ouvre ensuite.
- Trousseau : au premier lancement de cette version, macOS demande une dernière fois l'accès au mot de passe de vos NAS. Choisissez « Toujours autoriser » : la demande ne reviendra plus, même après les prochaines mises à jour.
- Journaux pour le support : en cas de problème, utilisez « Exporter les journaux… » dans Réglages › À propos ou dans le menu Aide, puis envoyez le fichier au support. Il ne contient ni mot de passe ni clé de licence.
- Ouvrir la page d'un NAS ne réécrit plus son mot de passe dans le trousseau.

## 1.2.1

- **Avant d'installer cette mise à jour, déconnectez vos NAS.** Sinon, NASLink peut rester bloqué sur « Installation… ». Si c'est le cas, forcez-le à quitter (⌥⌘Échap) : la nouvelle version s'ouvre ensuite.
- Correction : la mise à jour depuis l'application ne bloque plus lorsqu'un NAS est connecté.

## 1.2.0

- Panneau « À propos » : éditeur, contact du support, titulaire de la licence et composants utilisés (rclone, fuse-t). Accessible depuis le menu NASLink et depuis les réglages.
- Les réglages de connexion d'un NAS sont verrouillés tant qu'il est connecté : déconnectez-le pour les modifier.
- Le bouton d'affichage de la barre latérale ne disparaît plus dans un menu « >> » à l'ouverture de la fenêtre.
- Licence propriétaire : le code est consultable, l'utilisation demande une licence achetée.

## 1.1.0

- Mises à jour intégrées : NASLink vérifie chaque jour s'il existe une nouvelle version, affiche ses nouveautés et l'installe en un clic.
- Chaque mise à jour est signée par l'éditeur : une archive modifiée ou provenant d'ailleurs est refusée.
- Menu « Rechercher les mises à jour… » et réglages des mises à jour.

## 1.0.0

- Montage d'un ou plusieurs NAS Synology en WebDAV dans le Finder, via rclone et fuse-t.
- Barre des menus avec un interrupteur par NAS, fenêtre de réglages et réglages avancés du cache.
- Assistant d'installation de rclone (empreinte SHA-256 vérifiée) et de fuse-t (signature vérifiée), avec guide d'activation FSKit.
- Mot de passe dans le trousseau macOS, adresses http:// limitées au réseau local.
- Licence liée au Mac, signée hors ligne.
- Icônes Dock et barre des menus masquables.
