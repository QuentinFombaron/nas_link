#!/bin/bash
# Publie une nouvelle version de NASLink sur GitHub :
# compile, signe l'archive avec votre clé secrète et crée la release.
# Les copies installées la proposeront ensuite d'elles-mêmes.
set -euo pipefail

cd "$(dirname "$0")"
REPO="QuentinFombaron/nas_link"
VERSION="$(tr -d '[:space:]' < VERSION)"
TAG="v$VERSION"

GH_USER="QuentinFombaron"

if ! command -v gh >/dev/null 2>&1; then
  echo "L'outil gh est nécessaire : brew install gh, puis gh auth login."
  exit 1
fi
# Toujours publier avec le compte GitHub personnel, quel que soit le compte gh actif.
if ! GH_TOKEN="$(gh auth token --hostname github.com --user "$GH_USER" 2>/dev/null)" || [ -z "$GH_TOKEN" ]; then
  echo "Le compte GitHub $GH_USER n'est pas connecté à gh. Lancez : gh auth login"
  exit 1
fi
export GH_TOKEN
if [ -n "$(git status --porcelain)" ]; then
  echo "Des modifications ne sont pas validées. Faites un commit avant de publier."
  exit 1
fi
if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  echo "La version $VERSION est déjà publiée. Augmentez le numéro dans le fichier VERSION."
  exit 1
fi

# Notes de version : la section « ## $VERSION » de CHANGELOG.md.
NOTES="$(awk -v v="$VERSION" '/^## /{ if (found) exit; if ($2 == v) { found = 1; next } } found' CHANGELOG.md)"
if [ -z "$(echo "$NOTES" | tr -d '[:space:]')" ]; then
  echo "Ajoutez une section « ## $VERSION » dans CHANGELOG.md avant de publier."
  exit 1
fi

NO_OPEN=1 ./build.sh
xcrun swift outils/licence.swift signer build/NASLink.zip "$VERSION"

git push origin HEAD
gh release create "$TAG" build/NASLink.zip build/NASLink.zip.sig \
  -R "$REPO" \
  --target "$(git rev-parse HEAD)" \
  --title "NASLink $VERSION" \
  --notes "$NOTES"

echo ""
echo "NASLink $VERSION est publié. Les copies installées le proposeront à leur prochaine vérification."
