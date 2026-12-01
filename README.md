# NASLink

Application macOS qui monte un NAS Synology (WebDAV) dans le Finder, en un clic, grâce à rclone et fuse-t.

© 2026 Quentin Fombaron EI. Tous droits réservés. Logiciel propriétaire : le code est public pour consultation seulement. Son utilisation nécessite une licence, et toute copie, modification ou redistribution est interdite sans accord écrit. Les contributions extérieures ne sont pas acceptées. Voir [LICENSE](LICENSE). Contact : quentin@fombaron.fr

## Préparer les licences (une seule fois)

Dans le Terminal, depuis le dossier `NASLink` :
```
xcrun swift outils/licence.swift init
```
Cette commande crée votre clé secrète dans `~/Library/Application Support/NASLink-Licences/cle-secrete.txt` et prépare l'application. Ne la donnez jamais à personne.

Créez aussi le certificat de signature (une seule fois) :
```
./outils/certificat.sh
```

### Sauvegarder le dossier des secrets

Le dossier `~/Library/Application Support/NASLink-Licences/` contient tout ce qui ne peut pas être recréé :

- `cle-secrete.txt` : crée les licences et signe les mises à jour ;
- `signature-code.p12` et `signature-code.motdepasse` : signent l'application ;
- `registre-licences.csv` : la liste des licences données.

Sans ce dossier, les copies installées refusent toute nouvelle mise à jour et vous ne pouvez plus créer de licence. Gardez-en au moins deux copies chiffrées, à deux endroits différents, et mettez-les à jour après chaque nouvelle licence (le registre change) :

1. dans votre gestionnaire de mots de passe (1Password, Bitwarden…), en pièces jointes d'une note sécurisée ;
2. sur une clé USB chiffrée (Utilitaire de disque, format APFS chiffré), rangée hors de votre bureau.

