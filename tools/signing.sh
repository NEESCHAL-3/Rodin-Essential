# Shared host-side APK signing checks. Source this file from Bash build scripts.

rodin_load_signing_key() {
    [ -n "${RODIN_KEYSTORE:-}" ] && [ -f "$RODIN_KEYSTORE" ] || {
        echo "Set RODIN_KEYSTORE to an existing private keystore outside Git." >&2
        return 1
    }
    export RODIN_KEYSTORE_PASS="${RODIN_KEYSTORE_PASS:-android}"
    export RODIN_KEY_PASS="${RODIN_KEY_PASS:-$RODIN_KEYSTORE_PASS}"
    if [ -z "${RODIN_KEY_ALIAS:-}" ]; then
        local listing aliases
        listing="$(keytool -J-Duser.language=en -J-Duser.country=US -list \
            -keystore "$RODIN_KEYSTORE" -storepass:env RODIN_KEYSTORE_PASS)" || return
        aliases="$(sed -nE 's/^([^,]+), .*PrivateKeyEntry.*/\1/p' <<<"$listing")"
        if [ -z "$aliases" ] || [[ "$aliases" == *$'\n'* ]]; then
            echo "Set RODIN_KEY_ALIAS to the private key entry to use." >&2
            return 1
        fi
        RODIN_KEY_ALIAS="$aliases"
    fi
    export RODIN_KEYSTORE RODIN_KEY_ALIAS
}

rodin_key_fingerprint() (
    set -o pipefail
    keytool -exportcert -keystore "$RODIN_KEYSTORE" -alias "$RODIN_KEY_ALIAS" \
        -storepass:env RODIN_KEYSTORE_PASS | sha256sum | awk '{print $1}'
)

rodin_apk_fingerprint() {
    local report digest
    local -a fingerprints
    report="$("$1" verify --print-certs "$2")" || return
    mapfile -t fingerprints < <(
        sed -nE 's/^Signer #[0-9]+ certificate SHA-256 digest: (.*)$/\1/p' <<<"$report"
    )
    [ "${#fingerprints[@]}" -eq 1 ] || {
        echo "Expected exactly one APK signing certificate." >&2
        return 1
    }
    digest="${fingerprints[0]}"
    digest="${digest,,}"
    [[ "$digest" =~ ^[0-9a-f]{64}$ ]] || {
        echo "Expected exactly one APK signing certificate." >&2
        return 1
    }
    printf '%s\n' "$digest"
}

rodin_require_fingerprint() {
    local actual="$1" expected="$2" message="$3"
    if [[ ! "$expected" =~ ^[0-9a-f]{64}$ ]] || [ "$actual" != "$expected" ]; then
        printf '%s\nexpected=%s\nactual=%s\n' "$message" "$expected" "$actual" >&2
        return 1
    fi
}
