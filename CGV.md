# Conditions générales de vente et de licence de NASLink

Version du 1er Décembre 2026

## Article 1. Éditeur

NASLink est édité par :

**Quentin Fombaron EI** (entrepreneur individuel)
SIRET : 88988022500012
TVA : FR91889880225
Courriel : quentin@fombaron.fr

Ci-après « l'Éditeur ».

## Article 2. Objet et champ d'application

Les présentes conditions générales (les « CGV ») régissent :

- la concession d'une licence d'utilisation du logiciel NASLink (le « Logiciel ») ;
- la prestation d'installation et de mise en service du Logiciel (l'« Installation ») ;
- la fourniture des mises à jour et du support.

Elles s'appliquent à toute commande passée auprès de l'Éditeur par un client (le « Client ») et prévalent sur tout autre document du Client, sauf accord écrit contraire de l'Éditeur. Le Client reconnaît en avoir pris connaissance et les avoir acceptées avant sa commande.

Le Logiciel est également régi par sa licence (fichier LICENSE). En cas de contradiction, les présentes CGV prévalent.

## Article 3. Description du Logiciel

NASLink est une application pour macOS qui permet de connecter un NAS Synology au Finder par le protocole WebDAV. Elle s'appuie sur deux composants tiers gratuits, rclone et fuse-t, que l'Éditeur n'a pas développés (article 9).

Configuration requise :

- un Mac équipé de macOS 14 ou d'une version plus récente (processeur Apple ou Intel) ;
- un compte administrateur sur ce Mac, au moins lors de l'Installation et des mises à jour ;
- un NAS Synology dont le service WebDAV est activé et accessible depuis le Mac ;
- un accès à Internet lors de l'Installation (téléchargement des composants) et pour recevoir les mises à jour.

Le Client est responsable de la configuration de son NAS, de son réseau et de ses accès.

## Article 4. Commande

Toute commande fait l'objet d'un devis établi par l'Éditeur. La commande est ferme à la réception par l'Éditeur du devis accepté et signé par le Client et, le cas échéant, de l'acompte prévu.

Le devis précise le nombre de licences (une par Mac), le prix de l'Installation et, s'il y a lieu, celui des prestations complémentaires.

## Article 5. Prix et paiement

Les prix sont ceux indiqués sur le devis, en euros, hors taxes.

Le paiement est dû à 30 jours à compter de la date de la facture, par virement bancaire.

Pour un Client professionnel, tout retard de paiement entraîne de plein droit, sans rappel préalable :

- des pénalités de retard au taux d'intérêt appliqué par la Banque centrale européenne à son opération de refinancement la plus récente, majoré de 10 points ;
- une indemnité forfaitaire pour frais de recouvrement de 40 euros (articles L441-10 et D441-5 du Code de commerce).

Aucun escompte n'est accordé pour paiement anticipé.

## Article 6. Licence d'utilisation

Contre paiement complet du prix, l'Éditeur concède au Client une licence d'utilisation du Logiciel :

- **non exclusive et non transférable** ;
- **pour un seul Mac** par licence, identifié par le code affiché par le Logiciel lors de l'activation ;
- **pour les besoins internes du Client** ;
- **pour une durée illimitée** (licence perpétuelle), sauf résiliation dans les conditions de l'article 14.

La clé de licence est remise au Client lors de l'Installation. Elle ne fonctionne que sur le Mac pour lequel elle a été créée.

Si la carte mère du Mac est remplacée, ou si le Client change de Mac, l'Éditeur fournit une nouvelle clé sans frais, sur demande, pour un nombre raisonnable de remplacements . La licence du Mac remplacé cesse alors d'être utilisable.

Il est interdit au Client, sauf accord écrit de l'Éditeur et sous réserve des droits que la loi lui accorde (articles L122-6-1 et suivants du Code de la propriété intellectuelle) :

- de copier, modifier, adapter, traduire, décompiler ou désassembler le Logiciel ;
- de le louer, prêter, céder, distribuer ou sous-licencier ;
- de supprimer, contourner ou désactiver la vérification de licence ;
- de retirer les mentions de droits d'auteur.