Une copie dans un cloud (iCloud Drive, Google Drive…) est possible seulement dans une image disque chiffrée (Utilitaire de disque › Fichier › Nouvelle image › Image à partir d'un dossier, chiffrement AES 256 bits), avec un mot de passe conservé ailleurs. Ne déposez jamais ces fichiers en clair dans un cloud, un courriel ou un dépôt Git.

## Version

Le numéro de version se trouve dans le fichier `VERSION`. Le numéro de build est calculé à partir du nombre de commits Git. Pensez à mettre à jour `VERSION` et `CHANGELOG.md` à chaque nouvelle version.

## Publier une mise à jour

Les copies installées vérifient une fois par jour la dernière release GitHub du dépôt, affichent ses nouveautés et l'installent en un clic. Seule une archive signée avec votre clé secrète est acceptée.

1. Augmentez le numéro dans `VERSION` et ajoutez une section `## X.Y.Z` en haut de `CHANGELOG.md` : son contenu devient le texte « Nouveautés ».
2. Faites un commit.
3. Lancez :
   ```
   ./publier.sh
   ```
   Le script compile, signe `NASLink.zip` (fichier `NASLink.zip.sig`), pousse le commit et crée la release `vX.Y.Z` avec ces deux fichiers. Il faut l'outil `gh` connecté à GitHub.

Ne changez jamais de clé secrète : les copies installées refuseraient les mises à jour (et les licences). Les copies en 1.0.0 n'ont pas encore la mise à jour intégrée : installez-leur la 1.1.0 à la main une fois.

Le dépôt GitHub `QuentinFombaron/nas_link` doit rester public, sous ce nom : c'est là que les copies installées cherchent leurs mises à jour. Si vous le renommez, le rendez privé ou le supprimez, elles ne peuvent plus se mettre à jour, et il faudra installer la nouvelle version à la main chez chaque client. Après 30 jours d'échecs, NASLink le signale dans sa barre des menus.

### Changer de version de rclone

NASLink installe toujours la même version de rclone, testée avec lui (`RcloneRelease` dans `Sources/Dependencies.swift`). Pour passer à une nouvelle version :

1. Testez-la sur votre Mac.
2. Remplacez le numéro et les deux empreintes (`osx-arm64` et `osx-amd64`) par ceux du fichier `https://downloads.rclone.org/vX.Y.Z/SHA256SUMS`.
3. Publiez une mise à jour de NASLink : au lancement suivant, chaque copie installe la nouvelle version de rclone d'elle-même.

## Compiler l'application (une seule fois, sur votre Mac)

1. Décompressez le dossier `NASLink`.
2. Ouvrez le Terminal et tapez `cd ` (avec un espace), glissez le dossier `NASLink` dans la fenêtre, puis appuyez sur Entrée.
3. Lancez :
   ```
   chmod +x build.sh && ./build.sh
   ```
   Si les outils de développement Apple manquent, une fenêtre propose de les installer. Acceptez, puis relancez la commande.
4. Le dossier `build` s'ouvre avec `NASLink.app` et `NASLink.zip`.

Xcode n'est pas nécessaire. L'application fonctionne sur Mac Apple Silicon et Intel, à partir de macOS 14.

## Installer chez le client

1. Copiez `NASLink.zip` sur son Mac (une clé USB évite les avertissements de sécurité), décompressez-le et placez `NASLink.app` dans Applications.
2. Au premier lancement, macOS peut bloquer l'application, car elle n'est pas signée par un développeur Apple. Ouvrez Réglages Système > Confidentialité et sécurité, puis cliquez sur « Ouvrir quand même ».
3. L'assistant installe rclone et télécharge l'installeur de fuse-t. Sous macOS 26, le bouton « Me guider » ouvre Réglages Système avec un guide pas à pas qui reste affiché à côté, et qui se coche tout seul quand l'extension est activée.
4. Ajoutez le NAS : nom, adresse WebDAV (ex. `https://monnas.synology.me:5006`), utilisateur et mot de passe. Cliquez sur « Tester la connexion », puis « Connecter ».

Ensuite, le client se connecte depuis l'icône de la barre des menus, avec un simple interrupteur.

Avant l'installation, faites signer au client le devis et les conditions générales de vente (`CGV.md`, à compléter une fois avec vos informations).

## Activer une licence

1. Au premier lancement chez le client, NASLink affiche le code de ce Mac, par exemple `7K2M-9QXA-4RTB-H8CD`.
2. Sur votre Mac, dans le dossier `NASLink` :
   ```
   xcrun swift outils/licence.swift generer "Nom du client" 7K2M-9QXA-4RTB-H8CD "Mac mini accueil"
   ```
   La note (dernier argument) est facultative.
3. Copiez la clé affichée (une seule ligne) dans le champ « Clé de licence » et cliquez sur Activer.

Chaque licence est inscrite automatiquement dans `registre-licences.csv`, à côté de la clé secrète : date, client, code du Mac, version de NASLink, note et clé. Le fichier s'ouvre dans Numbers ou Excel. Pour le consulter dans le Terminal :
```
xcrun swift outils/licence.swift registre            (toutes les licences)
xcrun swift outils/licence.swift registre dupont     (recherche par nom, code ou note)
```

La clé ne fonctionne que sur ce Mac. Une copie de l'application sur un autre Mac affichera un autre code et redemandera une clé. Le code ne change pas avec les mises à jour de macOS, mais il change si la carte mère du Mac est remplacée : il suffit alors de générer une nouvelle clé.

Les clés sont signées avec votre clé secrète : personne ne peut en fabriquer sans elle, et l'application n'a besoin d'aucun serveur. Une personne très technique pourrait toujours modifier l'application elle-même, mais pas un utilisateur ordinaire.

## Fonctionnement

- Le mot de passe est stocké dans le trousseau macOS. Il n'est jamais écrit dans un fichier ni passé en argument de commande.
- Le NAS est monté dans `~/NomDuNAS`. Le dossier est supprimé automatiquement après la déconnexion s'il est vide.
- Le cache de chaque NAS se trouve dans `~/Library/Caches/NASLink`.
- Quitter NASLink déconnecte proprement tous les NAS.
- Dans Réglages (⌘, ou depuis la barre des menus), on peut masquer l'icône du Dock ou celle de la barre des menus. L'une des deux reste toujours visible.
- Les réglages avancés (cache, mémoire des dossiers, méthode de montage, lecture seule, options rclone) s'appliquent à la connexion suivante.
- Sans Internet, ou si le réseau bloque GitHub ou le site de rclone, NASLink explique le problème au lieu d'échouer en silence. rclone est téléchargé depuis son site officiel, puis depuis GitHub si le site ne répond pas.

## Désinstaller

Dans Réglages › Désinstaller NASLink. L'application déconnecte les NAS, puis supprime la liste des NAS, leurs mots de passe dans le trousseau, la licence, rclone, le cache, les journaux, les réglages et l'ouverture à la connexion. Elle se place enfin dans la corbeille. Les fichiers des NAS ne sont pas touchés. Si un fichier modifié n'a pas fini d'être envoyé au NAS, la désinstallation est refusée et rien n'est supprimé.

fuse-t reste installé, car d'autres applications peuvent s'en servir. Pour le retirer aussi, dans le Terminal d'un compte administrateur :
```
sudo "/Library/Application Support/fuse-t/uninstall.sh"
```

## Sécurité

- Le mot de passe est rangé dans le trousseau, lisible seulement quand le Mac est déverrouillé, jamais synchronisé ni migré. Il est transmis à rclone par l'entrée standard, jamais en argument de commande. Pendant la connexion, rclone le reçoit sous une forme obscurcie (réversible) dans une variable d'environnement que seul le compte de l'utilisateur peut lire.
- rclone est téléchargé depuis le site officiel et son empreinte SHA-256 est comparée à la liste publiée avant installation. Le programme est ensuite testé avant de remplacer l'ancienne copie.
- L'installeur de fuse-t n'est ouvert que s'il est signé par un développeur identifié par Apple ; sinon il est supprimé.
- Les adresses en http:// ne sont acceptées que pour le réseau local.
- Le nom du NAS ne peut pas désigner un dossier de macOS (Documents, Bureau…) ni un dossier caché. NASLink ne supprime que les dossiers de montage qu'il a lui-même créés, et seulement s'ils sont vides.
- Les options rclone qui désactiveraient la vérification HTTPS, ouvriraient une interface de pilotage ou casseraient le suivi du montage sont refusées.

## Fichiers

- `Sources/` : code Swift (SwiftUI)
- `Resources/AppIcon.icns` : icône par défaut (dossier réseau), source `icon-v2.svg`
- `Resources/AppIcon-v1.icns` : première icône (boîtier NAS), source `icon-v1.svg`. Pour l'utiliser : `ICON=AppIcon-v1 ./build.sh`
- `build.sh` : script de compilation
- `outils/licence.swift` : votre outil de licences, à ne jamais transmettre au client
- `Sources/LicensePublicKey.swift` : clé publique créée par `licence.swift init`. Elle peut être publiée sans risque et doit rester dans le dépôt
- `publier.sh` : publication d'une mise à jour sur GitHub
- `outils/certificat.sh` : création du certificat de signature (une seule fois)
- `CGV.md` : modèle de conditions générales de vente et de licence, à compléter
