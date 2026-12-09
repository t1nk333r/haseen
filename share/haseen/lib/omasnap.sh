# shellcheck shell=bash
# omasnap.sh — how haseen starts its screenshot tool, the snap tool: laqta when
# it is installed, else Omasnap (plans 107 and 202). Sourced after common.sh,
# never executed; laqta_replaces_omasnap also needs packages.sh.
#
# Omasnap ([omarchy]/omasnap 1.21.0, MIT + OFL-1.1,
# https://github.com/omacom/omasnap) captures the focused monitor before its
# overlay maps, picks a region, a window, the whole monitor or a scrolling
# region, then saves, copies and shows a preview to pin or edit; its editor
# annotates, redacts and reads text (OCR). It replaced Tensaku by owner
# decision (2026-10-21).
#
# laqta (MIT + OFL-1.1, https://github.com/t1nk333r/laqta) is the owner's fork
# of Omasnap with every name renamed: the command `laqta`, the class and layer
# namespace `laqta`, ~/.config/laqta/laqta.conf (Omasnap's sections and keys),
# LAQTA_SCREENSHOT_DIR and LAQTA_OCR_LANGS, and Omasnap's command line. It has
# no package source yet (built from its packaging/PKGBUILD), so haseen never
# installs it; it is used wherever it is installed (owner, 2026-11-29).
#
# haseen hands the snap tool the folder haseen's screenshots go to and the OCR
# languages haseen reads, and leaves everything else to the tool and the
# user's own conf file.

[[ -n ${HASEEN_OMASNAP_SH:-} ]] && return 0
HASEEN_OMASNAP_SH=1

# The languages `haseen capture text` reads by default (bin/haseen-capture-text):
# mixed Arabic and English screen text needs both.
HASEEN_OCR_DEFAULT=ara+eng

# screenshot_dir — where haseen's screenshots go: $HASEEN_SCREENSHOT_DIR, else
# the XDG pictures folder, else ~/Pictures (never $HOME itself, which
# xdg-user-dir prints when no pictures folder is configured).
# $HASEEN_SCREENSHOT_DIR may hold date(1) tokens ("~/Pictures/%Y-%m"): they
# are expanded by `date` for each capture, never by the shell, so a monthly
# folder rolls over without a new login (plan 253).
screenshot_dir() {
    local d=${HASEEN_SCREENSHOT_DIR:-}
    [[ $d != *%* ]] || d="$(date +"$d")"
    [[ -n $d ]] || d="$(xdg-user-dir PICTURES 2>/dev/null || true)"
    [[ -n $d && $d != "$HOME" ]] || d="$HOME/Pictures"
    printf '%s\n' "$d"
}

# snap_use — true when a capture should go to the snap tool, and then
# SNAP_TOOL is its command (laqta or omasnap), SNAP_NAME the name it is shown
# by and SNAP_VAR its environment prefix (LAQTA or OMASNAP).
# HASEEN_SCREENSHOT_TOOL picks: auto (unset) uses laqta when it is installed,
# else Omasnap; laqta and omasnap require that one, even with the other
# installed; grim never starts either, so haseen's own slurp/grim capture and
# Tensaku or swappy as the editor are used, as before plan 107.
snap_use() {
    SNAP_TOOL=""
    case ${HASEEN_SCREENSHOT_TOOL:-auto} in
    auto)
        if have laqta; then
            SNAP_TOOL=laqta
        elif have omasnap; then
            SNAP_TOOL=omasnap
        else
            return 1
        fi
        ;;
    laqta)
        have laqta ||
            die "HASEEN_SCREENSHOT_TOOL=laqta, but laqta is not installed (it has no package yet: build it from https://github.com/t1nk333r/laqta with packaging/PKGBUILD)"
        SNAP_TOOL=laqta
        ;;
    omasnap)
        have omasnap ||
            if have laqta; then
                die "HASEEN_SCREENSHOT_TOOL=omasnap, but omasnap is not installed, and haseen does not install it while laqta is (plan 202): sudo pacman -S omarchy/omasnap"
            else
                die "HASEEN_SCREENSHOT_TOOL=omasnap, but omasnap is not installed (haseen layer apply omarchy-repo desktop installs it)"
            fi
        SNAP_TOOL=omasnap
        ;;
    grim) return 1 ;;
    *) die "HASEEN_SCREENSHOT_TOOL wants auto, laqta, omasnap or grim, got: $HASEEN_SCREENSHOT_TOOL" ;;
    esac
    # shellcheck disable=SC2034 # SNAP_NAME is for the callers' messages
    if [[ $SNAP_TOOL == laqta ]]; then
        SNAP_NAME=Laqta SNAP_VAR=LAQTA
    else
        SNAP_NAME=Omasnap SNAP_VAR=OMASNAP
    fi
}