## Article 7. Propriété intellectuelle

Le Logiciel (code, application, icônes, documentation) reste la propriété exclusive de l'Éditeur. Le code source est consultable publiquement, mais cette consultation ne confère aucun droit d'utilisation. La présente licence ne transfère au Client aucun droit de propriété.

## Article 8. Installation

L'Installation comprend, sur chaque Mac couvert par une licence :

- l'installation du Logiciel et de ses composants (rclone et fuse-t) ;
- l'activation de la licence ;
- la configuration des NAS indiqués par le Client et un essai de connexion ;
- une brève prise en main.

Le Client met à disposition le Mac, un compte administrateur, l'adresse WebDAV de ses NAS et les identifiants nécessaires. Les mots de passe sont saisis sur le Mac du Client et enregistrés dans son trousseau macOS ; l'Éditeur ne les conserve pas.

L'Installation est réputée acceptée à la fin de l'essai de connexion, ou à défaut de réserve écrite du Client dans un délai de 7 jours.

Si l'Installation ne peut pas aboutir pour une raison qui dépend du Client (NAS non accessible, WebDAV désactivé, absence de compte administrateur, réseau filtré…), le temps passé reste dû.

## Article 9. Composants tiers

Le Logiciel utilise :

- **rclone** (https://rclone.org), distribué sous licence MIT ;
- **fuse-t** (https://www.fuse-t.org), distribué sous sa propre licence.

Ces composants sont téléchargés depuis leurs sources officielles et ne sont pas fournis par l'Éditeur. Leur utilisation est soumise à leurs licences respectives. L'Éditeur fixe la version de rclone utilisée après l'avoir testée, mais ne garantit pas le fonctionnement de ces composants et n'est pas responsable de leurs défauts.

## Article 10. Mises à jour

Le Logiciel vérifie chaque jour si une nouvelle version est disponible et propose de l'installer. Chaque mise à jour est signée par l'Éditeur ; une version modifiée ou d'une autre provenance est refusée.

Les mises à jour sont fournies sans frais supplémentaires pendant 12 mois à compter de l'Installation, puis dans le cadre d'un contrat de maintenance.

Le Client choisit le moment d'installer une mise à jour. L'Éditeur ne peut pas être tenu responsable d'un dysfonctionnement corrigé par une mise à jour que le Client n'a pas installée.

L'Éditeur s'efforce d'adapter le Logiciel aux nouvelles versions de macOS, sans pouvoir le garantir : Apple peut modifier ou retirer des fonctions dont le Logiciel dépend.

## Article 11. Support

Le support est assuré par courriel à quentin@fombaron.fr, du lundi au vendredi, hors jours fériés, avec une réponse dans un délai indicatif de 2 jours ouvrés.

Pour faciliter le diagnostic, le Client peut envoyer les journaux du Logiciel (menu Aide ou Réglages, « Exporter les journaux… »). Ces journaux ne contiennent ni mot de passe ni clé de licence.

Une intervention à distance ou sur site peut être réalisée sur devis.

## Article 12. Données personnelles

**Données traitées par l'Éditeur.** Pour exécuter la commande, l'Éditeur traite les données d'identification et de contact du Client, les données de facturation, ainsi que le nom du titulaire et le code du Mac associés à chaque licence. Ces données sont nécessaires à l'exécution du contrat et au respect des obligations comptables. Elles sont conservées pendant la durée de la relation commerciale, puis pendant les durées légales (10 ans pour les pièces comptables). Elles ne sont ni vendues ni cédées.

**Données sur le Mac du Client.** Le Logiciel ne transmet aucune donnée à l'Éditeur. La liste des NAS, les réglages et la licence restent sur le Mac ; les mots de passe sont enregistrés dans le trousseau macOS et ne quittent pas le Mac. Pour vérifier les mises à jour et télécharger ses composants, le Logiciel contacte GitHub (GitHub, Inc., États-Unis) et le site de rclone, qui voient alors l'adresse IP du Mac, comme lors de toute connexion à un site web. Les journaux ne sont transmis à l'Éditeur que si le Client les envoie lui-même.

Le Client dispose d'un droit d'accès, de rectification, d'effacement, de limitation et d'opposition sur ses données, en écrivant à quentin@fombaron.fr. Il peut également adresser une réclamation à la CNIL (www.cnil.fr).

## Article 13. Garantie et responsabilité

L'Éditeur s'engage à fournir un Logiciel conforme à sa description et à exécuter l'Installation avec soin. Il est tenu d'une obligation de moyens.

**Sauvegarde.** Le Logiciel donne accès aux fichiers du NAS ; il ne constitue pas une solution de sauvegarde. Il appartient au Client de sauvegarder régulièrement ses données. L'Éditeur ne peut être tenu responsable d'une perte de données résultant notamment d'une coupure réseau, d'une panne du NAS ou du Mac, ou d'une déconnexion avant la fin d'un envoi de fichiers.

Pour un Client professionnel, et sauf faute lourde ou intentionnelle :

- la responsabilité de l'Éditeur est limitée aux dommages directs et prévisibles ;
- elle ne couvre pas les dommages indirects (perte d'exploitation, de chiffre d'affaires, de clientèle ou de données) ;
- son montant total est plafonné aux sommes payées par le Client au titre de la commande concernée.

L'Éditeur n'est pas responsable des défaillances du NAS, du réseau, d'Internet, de macOS ou des composants tiers (article 9).

## Article 14. Durée, résiliation et désinstallation

Le contrat prend effet à l'acceptation de la commande. La licence est perpétuelle.

En cas de manquement grave du Client (notamment défaut de paiement ou violation de l'article 6), l'Éditeur peut résilier la licence après une mise en demeure restée sans effet pendant 30 jours. Le Client doit alors cesser d'utiliser le Logiciel et le désinstaller.

Le Client peut désinstaller le Logiciel à tout moment depuis ses réglages (« Désinstaller NASLink… »). La désinstallation supprime du Mac l'application, ses réglages, ses mots de passe et sa licence, sans toucher aux fichiers des NAS. Elle ne donne droit à aucun remboursement, sous réserve de l'article 15.

## Article 15. Clients consommateurs

Le présent article s'applique uniquement au Client qui agit à des fins qui n'entrent pas dans le cadre de son activité professionnelle.

**Droit de rétractation.** Lorsque le contrat est conclu à distance ou hors établissement (par exemple à son domicile), le Client consommateur dispose d'un délai de 14 jours à compter de la conclusion du contrat pour se rétracter, sans avoir à se justifier, en adressant à l'Éditeur une déclaration dénuée d'ambiguïté (courrier ou courriel) ou le formulaire de rétractation joint au devis.

Si le Client demande expressément que l'Installation commence avant la fin de ce délai :

- il reconnaît perdre son droit de rétractation pour la prestation lorsqu'elle est pleinement exécutée, et pour la licence dès son activation (article L221-28 du Code de la consommation) ;
- s'il se rétracte avant la fin de l'exécution, il paie le montant correspondant au service fourni jusqu'à sa rétractation.

**Garanties légales.** Le Client consommateur bénéficie de la garantie légale de conformité des contenus et services numériques (articles L224-25-12 et suivants du Code de la consommation). Les limitations de responsabilité de l'article 13 ne lui sont pas applicables lorsque la loi l'interdit.

## Article 16. Force majeure

Aucune des parties n'est responsable d'un manquement causé par un cas de force majeure au sens de l'article 1218 du Code civil.

## Article 17. Droit applicable et litiges

Les présentes CGV sont soumises au droit français.

En cas de litige, les parties recherchent d'abord une solution amiable. À défaut, et si le Client est un professionnel, le litige est porté devant les tribunaux compétents du ressort de Lyon. Le Client consommateur peut saisir la juridiction de son lieu de résidence ou celle du lieu du fait dommageable.
