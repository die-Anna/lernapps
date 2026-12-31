#!/usr/bin/env bash
# Legt ein neues Release an. Jedes Release enthält die neueste APK jeder App unter festem Namen,
# damit die Links .../releases/latest/download/Lesefuchs.apk und .../Einmaleins.apk immer die
# neueste Version liefern.
#
# Aufruf in Git Bash, in diesem Ordner:
#     ./veroeffentlichen.sh "Lesefuchs 6: neue Abenteuer"
#
# Braucht: gh (angemeldet) und das Android-SDK (apksigner, aapt2) zum Prüfen der APKs.
# ABLAGE zeigt auf den Ordner, in dem die Apps mit ihren «Name Version N.apk» liegen.
set -euo pipefail

NOTIZ="${1:?Kurz sagen, was neu ist, zum Beispiel: ./veroeffentlichen.sh \"Lesefuchs 6: neue Abenteuer\"}"
HIER="$(cd "$(dirname "$0")" && pwd)"
ABLAGE="${ABLAGE:-$HIER/../ablage}"
REPO="${REPO:-die-Anna/lernapps}"
SDK="${ANDROID_HOME:-$(cygpath -m "$LOCALAPPDATA")/Android/Sdk}"
BT="$SDK/build-tools/36.0.0"
# Fingerabdruck (SHA-256) des Zertifikats, mit dem alle Apps signiert sind. Eine APK mit einem
# anderen Schlüssel würde Android nicht als Update annehmen, also kommt sie gar nicht erst hinauf.
ZERTIFIKAT="2ab3f80db930b96c219da1c5a61ad13a97fac6aabae14a92628071bb722d86f7"
# Ordner in der Ablage : Name der App (so heisst auch die Datei im Release)
APPS=("lesefuchs:Lesefuchs" "einmaleins:Einmaleins")

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Titel des letzten Releases, zum Beispiel «Lesefuchs 5 · Einmaleins 2»
LETZTER="$(gh release view --repo "$REPO" --json name --jq .name 2>/dev/null || true)"

TITEL=""
DATEIEN=()
NEU=0
for app in "${APPS[@]}"; do
  ordner="${app%%:*}"; name="${app##*:}"
  version="$(ls "$ABLAGE/$ordner" | sed -n "s/^$name Version \([0-9][0-9]*\)\.apk$/\1/p" | sort -n | tail -1)"
  [ -n "$version" ] || { echo "Keine APK gefunden: $ABLAGE/$ordner/$name Version N.apk"; exit 1; }
  apk="$ABLAGE/$ordner/$name Version $version.apk"

  "$BT/apksigner.bat" verify --print-certs "$(cygpath -m "$apk")" | grep -qi "SHA-256 digest: $ZERTIFIKAT" \
    || { echo "$apk ist nicht mit dem gewohnten Schlüssel signiert. Abbruch."; exit 1; }
  code="$("$BT/aapt2.exe" dump badging "$(cygpath -m "$apk")" | sed -n "s/.*versionCode='\([0-9]*\)'.*/\1/p" | head -1)"
  [ "$code" = "$version" ] || { echo "$apk trägt versionCode $code statt $version. Abbruch."; exit 1; }

  vorher="$(printf '%s' "$LETZTER" | sed -n "s/.*$name \([0-9][0-9]*\).*/\1/p")"
  if [ -n "$vorher" ] && [ "$version" -lt "$vorher" ]; then
    echo "$name: Version $version ist älter als die veröffentlichte Version $vorher. Abbruch."; exit 1
  fi
  if [ -z "$vorher" ] || [ "$version" -gt "$vorher" ]; then NEU=1; fi

  cp "$apk" "$TMP/$name.apk"
  DATEIEN+=("$TMP/$name.apk")
  TITEL="${TITEL:+$TITEL · }$name $version"
done

[ "$NEU" = 1 ] || { echo "Nichts Neues: «$TITEL» ist schon veröffentlicht."; exit 0; }

TAG="v$(date +%Y-%m-%d)"
n=1
while gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; do n=$((n + 1)); TAG="v$(date +%Y-%m-%d)-$n"; done

TEXT="$NOTIZ

Enthalten: $TITEL.

Installieren oder aktualisieren: die Datei am Tablet oder Handy herunterladen und öffnen. Bei einem Update bleibt der Spielstand erhalten; die App vorher nicht deinstallieren."

gh release create "$TAG" "${DATEIEN[@]}" --repo "$REPO" --title "$TITEL" --notes "$TEXT" --latest
echo "Fertig: https://github.com/$REPO/releases/tag/$TAG"
