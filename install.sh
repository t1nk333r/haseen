#!/usr/bin/env bash
# install.sh — put haseen on an existing CachyOS (or Arch) install.
#
# 1. Preflight: refuse NixOS and unknown distros.
# 2. Install the tree: bin/ -> PREFIX/bin, share/haseen -> PREFIX/share/haseen,
#    systemd user units -> PREFIX/lib/systemd/user, desktop entries ->
#    PREFIX/share/applications, the app icon (`-i haseen`) ->
#    PREFIX/share/icons/hicolor, and haseen's answers to Omarchy's commands
#    as links in PREFIX/bin (plan 093), and the drop-in that silences
#    Omarchy's migration notice (plan 101). PREFIX defaults to
#    /usr/local because these files are not owned by a package (yet; see
#    plans/README.md, PKGBUILD phase).
# 3. Apply the default layers through the installed `haseen layer apply`.
#    At a terminal, without --layers or --yes, a picker chooses the layers and
#    the optional setup steps first (all optional pieces start off) and
#    remembers the choice in ~/.config/haseen/install.toml; a re-run offers to
#    reuse it (share/haseen/lib/install-picker.sh, plans/063-install-picker.md).
#
# Everything privileged goes through the common.sh helpers; --dry-run prints
# the full plan and changes nothing.
set -Eeuo pipefail

REPO="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
export HASEEN_PATH="$REPO/share/haseen"
# shellcheck source=share/haseen/lib/preflight.sh
source "$HASEEN_PATH/lib/preflight.sh"
# shellcheck source=share/haseen/lib/branding.sh
source "$HASEEN_PATH/lib/branding.sh"
# shellcheck source=share/haseen/lib/install-picker.sh
source "$HASEEN_PATH/lib/install-picker.sh"
# shellcheck source=share/haseen/lib/omarchy-guard.sh
source "$HASEEN_PATH/lib/omarchy-guard.sh"
# shellcheck source=share/haseen/lib/install-stamp.sh
source "$HASEEN_PATH/lib/install-stamp.sh"

DEFAULT_LAYERS=(base chaotic omarchy-repo desktop theme flatpak shell console)
PREFIX=/usr/local
LAYERS=()
TREE_ONLY=false
UNINSTALL=false
VAPT_GROUPS=''
PICK=false

usage() {
    cat <<EOF
Usage: ./install.sh [--dry-run] [--yes] [--prefix DIR] [--layers a,b,c] [--pick]
                    [--vapt-groups GROUP,...|all] [--tree-only] [--uninstall-tree]

  --layers      layers to apply (default: ${DEFAULT_LAYERS[*]})
                optional: secureboot ai dms gaming mobile (haseen layer list)
  --pick        choose the layers and optional setup steps (keyd, fingerprint,
                geoclue, dotfiles) from a list, even when stdin is not a
                terminal; at a terminal this is the default unless --layers,
                --yes or --vapt-groups is given. The choice is saved to
                ~/.config/haseen/install.toml and offered again next time.
                The picker never offers vapt.
  --vapt-groups explicitly provision optional VAPT groups after the layers;
                use 'all' for all 25 groups. No VAPT tools are selected by
                default. Not combined with --pick.
  --tree-only   install bin/ and share/ only, apply no layers
  --uninstall-tree
                remove PREFIX/bin/haseen*, haseen's omarchy* links in
                PREFIX/bin, PREFIX/share/haseen, the user units and the base
                layer's pacman hook that runs PREFIX/bin/haseen; other
                applied layers stay (remove them first with haseen layer
                remove)
EOF
}

# The command line as given, for the log's header (plan 297).
argv=("$@")
while (($# > 0)); do
    case "$1" in
    --dry-run) DRY_RUN=true ;;
    --yes | -y) ASSUME_YES=true ;;
    --prefix) PREFIX="${2:?--prefix needs a directory}"; shift ;;
    --layers) IFS=, read -r -a LAYERS <<<"${2:?--layers needs a list}"; shift ;;
    --vapt-groups) VAPT_GROUPS="${2:?--vapt-groups needs groups or all}"; shift ;;
    --tree-only) TREE_ONLY=true ;;
    --pick) PICK=true ;;
    --uninstall-tree) UNINSTALL=true ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
    esac
    shift
