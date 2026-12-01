# Historique des versions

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
