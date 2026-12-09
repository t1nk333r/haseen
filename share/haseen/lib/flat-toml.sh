# shellcheck shell=bash
# flat-toml.sh — read a flat TOML file: `key = value` lines under `[section]`
# headers, nothing nested. Sourced, never executed.
#
# The user files haseen reads this way (upload.toml, plan 041; shares.toml,
# plan 250) are a few flat keys a person edits by hand, so a reader in awk is
# cheaper and has fewer dependencies than a TOML parser. A value is a "basic"
# string (\" and \\ unescaped, other escapes kept as written), a 'literal'
# string, or a bare word; a # after it starts a comment. An unterminated
# string reads as unset. Top-level keys are section "".
#
# Moved here from bin/haseen-upload (plan 250), which reads upload.toml with it.

[[ -n ${HASEEN_FLAT_TOML_SH:-} ]] && return 0
HASEEN_FLAT_TOML_SH=1

# flat_toml_get FILE SECTION KEY — prints the first value of KEY in SECTION;
# prints nothing when FILE, the section or the key is missing.
flat_toml_get() {
    [[ -r $1 ]] || return 0
    awk -v want_s="$2" -v want_k="$3" -v sq="'" '
        function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
        function value(v,    q, out, i, c) {
            q = substr(v, 1, 1)
            if (q != "\"" && q != sq) { sub(/[[:space:]]*#.*/, "", v); return v }
            for (i = 2; i <= length(v); i++) {
                c = substr(v, i, 1)
                if (c == q) return out
                if (q == "\"" && c == "\\") {
                    c = substr(v, ++i, 1)
                    if (c != "\"" && c != "\\") c = "\\" c
                }
                out = out c
            }
            return ""
        }
        /^[[:space:]]*(#|$)/ { next }
        /^[[:space:]]*\[/ { s = $0; sub(/^[[:space:]]*\[/, "", s); sub(/\].*/, "", s); s = trim(s); next }
        {
            i = index($0, "=")
            if (i == 0 || s != want_s || trim(substr($0, 1, i - 1)) != want_k) next
            print value(trim(substr($0, i + 1)))
            exit
        }' "$1"
}

# flat_toml_sections FILE — prints each [section] name once, in file order.
flat_toml_sections() {
    [[ -r $1 ]] || return 0
    awk '
        /^[[:space:]]*\[/ {
            s = $0; sub(/^[[:space:]]*\[/, "", s); sub(/\].*/, "", s)
            sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s)
            if (s != "" && !(s in seen)) { seen[s] = 1; print s }
        }' "$1"
}
