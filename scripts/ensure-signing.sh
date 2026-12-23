# shellcheck shell=bash
# Sourced by scripts/make-dmg.sh. Settles which certificate and which notarization profile
# to use, or stops with an error that says what is missing. It never asks for a password
# and never stores one.
#
# Values come from the environment first, then from scripts/signing.env (git-ignored; see
# scripts/signing.env.example). Sets SIGN_IDENTITY and NOTARY_PROFILE.

signing_fail() { echo "error: $*" >&2; exit 1; }

env_identity="${SIGN_IDENTITY:-}"
env_profile="${NOTARY_PROFILE:-}"
if [[ -f scripts/signing.env ]]; then
    # shellcheck source=scripts/signing.env.example
    source scripts/signing.env
fi
SIGN_IDENTITY="${env_identity:-${SIGN_IDENTITY:-}}"
NOTARY_PROFILE="${env_profile:-${NOTARY_PROFILE:-}}"

# ---- Certificate ----
found="$(security find-identity -v -p codesigning)" || signing_fail "could not list the signing certificates"
developer_ids="$(printf '%s\n' "$found" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | sort -u)"
[[ -n "$developer_ids" ]] ||
    signing_fail "no 'Developer ID Application' certificate in the keychain. Notarization needs one: join the Apple Developer Program, create it at developer.apple.com (Certificates, Identifiers & Profiles) and install it. For a build for yourself, ./build.sh is enough"

if [[ -z "$SIGN_IDENTITY" ]]; then
    [[ "$(printf '%s\n' "$developer_ids" | wc -l)" -eq 1 ]] ||
        signing_fail "more than one Developer ID certificate. Set SIGN_IDENTITY to one of these:"$'\n'"$developer_ids"
    SIGN_IDENTITY="$developer_ids"
fi
printf '%s\n' "$developer_ids" | grep -Fxq -- "$SIGN_IDENTITY" ||
    signing_fail "'$SIGN_IDENTITY' is not a Developer ID Application certificate in the keychain. Found:"$'\n'"$developer_ids"

# ---- Notarization profile ----
[[ -n "$NOTARY_PROFILE" ]] ||
    signing_fail "NOTARY_PROFILE is not set. Store a profile once with: xcrun notarytool store-credentials <name> --apple-id <Apple ID> --team-id <team ID>"
answer="$(xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" 2>&1)" ||
    signing_fail "the notarization profile '$NOTARY_PROFILE' does not work:"$'\n'"$answer"