# snap_conf SECTION KEY — KEY's value in [SECTION] of the snap tool's conf
# file (~/.config/laqta/laqta.conf or ~/.config/omasnap/omasnap.conf),
# trimmed (empty when unset). Both read it with QSettings' INI format
# (src/output-config.cpp, Omasnap v1.21.0 and laqta alike): exact section and
# key names, surrounding double quotes removed. Call snap_use first.
snap_conf() {
    local file="${XDG_CONFIG_HOME:-$HOME/.config}/$SNAP_TOOL/$SNAP_TOOL.conf"
    [[ -r $file ]] || return 0
    awk -v want="[$1]" -v key="$2" '
        { sub(/\r$/, "") }
        /^[[:space:]]*\[/ { s = $0; gsub(/^[[:space:]]+|[[:space:]]+$/, "", s); in_s = (s == want); next }
        in_s && index($0, "=") {
            k = substr($0, 1, index($0, "=") - 1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
            if (k != key) next
            v = substr($0, index($0, "=") + 1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
            if (v ~ /^".*"$/) v = substr(v, 2, length(v) - 2)
            val = v
        }
        END { printf "%s", val }
    ' "$file"
}

# snap_editor_mode — overlay or window: the editor presentation the user
# chose in the snap tool's conf file ([editor] mode), which an explicit
# --editor would otherwise override.
snap_editor_mode() {
    local mode
    mode="$(snap_conf editor mode)"
    [[ ${mode,,} == window ]] && echo window || echo overlay
}

# snap_env — set SNAP_ENV to the NAME=VALUE words haseen starts the snap tool
# with (for `env`), leaving out any the user decided. With P the tool's
# prefix (SNAP_VAR):
#   P_SCREENSHOT_DIR  $HASEEN_SCREENSHOT_DIR when set, else the XDG pictures
#                     folder unless the conf file names its own ([output]
#                     directory); the tool's default would be
#                     ~/Pictures/Screenshots, apart from haseen's grim captures
#   P_OCR_LANGS       $HASEEN_OCR_LANGS, else ara+eng unless OMARCHY_OCR_LANGS
#                     is set, which both tools read next
#                     (src/capture.cpp recognizeText, Omasnap v1.21.0 and laqta)
# The tool's pins and its notification's edit action are processes it starts,
# so they inherit both. Call snap_use first.
snap_env() {
    local dir_var="${SNAP_VAR}_SCREENSHOT_DIR" ocr_var="${SNAP_VAR}_OCR_LANGS"
    SNAP_ENV=()
    if [[ -z ${!dir_var:-} ]] &&
        { [[ -n ${HASEEN_SCREENSHOT_DIR:-} ]] || [[ -z $(snap_conf output directory) ]]; }; then
        SNAP_ENV+=("$dir_var=$(screenshot_dir)")
    fi
    if [[ -z ${!ocr_var:-} ]]; then
        if [[ -n ${HASEEN_OCR_LANGS:-} ]]; then
            SNAP_ENV+=("$ocr_var=$HASEEN_OCR_LANGS")
        elif [[ -z ${OMARCHY_OCR_LANGS:-} ]]; then
            SNAP_ENV+=("$ocr_var=$HASEEN_OCR_DEFAULT")
        fi
    fi
}

# snap_exec ARGS... — start the snap tool with ARGS and haseen's environment,
# in place of this process (a second press of the same key then dismisses the
# overlay: the tool's single-instance lock). Under --dry-run, print it. Call
# snap_use first.
snap_exec() {
    snap_env
    local cmd=(env "${SNAP_ENV[@]}" "$SNAP_TOOL" "$@")
    if $DRY_RUN; then
        echo "DRYRUN: ${cmd[*]}"
        exit 0
    fi
    exec "${cmd[@]}"
}

# laqta_replaces_omasnap — true, after saying so, when laqta is installed:
# then the desktop layer and the Omasnap migration do not install Omasnap
# next to it (owner, 2026-11-29, plan 202). Nothing in haseen removes Omasnap.
# laqta is a pacman package built from its own PKGBUILD, so the package
# database answers (a fixture tree's under HASEEN_SYSROOT); on the live
# machine a laqta on PATH without a package counts too.
# A live run with a narrow PATH (a systemd unit) may miss an unpackaged
# ~/.local/bin/laqta; the package database still answers for a packaged one.
laqta_installed() {
    pkg_installed laqta || { ! in_sysroot && have laqta; }
}

laqta_replaces_omasnap() {
    laqta_installed || return 1
    info "skipping omasnap: laqta is installed, and haseen's screenshots use it instead (plan 202)"
}
