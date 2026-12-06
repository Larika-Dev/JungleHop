#!/usr/bin/env bash
# Authenticode-sign Windows executables from Linux/macOS/WSL.
#
#   godot/tools/windows/sign.sh <file.exe> [more.exe ...]
#
# Option A: Azure Artifact Signing (formerly Trusted Signing), ~$10/month,
#   individuals in the US/Canada. Uses jsign (Java 8+).
#     AZURE_SIGNING_ENDPOINT  e.g. eus.codesigning.azure.net (region of your account)
#     AZURE_SIGNING_ACCOUNT   the Artifact Signing account name
#     AZURE_SIGNING_PROFILE   the certificate profile name
#     AZURE_TENANT_ID, AZURE_CLIENT_ID, AZURE_CLIENT_SECRET
#        an app registration with the "Artifact Signing Certificate Profile Signer"
#        (a.k.a. "Code Signing Certificate Profile Signer") role on the profile.
#     JSIGN_JAR (optional) path to jsign.jar; downloaded if missing.
#
# Option B: a code-signing certificate in a .pfx file. Uses osslsigncode.
#     SIGN_PFX, SIGN_PFX_PASSWORD
#   (Since 2023 new OV/EV keys live on a hardware token or cloud HSM; for those use
#    the CA's own signing tool or osslsigncode's PKCS#11 options instead.)
#
# A self-signed certificate does NOT help: Windows treats it like no signature.
set -euo pipefail
[[ $# -ge 1 ]] || { echo "usage: sign.sh <file.exe>..." >&2; exit 2; }

TS_URL=${SIGN_TIMESTAMP_URL-http://timestamp.acs.microsoft.com}  # set to "" to skip (testing only)
DESC=${SIGN_DESCRIPTION:-Cathedral Mount}
URL=${SIGN_URL:-https://github.com/Larika-Dev/JungleHop}
JSIGN_VERSION=7.6

if [[ -n "${AZURE_SIGNING_ENDPOINT:-}" ]]; then
  : "${AZURE_SIGNING_ACCOUNT:?}" "${AZURE_SIGNING_PROFILE:?}"
  : "${AZURE_TENANT_ID:?}" "${AZURE_CLIENT_ID:?}" "${AZURE_CLIENT_SECRET:?}"
  JAR=${JSIGN_JAR:-${XDG_CACHE_HOME:-$HOME/.cache}/jsign-$JSIGN_VERSION.jar}
  if [[ ! -s "$JAR" ]]; then
    mkdir -p "$(dirname "$JAR")"
    curl -fsSL -o "$JAR" "https://github.com/ebourg/jsign/releases/download/$JSIGN_VERSION/jsign-$JSIGN_VERSION.jar"
  fi
  # One invocation for all files (each call costs an extra API request).
  java -jar "$JAR" --storetype TRUSTEDSIGNING \
    --keystore "$AZURE_SIGNING_ENDPOINT" \
    --storepass "$AZURE_TENANT_ID|$AZURE_CLIENT_ID|$AZURE_CLIENT_SECRET" \
    --alias "$AZURE_SIGNING_ACCOUNT/$AZURE_SIGNING_PROFILE" \
    --alg SHA-256 --tsaurl "$TS_URL" --tsmode RFC3161 \
    --name "$DESC" --url "$URL" "$@"
elif [[ -n "${SIGN_PFX:-}" ]]; then
  for f in "$@"; do
    osslsigncode sign -pkcs12 "$SIGN_PFX" ${SIGN_PFX_PASSWORD:+-pass "$SIGN_PFX_PASSWORD"} \
      -h sha256 ${TS_URL:+-ts "$TS_URL"} -n "$DESC" -i "$URL" -in "$f" -out "$f.signed"
    mv "$f.signed" "$f"
  done
else
  echo "sign.sh: set AZURE_SIGNING_ENDPOINT (+account/profile/credentials) or SIGN_PFX" >&2
  exit 2
fi

for f in "$@"; do
  osslsigncode verify ${SIGN_VERIFY_CAFILE:+-CAfile "$SIGN_VERIFY_CAFILE"} -in "$f" >/dev/null 2>&1 && echo "signed + verified: $f" \
    || { echo "signature check failed: $f" >&2; exit 1; }
done