done
LAYERS_GIVEN=false
((${#LAYERS[@]} == 0)) || LAYERS_GIVEN=true
if $PICK && { $LAYERS_GIVEN || $ASSUME_YES || $TREE_ONLY || $UNINSTALL || [[ -n $VAPT_GROUPS ]]; }; then
    die "--pick chooses interactively; it does not combine with --layers, --yes, --tree-only, --uninstall-tree or --vapt-groups"
fi
$LAYERS_GIVEN || LAYERS=("${DEFAULT_LAYERS[@]}")
if [[ -n $VAPT_GROUPS ]] && { $TREE_ONLY || $UNINSTALL; }; then
    die "--vapt-groups cannot be combined with --tree-only or --uninstall-tree"
fi
ordinary_layers=()
for layer in "${LAYERS[@]}"; do
    if [[ $layer == vapt ]]; then
        [[ -n $VAPT_GROUPS ]] || die "--layers vapt requires explicit --vapt-groups GROUP,...|all"
    else
        layer_exists "$layer" || die "unknown layer: '$layer' (see: haseen layer list); nothing was installed"
        ordinary_layers+=("$layer")
    fi
done
LAYERS=("${ordinary_layers[@]}")
VAPT_ONLY=false
if [[ -n $VAPT_GROUPS ]] && ((${#LAYERS[@]} == 0)); then VAPT_ONLY=true; fi
# Validate optional selection before any tree or workstation mutation.
if [[ -n $VAPT_GROUPS ]]; then
    (
        LAYER_DIR="$HASEEN_PATH/layers/vapt"
        source "$LAYER_DIR/layer.sh"
        if [[ $VAPT_GROUPS == all ]]; then layer_precheck --all
        else layer_precheck --groups "$VAPT_GROUPS"
        fi
    )
fi
require_not_root

UNIT_DIR="$PREFIX/lib/systemd/user"
# Desktop entries (the dms:// link handler) go where XDG_DATA_DIRS finds them;
# the shell layer makes haseen-dms-url.desktop the default for dms:// links.
APP_DIR="$PREFIX/share/applications"
# The app icon for menus and notifications (`notify-send -i haseen`): the
# selected mark (haseen branding mark), the full one in the theme's accent and
# the symbolic one in currentColor, which GTK recolors.
ICON_DIR="$PREFIX/share/icons/hicolor"

# Defaults that have to sit where XDG looks for them, not inside share/haseen:
# "<path under PREFIX/share>" is also the path under share/haseen/default/.
#
# $PREFIX/share is /usr/local/share by default, and the XDG basedir default for
# XDG_DATA_DIRS is "/usr/local/share:/usr/share" — earlier entries win, so these
# outrank anything /usr/share carries. That is deliberate on a machine migrated
# from Omarchy: omarchy-settings owns /usr/share/applications/mimeapps.list and
# /usr/share/xdg-terminal-exec/hyprland-xdg-terminals.list (pacman -Ql
# omarchy-settings), and haseen's answers must win without touching a file
# pacman owns. Both stay below the user's own ~/.config, which `haseen setup
# default` writes.
VENDOR_FILES=(applications/mimeapps.list xdg-terminal-exec/hyprland-xdg-terminals.list)

# haseen answers every Omarchy command (plan 093, architecture 5.4): each
# share/haseen/omarchy/bin/<name> is linked into PREFIX/bin. /usr/local/bin
# comes before /usr/bin on the login PATH (Arch's /etc/profile) and in the
# compositor's and the systemd user manager's environment, so on an Omarchy
# host the name reaches haseen, not Omarchy's /usr/bin copy; without Omarchy
# it is simply there. The link is relative, so it follows the
# tree, and it is how install and uninstall tell haseen's from anything else:
# a file of that name that is not this link is never replaced or removed.
OMARCHY_LINK_DIR=../share/haseen/omarchy/bin

omarchy_link_ours() {
    [[ -L $1 && $(readlink -- "$1") == "$OMARCHY_LINK_DIR/${1##*/}" ]]
}

# The links haseen put in PREFIX/bin, from this or an earlier version.
omarchy_links_present() {
    local dest
    for dest in "$PREFIX/bin/omarchy" "$PREFIX"/bin/omarchy-*; do
        omarchy_link_ours "$dest" && printf '%s\n' "$dest"
    done
    return 0
}

install_omarchy_links() {
    local f name dest targets=() stale=()
    for f in "$REPO"/share/haseen/omarchy/bin/*; do
        name="${f##*/}"
        dest="$PREFIX/bin/$name"
        omarchy_link_ours "$dest" && continue
        if [[ -e $dest || -L $dest ]]; then
            warn "$dest is not haseen's and stays; '$name' there does not reach haseen"
            continue
        fi
        targets+=("$OMARCHY_LINK_DIR/$name")
    done
    # One ln for all of them: ln -t names each link after its target.
    ((${#targets[@]} == 0)) || run_root ln -sf -t "$PREFIX/bin" "${targets[@]}"
    while read -r dest; do
        [[ -e $REPO/share/haseen/omarchy/bin/${dest##*/} ]] || stale+=("$dest")
    done < <(omarchy_links_present)
    ((${#stale[@]} == 0)) || run_root rm -f "${stale[@]}"
}

# The drop-in that silences Omarchy's own pending-migration notice (plan 101,
# share/haseen/lib/omarchy-guard.sh). Like the user units, it sits under
# PREFIX; it does nothing where Omarchy's unit does not exist. The pacman hook
# that seals Omarchy's migrations is a system file and comes with the base
# layer instead.
install_omarchy_notify_dropin() {
    install_root_file "$(omarchy_notify_dropin_src)" "$(omarchy_notify_dropin "$PREFIX")" 0644
}

uninstall_omarchy_notify_dropin() {
    local dropin
    dropin="$(omarchy_notify_dropin "$PREFIX")"
    [[ -e $dropin ]] || return 0
    run_root rm -f "$dropin"
    run_root rmdir --ignore-fail-on-non-empty "$(dirname "$dropin")"
}

# The base layer's pacman hook (lib/omarchy-guard.sh) runs PREFIX/bin/haseen
# as root whenever omarchy or omarchy-settings changes. base has no remove
# step, so the hook goes with the tree it names: left behind, every such
# transaction would run a missing binary (plan 186). A hook whose Exec names
# another haseen (another prefix) is that one's and stays.
uninstall_omarchy_guard_hook() {
    local hook
    hook="$(sysroot_path "$OMARCHY_GUARD_HOOK")"
    [[ -f $hook ]] || return 0
    if grep -qxF "Exec = ${PREFIX%/}/bin/haseen omarchy guard --hook" "$hook"; then
        run_root rm -f "$OMARCHY_GUARD_HOOK"
    else
        warn "$OMARCHY_GUARD_HOOK runs another haseen than ${PREFIX%/}/bin/haseen; it stays"
    fi
}

uninstall_tree() {
    local f links=()
    for f in "$REPO"/bin/haseen*; do
        run_root rm -f "$PREFIX/bin/${f##*/}"
    done
    mapfile -t links < <(omarchy_links_present)
    ((${#links[@]} == 0)) || run_root rm -f "${links[@]}"
    for f in "$REPO"/share/haseen/systemd/user/*; do
        [[ -e $f ]] && run_root rm -f "$UNIT_DIR/${f##*/}"
    done
    uninstall_omarchy_notify_dropin
    uninstall_omarchy_guard_hook
    for f in "${VENDOR_FILES[@]}"; do
        run_root rm -f "$PREFIX/share/$f"
    done
    for f in "$REPO"/share/haseen/default/applications/*.desktop; do
        [[ -e $f ]] && run_root rm -f "$APP_DIR/${f##*/}"
    done
    run_root rm -f "$ICON_DIR/scalable/apps/haseen.svg" "$ICON_DIR/symbolic/apps/haseen-symbolic.svg"
    run_root rm -rf "$PREFIX/share/haseen"
    info "haseen tree removed from $PREFIX"
}

install_tree() {
    local f version
    # The sampling daemon and the palette generator are compiled into the tree
    # before it is copied, or, when this machine cannot build them (no cargo),
    # fetched from the sidecar release and checked against its SHA256SUMS
    # (plan 127). If neither is possible the tree ships without them: the
    # shell then finds no capability and hides what needs it (plan 032).
    if ! $VAPT_ONLY; then
        if $DRY_RUN; then
            echo "DRYRUN: tools/build-sidecar.sh"
        else
            "$REPO/tools/build-sidecar.sh"
        fi
    fi
    # Replace share/haseen atomically: copy beside, then swap.
    run_root rm -rf "$PREFIX/share/haseen.new" "$PREFIX/share/haseen.old"
    run_root install -d -m 0755 "$PREFIX/share"
    # Root-owned, not the checkout owner's: root commands (sudo haseen …) and the
    # greeter, which runs as another user, execute from this tree.
    run_root cp -R --preserve=mode,timestamps,links "$REPO/share/haseen" "$PREFIX/share/haseen.new"
    # The installed tree carries the build's version, not the file as set by
    # hand: every merge since the last bump counts up (plan 147), and
    # `haseen --version`, `haseen about` and the stamp all read this one.
    version="$(install_build_version "$REPO")"
    printf '%s\n' "$version" | write_root_file "$PREFIX/share/haseen.new/VERSION"
    if [[ -d $PREFIX/share/haseen ]]; then
        run_root mv "$PREFIX/share/haseen" "$PREFIX/share/haseen.old"
    fi
    run_root mv "$PREFIX/share/haseen.new" "$PREFIX/share/haseen"
    run_root rm -rf "$PREFIX/share/haseen.old"
    for f in "$REPO"/bin/haseen*; do
        install_root_file "$f" "$PREFIX/bin/${f##*/}" 0755
    done
    install_omarchy_links
    for f in "$REPO"/share/haseen/systemd/user/*; do
        [[ -e $f ]] && install_root_file "$f" "$UNIT_DIR/${f##*/}" 0644
    done
    install_omarchy_notify_dropin
    for f in "${VENDOR_FILES[@]}"; do
        install_root_file "$REPO/share/haseen/default/$f" "$PREFIX/share/$f" 0644
    done
    for f in "$REPO"/share/haseen/default/applications/*.desktop; do
        [[ -e $f ]] && install_root_file "$f" "$APP_DIR/${f##*/}" 0644
    done
    branding_svg mark "$(branding_accent)" | write_root_file "$ICON_DIR/scalable/apps/haseen.svg"
    install_root_file "$(branding_file symbolic)" "$ICON_DIR/symbolic/apps/haseen-symbolic.svg" 0644
    BUILD_VERSION=$version
    info "haseen $version installed under $PREFIX"
}

# stamp_install SCOPE — what this install put here, for `haseen update haseen`
# (plan 134): the checkout's commit, so a later run over the same tree says so
# instead of reinstalling it. A checkout without git records "unknown", which
# never counts as current. Written once the whole run asked for has
# succeeded (the tree for --tree-only; layers, migrations, seeds and hardware
# otherwise): a stamp written with the tree made a failed layer or migration
# step look installed, so the next update said "already installed" and
# skipped it all (plan 186). SCOPE is `tree` after --tree-only (or the VAPT
# tooling alone) and `full` otherwise, so a full update of a commit installed
# tree-only still applies its layers and migrations.
stamp_install() {
    install_stamp_write "$PREFIX" "$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)" \
        "$BUILD_VERSION" "$1"
}

# The checkout this tree is built from, whether git already knows of newer
# commits, and when the remote last reached it. A stale tree installs old code silently: IO (owner, 2026-10-27) ran
# `git switch main` without a fetch, so the installer built 90d9c2c and met the
# mise/go trap plan 130 had closed two commits later. Read-only and offline — it
# compares local refs only, so it costs nothing and cannot be wrong about what
# is on disk. No git, no line.
report_checkout() {
    local commit day gitdir fetched upstream behind
    commit="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null)" || return 0
    [[ -n $commit ]] || return 0
    day="$(git -C "$REPO" log -1 --format=%cd --date=short 2>/dev/null)" || day=unknown
    printf '    checkout=%s (%s)\n' "$commit" "${day:-unknown}"
    # What the remote last told this checkout. `behind` can only be as fresh as
    # that: on IO both HEAD and origin/main were 90d9c2c, so a fetched date
    # besides the commit date is the fact that would have shown the tree was
    # days old (plan 137).
    gitdir="$(git -C "$REPO" rev-parse --absolute-git-dir 2>/dev/null)" || return 0
    if [[ -n $gitdir && -r $gitdir/FETCH_HEAD ]]; then
        fetched="$(date -r "$gitdir/FETCH_HEAD" +%Y-%m-%d 2>/dev/null)" || fetched=''
        [[ -z $fetched ]] || printf '    refs-fetched=%s\n' "$fetched"
    fi
    upstream="$(git -C "$REPO" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)" || return 0
    [[ -n $upstream ]] || return 0
    behind="$(git -C "$REPO" rev-list --count "HEAD..$upstream" 2>/dev/null)" || return 0
    [[ $behind =~ ^[0-9]+$ ]] || return 0
    ((behind == 0)) || printf '    behind=%s by %d commit(s); run: git fetch && git pull --ff-only\n' "$upstream" "$behind"
}

preflight_all
preflight_report | sed 's/^/    /'
report_checkout
case "$HASEEN_DISTRO" in
cachyos | arch) ;;
omarchy)
    warn "this is an Omarchy host. haseen replaces Omarchy rather than layering on it;"
    warn "read docs/decisions/0001-haseen-replaces-omarchy.md before continuing."
    confirm "Continue on an Omarchy host?" || exit 1
    ;;
nixos) die "NixOS is not supported. haseen targets CachyOS and Arch." ;;
*) die "unsupported distro '${DISTRO_PRETTY:-unknown}'. haseen targets CachyOS and Arch." ;;
esac

if $UNINSTALL; then
    confirm "Remove the haseen tree from $PREFIX?" || exit 1
    start_logging install "${argv[@]}"
    uninstall_tree
    exit 0
fi

# The guided choice: asked for (--pick) or at a terminal with nothing decided
# on the command line. Piped or --yes runs keep the defaults and ask nothing.
PICKED=false
if ! $LAYERS_GIVEN && ! $ASSUME_YES && ! $TREE_ONLY && [[ -z $VAPT_GROUPS ]] && { $PICK || [[ -t 0 ]]; }; then
    picker_run "${DEFAULT_LAYERS[@]}"
    LAYERS=("${PICK_LAYERS[@]}")
    PICKED=true
fi

selection="${LAYERS[*]}"
[[ -z $VAPT_GROUPS ]] || selection+="${selection:+; }vapt groups=$VAPT_GROUPS"
confirm "Install haseen into $PREFIX and apply: $selection${PICK_SETUP[*]:+, then setup: ${PICK_SETUP[*]}}?" || exit 1
if $PICKED; then picker_save; fi
# The run keeps a log from here (plan 297): the picker above draws on the
# terminal and stays out of it. The layers, migrations and seeds below write
# into the same log.
start_logging install "${argv[@]}"
install_tree
if $TREE_ONLY; then
    stamp_install tree
    exit 0
fi

# Under --dry-run nothing was copied, so plan the layers from the checkout.
haseen_bin="$PREFIX/bin/haseen"
$DRY_RUN && haseen_bin="$REPO/bin/haseen"
# Normalize the checkout path as well as the installed path; the installed tree
# is absent during --dry-run.
installed_haseen_path="$(readlink -f -- "$(dirname "$haseen_bin")/../share/haseen")"
flags=()
$DRY_RUN && flags+=(--dry-run)
$ASSUME_YES && flags+=(--yes)
# A HOME haseen has run in (a migration ledger, the shell config, or a theme
# set) is an upgrade even when no migration was ever recorded; decided before
# the layers write theme.name.
fresh_home=true
if [[ -d $HASEEN_USER_STATE/migrations || -e $HASEEN_USER_CONFIG/shell.json || -e $HASEEN_USER_STATE/current/theme.name ]]; then
    fresh_home=false
fi
if ((${#LAYERS[@]})); then
    # The default console steps aside where it has no binaries (no cargo,
    # no pinned release) rather than stop the install; doctor says how to
    # get it. Asked for with --layers, it is an error like any layer.
    console_optional=1
    ! $LAYERS_GIVEN || console_optional=0
    HASEEN_CONSOLE_OPTIONAL=$console_optional HASEEN_PATH="$installed_haseen_path" "$haseen_bin" layer apply "${LAYERS[@]}" "${flags[@]}"
fi
installer_rc=0
if [[ -n $VAPT_GROUPS ]]; then
    if [[ $VAPT_GROUPS == all ]]; then vapt_args=(--all)
    else vapt_args=(--groups "$VAPT_GROUPS")
    fi
    HASEEN_PATH="$installed_haseen_path" HASEEN_INSTALL_PATH="$PREFIX/share/haseen" "$haseen_bin" layer apply vapt "${flags[@]}" -- "${vapt_args[@]}" || installer_rc=$?
fi
# Tooling-only opt-in does not apply hardware quirks or unrelated migrations.
# Its stamp reads as tree-only: no layer or migration of the update path ran.
if $VAPT_ONLY; then
    ((installer_rc != 0)) || stamp_install tree
    exit "$installer_rc"
fi

# A fresh HOME has nothing to upgrade, so its migrations are recorded as
# sealed; an existing haseen user gets what is genuinely pending run.
if ! $fresh_home; then
    HASEEN_PATH="$installed_haseen_path" "$haseen_bin" migrate "${flags[@]}"
else
    HASEEN_PATH="$installed_haseen_path" "$haseen_bin" migrate --seal "${flags[@]}"
    # A first install also seeds haseen.nvim when ~/.config/nvim is absent
    # (plan 065). An existing config is left alone, and later runs never seed.
    HASEEN_PATH="$installed_haseen_path" "$haseen_bin" setup nvim --if-absent "${flags[@]}" ||
        warn "haseen.nvim was not seeded; run: haseen setup nvim"
fi

# The user-level defaults (fontconfig, the shell rc include, mux, yazi,
# capture, handlers): every run, fresh or upgrade. A seed writes only what is
# missing, so a file the user has made their own is never touched; a seed
# that fails is named, and the others are still in place.
HASEEN_PATH="$installed_haseen_path" "$haseen_bin" seed user "${flags[@]}" ||
    warn "some seeds failed (named above); fix them and run: haseen seed user"

# Hardware quirks are matched against this machine and applied once each; the
# ledger makes a reinstall and every later run a no-op.
HASEEN_PATH="$installed_haseen_path" "$haseen_bin" hw apply "${flags[@]}"

# Everything the update path asks for is done; the optional setup steps below
# are the picker's, which `haseen update haseen` (--yes) never runs.
((installer_rc != 0)) || stamp_install full

# The optional setup steps the picker chose; none otherwise.
picker_run_setup "$haseen_bin" "${flags[@]}"
exit "$installer_rc"
