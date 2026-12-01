#!/bin/bash
# Crée le certificat de signature de NASLink (une seule fois).
#
# NASLink est signé avec ce certificat auto-signé plutôt qu'« ad hoc ». Le trousseau macOS
# reconnaît alors l'application d'une version à l'autre : « Toujours autoriser » reste valable
# après une mise à jour. Sans compte développeur Apple, il ne supprime pas l'alerte de
# Gatekeeper au premier lancement.
#
# Le certificat est rangé avec la clé secrète de licence, dans :
#   ~/Library/Application Support/NASLink-Licences/
# SAUVEGARDEZ CE DOSSIER. Si le certificat est perdu, la version suivante signée avec un
# nouveau certificat redemandera l'accès au trousseau une fois à chaque client.
# Gardez-le privé : il permettrait de signer une application qui lirait sans demande
# les mots de passe NAS enregistrés par NASLink.
set -euo pipefail

SECRET_DIR="$HOME/Library/Application Support/NASLink-Licences"
P12="$SECRET_DIR/signature-code.p12"
PASS_FILE="$SECRET_DIR/signature-code.motdepasse"

if [ -f "$P12" ]; then
  echo "Le certificat existe déjà : $P12"
  echo "Ne le remplacez pas : les clients verraient de nouveau la demande d'accès au trousseau."
  exit 1
fi

mkdir -p "$SECRET_DIR"
chmod 700 "$SECRET_DIR"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

openssl rand -hex 24 > "$PASS_FILE"
chmod 600 "$PASS_FILE"

# Valable 20 ans. Le trousseau compare l'empreinte du certificat, pas sa date.
openssl req -x509 -newkey rsa:2048 -nodes -days 7300 \
  -subj "/CN=NASLink - Quentin Fombaron EI" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -addext "basicConstraints=critical,CA:false" \
  -keyout "$WORK/cle.pem" -out "$WORK/certificat.pem" 2>/dev/null

# Chiffrement 3DES : le seul format PKCS#12 que l'outil security de macOS importe à coup sûr.
openssl pkcs12 -export -inkey "$WORK/cle.pem" -in "$WORK/certificat.pem" \
  -out "$P12" -passout file:"$PASS_FILE" \
  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1
chmod 600 "$P12"

echo "Certificat créé : $P12"
echo "Sauvegardez le dossier $SECRET_DIR (avec la clé de licence)."
