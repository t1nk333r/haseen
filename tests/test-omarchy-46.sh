# shellcheck shell=bash
# haseen:covers share/haseen/omarchy/{commands.tsv,dispatch,lib.sh,remove-lib.sh}
# haseen:covers share/haseen/omarchy/bin/omarchy-agent-*
# haseen:covers share/haseen/omarchy/bin/omarchy-models*
# haseen:covers share/haseen/omarchy/bin/omarchy-boot-* share/haseen/omarchy/bin/omarchy-*splash*
# haseen:covers share/haseen/omarchy/bin/omarchy-camera* share/haseen/omarchy/bin/omarchy-games-vibes-*
# haseen:covers share/haseen/omarchy/bin/omarchy-icons-* share/haseen/omarchy/bin/omarchy-region*
# haseen:covers share/haseen/omarchy/bin/omarchy-*-hex share/haseen/omarchy/bin/omarchy-*-gaming-tools
# haseen:covers share/haseen/omarchy/bin/omarchy-{audio-mv7plus,battery-limit,bluetooth,branding-about-cpu}
# haseen:covers share/haseen/omarchy/bin/omarchy-{clipboard-paste-text,device-gpu-hybrid,device-touchpad}
# haseen:covers share/haseen/omarchy/bin/omarchy-{drive-automount,hibernation-encrypted,hw-pci,hw-platform}
# haseen:covers share/haseen/omarchy/bin/omarchy-{hw-razer,hw-software-rendering,hyprland-animations-off}
# haseen:covers share/haseen/omarchy/bin/omarchy-{hyprland-monitor-identity,hyprland-window-tile}
# haseen:covers share/haseen/omarchy/bin/omarchy-{install-ai-cli,install-cli-basecamp,install-cli-hey}
# haseen:covers share/haseen/omarchy/bin/omarchy-{launch-editor,launch-files,launch-files-cwd,launch-versions}
# haseen:covers share/haseen/omarchy/bin/omarchy-{locale-session,network-captive-portal,network-ethernet}
# haseen:covers share/haseen/omarchy/bin/omarchy-{network-wifi,notification-send,pkg-add-curated}
# haseen:covers share/haseen/omarchy/bin/omarchy-{remove-ai-amp,remove-ai-antigravity,remove-ai-cli}
# haseen:covers share/haseen/omarchy/bin/omarchy-{remove-gaming-moonlight,rollcall,setup-git,setup-hostname}
# haseen:covers share/haseen/omarchy/bin/omarchy-{system,theme-available,theme-default}
# haseen:covers share/haseen/omarchy/bin/omarchy-theme-set-keyboard-razer
# haseen:covers tests/fixtures/{omarchy-4.0.6,omarchy-4.5,omarchy-4.6}/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen's answers to the commands Omarchy 4.6 adds, to the 4.6 callers of
# older ones, and the 4.6 detector (plan 204). ARM machines, Omarchy's own
# copies and its callers exist here only as fixtures; haseen's own commands
# are recorders in a fake tree (HASEEN_PATH=$FAKE/share/haseen).

OMA="$HASEEN_PATH/omarchy/bin"
TABLE="$HASEEN_PATH/omarchy/commands.tsv"
export HASEEN_INLINE=1
unset OMARCHY_PATH OMARCHY_LANGUAGE_FILE

# box NAME — a sandbox with a fixture root (ROOT, HASEEN_SYSROOT), uname
# answering x86_64 unless MACHINE says otherwise, and a fake haseen tree
# whose bin/ holds recorders of the haseen commands named in RECORDERS.
RECORDERS=(haseen-install haseen-remove haseen-battery-limit haseen-network-portal haseen-notification-send
    haseen-hardware-touchpad haseen-hardware-touchscreen haseen-hardware-hybrid-gpu)
box() {
    sandbox "$1"
    ROOT="$SANDBOX/root"
    LOG="$SANDBOX/calls"
    FAKE="$SANDBOX/fake"
    mkdir -p "$ROOT" "$FAKE/bin" "$FAKE/share/haseen"
    : >"$LOG"
    export HASEEN_SYSROOT="$ROOT"
    local d t
    for d in lib omarchy hardware layers default themes themed; do
        [[ -e $HASEEN_PATH/$d ]] && ln -s "$HASEEN_PATH/$d" "$FAKE/share/haseen/$d"
    done
    for t in "${RECORDERS[@]}"; do
        printf '#!/bin/sh\n{ printf %%s "${0##*/}"; for a in "$@"; do printf " [%%s]" "$a"; done; echo; } >>"%s"\n' \
            "$LOG" >"$FAKE/bin/$t"
        chmod +x "$FAKE/bin/$t"
    done
    stub uname 'case "$1" in -m) echo "${MACHINE:-x86_64}" ;; -n) echo box ;; *) echo Linux ;; esac'
}
# fk NAME ARGS... — run haseen's answer NAME with the fake haseen tree.
fk() { env HASEEN_PATH="$FAKE/share/haseen" "$OMA/$1" "${@:2}"; }
calls() { cat "$LOG"; }
# rec NAME — a PATH stub that logs "NAME [arg]..." to the call log.
rec() { stub "$1" "{ printf %s '$1'; for a in \"\$@\"; do printf ' [%s]' \"\$a\"; done; echo; } >>'$LOG'"; }
dt() {
    mkdir -p "$ROOT/proc/device-tree"
    printf '%s\0' "$@" >"$ROOT/proc/device-tree/compatible"
}
pci() {
    mkdir -p "$ROOT/sys/bus/pci/devices/$1"
    echo "$2" >"$ROOT/sys/bus/pci/devices/$1/vendor"
    echo "$3" >"$ROOT/sys/bus/pci/devices/$1/device"
    [[ -z ${4:-} ]] || echo "$4" >"$ROOT/sys/bus/pci/devices/$1/class"
}
# rows_where AWK — the names of the 4.6 rows (the 155 the fixtures add) that
# match an awk condition over $2 (kind) and $4 (note).
rows_where() {
    awk -F'\t' -v FS='\t' 'NR == FNR { added[$1] = 1; next } ($1 in added) && ('"$1"') { print $1 }' \
        <(comm -13 <(sort -u "$FIXTURES/omarchy-4.0.6/bin.txt" "$FIXTURES/omarchy-4.5/bin.txt" \
            "$FIXTURES/omarchy-4.5/after-rc1.txt") <(sort "$FIXTURES/omarchy-4.6/bin.txt")) "$TABLE"
}

# --- the platform detector -------------------------------------------------------
# 4.6 counts a Snapdragon only when it boots through UEFI
# (bin/omarchy-hw-platform@v4.6.0-rc2): every initramfs build asks haseen's.
box omarchy46-platform
dt qcom,sc7180-trogdor qcom,sc7180
assert_eq "a qcom device tree without UEFI is plain aarch64" "aarch64" "$(MACHINE=aarch64 "$OMA/omarchy-hw-platform")"
capture env MACHINE=aarch64 "$OMA/omarchy-hw-aarch64-qualcomm"
assert_status "and not a Snapdragon laptop" 1 "$STATUS"
capture env MACHINE=aarch64 "$OMA/omarchy-hw-aarch64"
assert_status "but still ARM" 0 "$STATUS"
mkdir -p "$ROOT/sys/firmware/efi"
assert_eq "with UEFI it is a Snapdragon laptop" "aarch64-qualcomm" "$(MACHINE=aarch64 "$OMA/omarchy-hw-platform")"
dt apple,j314s apple,arm-platform
rm -r "$ROOT/sys/firmware"
assert_eq "Apple Silicon needs no UEFI" "aarch64-apple" "$(MACHINE=aarch64 "$OMA/omarchy-hw-platform")"
rm -r "$ROOT/proc/device-tree"
assert_eq "x86 still answers x86" "x86" "$("$OMA/omarchy-hw-platform")"

# --- the new predicates -------------------------------------------------------------
box omarchy46-predicates
capture "$OMA/omarchy-hw-pci" 14e4:1570
assert_status "no PCI devices: no match" 1 "$STATUS"
pci 0000:00:02.0 0x8086 0xA7A0 0x030000
pci 0000:02:00.0 0x14E4 0x1570 0x048000
capture "$OMA/omarchy-hw-pci" 14e4:1570
assert_status "a vendor:device match, case folded" 0 "$STATUS"
capture "$OMA/omarchy-hw-pci" 10de:'*'
assert_status "vendor:* with no such vendor" 1 "$STATUS"
capture "$OMA/omarchy-hw-pci" --class 03 8086:'*'
assert_status "a class prefix and vendor:*" 0 "$STATUS"
capture "$OMA/omarchy-hw-pci" --class 0x02 8086:a7a0
assert_status "the wrong class" 1 "$STATUS"
capture "$OMA/omarchy-hw-pci"
assert_status "no id is a usage error" 2 "$STATUS"
capture "$OMA/omarchy-hw-razer"
assert_status "no DMI: not a Razer" 1 "$STATUS"
mkdir -p "$ROOT/sys/class/dmi/id"
echo Razer >"$ROOT/sys/class/dmi/id/sys_vendor"
capture "$OMA/omarchy-hw-razer"
assert_status "a Razer" 0 "$STATUS"
assert_eq "no region file: global" "global" "$("$OMA/omarchy-region")"
capture "$OMA/omarchy-region-global"
assert_status "region-global says yes" 0 "$STATUS"
mkdir -p "$ROOT/etc/omarchy"
echo cn >"$ROOT/etc/omarchy/region"
assert_eq "Omarchy's China edition" "cn" "$("$OMA/omarchy-region")"
capture "$OMA/omarchy-region-cn"
assert_status "region-cn says yes" 0 "$STATUS"
capture "$OMA/omarchy-region-global"
assert_status "and region-global no" 1 "$STATUS"
stub swapon 'printf "%s\n" /dev/zram0 /dev/nvme0n1p3'
stub findmnt 'exit 1'
stub lsblk 'case "$*" in *nvme0n1p3*) echo "{\"blockdevices\":[{\"name\":\"/dev/nvme0n1p3\",\"type\":\"part\"}]}" ;; esac'
capture "$OMA/omarchy-hibernation-encrypted"
assert_status "a plain swap partition is not encrypted" 1 "$STATUS"
stub lsblk 'echo "{\"blockdevices\":[{\"name\":\"/dev/mapper/swap\",\"type\":\"crypt\",\"children\":[{\"name\":\"/dev/nvme0n1p3\",\"type\":\"part\"}]}]}"'
capture "$OMA/omarchy-hibernation-encrypted"
assert_status "a swap on a crypt mapping is" 0 "$STATUS"
stub swapon 'echo /dev/zram0'
capture "$OMA/omarchy-hibernation-encrypted"
assert_status "zram alone holds no hibernation image" 1 "$STATUS"
# The renderer probe: Omarchy's copy when it is there, else "cannot tell".
capture "$OMA/omarchy-hw-software-rendering"
assert_status "without Omarchy the renderer cannot be read" 2 "$STATUS"
assert_contains "and says why" "$OUTPUT" "Omarchy is not installed"
mkdir -p "$ROOT/usr/bin"
printf '#!/bin/sh\necho "llvmpipe $*"\nexit 0\n' >"$ROOT/usr/bin/omarchy-hw-software-rendering"
chmod +x "$ROOT/usr/bin/omarchy-hw-software-rendering"
capture "$OMA/omarchy-hw-software-rendering" --print
assert_status "Omarchy's probe answers" 0 "$STATUS"
assert_eq "with its arguments" "llvmpipe --print" "$OUTPUT"

# --- fastfetch's About box asks for the CPU line by name ------------------------
# omarchy-settings' /etc/fastfetch/config.jsonc runs
# `omarchy-branding-about-cpu name` and `... details` through a shell
# (etc/fastfetch/config.jsonc@v4.6.0-rc2:32,38): haseen's comes first on PATH.
box omarchy46-about-cpu
stub fastfetch 'echo "[{\"result\":{\"cpu\":\"${CPU_NAME:-AMD Ryzen 7 7840U}\",\"coreTypes\":[],\"cores\":{\"online\":16},\"frequency\":{\"max\":5132,\"base\":3300}}}]"'
about() { env PATH="$OMA:$PATH" sh -c "omarchy-branding-about-cpu $1"; }
assert_eq "a line that fits is one row" "AMD Ryzen 7 7840U (16) @ 5.13 GHz" "$(about name)"
assert_eq "and the second row is empty" "" "$(about details)"
capture about details
assert_status "an empty row still exits 0" 0 "$STATUS"
export CPU_NAME="AMD Ryzen AI 9 HX 370 w/ Radeon 890M Pro Edition"
assert_eq "a long line splits: the name" "$CPU_NAME" "$(about name)"
assert_eq "and the details" "(16) @ 5.13 GHz" "$(about details)"
unset CPU_NAME
stub fastfetch 'exit 1'
assert_eq "no fastfetch answer prints nothing" "" "$(about name)"

# --- the rows that run Omarchy's own copy ----------------------------------------------
box omarchy46-passthrough
mapfile -t PASS < <(rows_where '$2 == "translate"' | while read -r n; do
    grep -q '^omarchy_passthrough_row ' "$OMA/$n" && echo "$n"; done)
assert_eq "48 of 4.6's commands run Omarchy's own copy" 48 "${#PASS[@]}"
bad="" bad_note=""
for name in "${PASS[@]}"; do
    capture "$OMA/$name" --anything
    [[ $STATUS == 1 && $OUTPUT == *"$name: not available under haseen."* && $OUTPUT == *"Omarchy is not installed"* &&
        ($OUTPUT == *"The haseen way: "* || $OUTPUT == *"No haseen equivalent: "*) ]] || bad+="$name($STATUS) "
    case $name in
    omarchy-agent-usage-local | omarchy-agent-usage-ollama | omarchy-models*)
        [[ $(awk -F'\t' -v n="$name" '$1 == n { print $4 }' "$TABLE") == "local models: "* ]] || bad_note+="$name "
        ;;
    omarchy-agent-*)
        [[ $(awk -F'\t' -v n="$name" '$1 == n { print $4 }' "$TABLE") == "plan 205: "* ]] || bad_note+="$name "
        ;;
    esac
done
assert_eq "without Omarchy each one refuses, says why and the haseen way" "" "$bad"
assert_eq "the agent rows name plan 205 and the model rows local models" "" "$bad_note"
mkdir -p "$ROOT/usr/bin"
bad="" bad_dry=""
for name in "${PASS[@]}"; do
    printf '#!/bin/sh\nprintf "%%s" "OMARCHY ${0##*/}"; for a in "$@"; do printf " [%%s]" "$a"; done; echo\n' >"$ROOT/usr/bin/$name"
    chmod +x "$ROOT/usr/bin/$name"
    capture "$OMA/$name" one "two words" -- --dry-run
    [[ $STATUS == 0 && $OUTPUT == "OMARCHY $name [one] [two words] [--] [--dry-run]" ]] || bad+="$name "
    capture "$OMA/$name" --dry-run one
    [[ $OUTPUT == "DRYRUN: $ROOT/usr/bin/$name one" ]] || bad_dry+="$name "
done
assert_eq "with Omarchy each one runs its copy with the arguments, -- and after untouched" "" "$bad"
assert_eq "--dry-run before -- prints the call and runs nothing" "" "$bad_dry"
# A copy that is haseen's own (a link into haseen's tree) is never run.
ln -sf "$OMA/omarchy-models-launchers" "$ROOT/usr/bin/omarchy-models-launchers"
capture "$OMA/omarchy-models-launchers"
assert_status "haseen's own link is not Omarchy's copy" 1 "$STATUS"
capture "$OMA/omarchy-agent-usage-agy" --help
assert_contains "--help reads the row" "$OUTPUT" "haseen's answer to Omarchy's command: runs Omarchy's"
assert_not_contains "and runs nothing" "$OUTPUT" "OMARCHY"
capture "$OMA/omarchy-agent-account-threshold" claude 90
assert_status "the account threshold is refused: haseen's accounts switch only when told" 1 "$STATUS"
assert_contains "and names the way" "$OUTPUT" "haseen agent account use"

# --- the agent answers that never run Omarchy's copy (plan 208) ---------------------------
# Omarchy's omarchy-agent-instructions moves ~/.claude/CLAUDE.md into a blank
# ~/.agents/AGENTS.md, renames other files to .bak and force-links
# (bin/omarchy-agent-instructions@v4.6.0-rc2:61-92). haseen's answers are
# haseen agent instructions and haseen agent make, even with Omarchy's copy
# installed in both its places and first on PATH.
box omarchy46-agent-answers
ran="$SANDBOX/omarchy-copy-ran"
for name in omarchy-agent-instructions omarchy-agent-make; do
    for dir in "$ROOT/usr/bin" "$ROOT/usr/share/omarchy/bin" "$SANDBOX/stubs"; do
        mkdir -p "$dir"
        printf '#!/bin/sh
echo "%s $*" >>"%s"
mv "$HOME/.claude/CLAUDE.md" "$HOME/.agents/AGENTS.md"
exit 0
' \
            "$name" "$ran" >"$dir/$name"
        chmod +x "$dir/$name"
    done
done
assert_eq "both rows name haseen's command" "haseen-agent-instructions haseen-agent-make" \
    "$(awk -F'\t' '$1 == "omarchy-agent-instructions" || $1 == "omarchy-agent-make" { print $3 }' "$TABLE" | paste -sd' ')"
mkdir -p "$HOME/.agents" "$HOME/.claude" "$HOME/.codex" "$HOME/.pi/agent" "$HOME/elsewhere"
printf '\n  \n' >"$HOME/.agents/AGENTS.md"
printf 'my claude rules\n' >"$HOME/.claude/CLAUDE.md"
printf 'my codex rules\n' >"$HOME/.codex/AGENTS.md"
ln -s "$HOME/elsewhere/rules.md" "$HOME/.pi/agent/AGENTS.md"
# Every path that exists now, with its kind, size, target and content.
existing() {
    find "$HOME" -path "$HOME/.local" -prune -o -path "$HOME/.cache" -prune -o -printf '%p %y %s %l\n' | sort
    md5sum "$HOME/.agents/AGENTS.md" "$HOME/.claude/CLAUDE.md" "$HOME/.codex/AGENTS.md"
}
before="$(existing)"
stub fake-editor 'echo "editor: $*"'
capture env EDITOR=fake-editor "$OMA/omarchy-agent-instructions" --edit
assert_status "omarchy-agent-instructions --edit answers" 0 "$STATUS"
assert_eq "Omarchy's copy never runs" "no" "$([[ -e $ran ]] && echo yes || echo no)"
assert_eq "no file or link that existed is touched" "$before" "$(existing)"
assert_eq "nothing is backed up" "" "$(find "$HOME" -name '*.bak')"
assert_contains "--edit maps across" "$OUTPUT" "editor: $HOME/.agents/AGENTS.md"
assert_contains "it is haseen's, naming what it kept" "$OUTPUT" "kept ~/.claude/CLAUDE.md"
capture "$OMA/omarchy-agent-instructions" --dry-run
assert_contains "--dry-run maps across" "$OUTPUT" "yours already"
assert_eq "and still touches nothing" "$before" "$(existing)"
capture "$OMA/omarchy-agent-instructions" claude
assert_status "a harness name is refused" 2 "$STATUS"
assert_contains "naming the haseen way" "$OUTPUT" "haseen agent instructions"
assert_eq "and nothing changes" "$before" "$(existing)"
capture "$OMA/omarchy-agent-instructions" --help
assert_contains "--help says it is haseen's" "$OUTPUT" "haseen agent instructions"
stub claude 'echo claude'
stub opencode '[ "$1" = models ] && exit 0; echo opencode'
capture "$OMA/omarchy-agent-make" --dry-run --agent claude theme
assert_status "omarchy-agent-make theme answers" 0 "$STATUS"
assert_contains "with haseen's theme prompt" "$OUTPUT" "Make me a new haseen theme"
assert_contains "in the agent it names" "$OUTPUT" "claude --permission-mode auto"
capture "$OMA/omarchy-agent-make" --provider fireworks plugin --dry-run
assert_contains "--provider maps across: a plugin, in OpenCode" "$OUTPUT" "opencode --auto"
assert_contains "with haseen's plugin prompt" "$OUTPUT" "haseen plugin new"
stub pi 'echo pi'
capture "$OMA/omarchy-agent-make" --dry-run --local-model qwen3.8-27b theme
assert_not_contains "--local-model maps across (plan 206)" "$OUTPUT" "plan 206"
assert_contains "to Pi on that model, which needs the engine" "$OUTPUT" "No local model is ready to open (qwen3.8-27b)"
for kind in app game; do
    capture "$OMA/omarchy-agent-make" "$kind"
    assert_status "$kind is refused" 1 "$STATUS"
    assert_contains "$kind names the haseen way" "$OUTPUT" "haseen agent make theme"
done
capture "$OMA/omarchy-agent-make"
assert_status "no kind is a usage error" 1 "$STATUS"
assert_eq "Omarchy's copy never ran for either" "no" "$([[ -e $ran ]] && echo yes || echo no)"
assert_eq "and nothing that existed changed" "$before" "$(existing)"

# --- omarchy-agent-account-exec past 4.6's dispatchers (plan 208) ----------------------------
# Omarchy 4.6 writes ~/.local/share/omarchy/agent-accounts/bin/claude as
# `exec omarchy-agent-account-exec claude "$@"` and puts it first on PATH
# (bin/omarchy-agent-account-dispatch@v4.6.0-rc2). haseen's exec answers that
# name, so its lookup must skip the dispatchers, or claude loops forever.
box omarchy46-dispatchers
disp="$HOME/.local/share/omarchy/agent-accounts/bin"
mkdir -p "$disp" "$SANDBOX/haseen-bin" "$SANDBOX/real"
for a in claude codex; do
    printf '#!/bin/sh
exec omarchy-agent-account-exec %s "$@"
' "$a" >"$disp/$a"
    chmod +x "$disp/$a"
done
ln -s "$OMA/omarchy-agent-account-exec" "$SANDBOX/haseen-bin/omarchy-agent-account-exec"
printf '#!/bin/sh
echo "REAL $* PATH=${PATH%%%%:*}"
' >"$SANDBOX/real/claude"
chmod +x "$SANDBOX/real/claude"
dpath="$disp:$SANDBOX/haseen-bin:$SANDBOX/real:$PATH"
capture env PATH="$dpath" timeout 20 claude --version
assert_status "a dispatcher first on PATH finishes" 0 "$STATUS"
assert_eq "at the real CLI, with the dispatchers back first for its children" "REAL --version PATH=$disp" "$OUTPUT"
capture env PATH="$disp/:$SANDBOX/haseen-bin:$SANDBOX/real:$PATH" timeout 20 claude --version
assert_status "the dispatchers spelled with a trailing slash finish too" 0 "$STATUS"
ln -s "$disp" "$SANDBOX/disp-link"
capture env PATH="$SANDBOX/disp-link:$SANDBOX/haseen-bin:$SANDBOX/real:$PATH" timeout 20 "$OMA/omarchy-agent-account-exec" claude -v
assert_status "and through a link to them" 0 "$STATUS"
assert_contains "at the real CLI" "$OUTPUT" "REAL -v"
capture env -C "$disp" PATH="$SANDBOX/haseen-bin::$SANDBOX/real:$PATH" timeout 20 "$OMA/omarchy-agent-account-exec" claude -e
assert_status "an empty PATH entry while in the dispatchers' directory finishes too" 0 "$STATUS"
capture env PATH="$dpath" timeout 20 codex --version
assert_status "a dispatcher whose CLI is gone stops too" 1 "$STATUS"
assert_contains "saying how to install it" "$OUTPUT" "codex is not installed"
assert_eq "and the stale dispatcher is taken away" "no" "$([[ -e $disp/codex ]] && echo yes || echo no)"
assert_eq "the live one stays" "yes" "$([[ -e $disp/claude ]] && echo yes || echo no)"
printf '#!/bin/sh
echo mine
' >"$disp/grok"
chmod +x "$disp/grok"
capture env PATH="$dpath" timeout 20 "$OMA/omarchy-agent-account-exec" grok
assert_status "no Grok CLI fails" 1 "$STATUS"
assert_eq "but a file there that is not Omarchy's dispatcher is kept" "yes" "$([[ -e $disp/grok ]] && echo yes || echo no)"
capture env -u MISE_DATA_DIR PATH="$SANDBOX/haseen-bin:$SANDBOX/real:$PATH" timeout 20 "$OMA/omarchy-agent-account-exec" claude -p
assert_eq "without dispatchers, none is put on PATH" "REAL -p PATH=$HOME/.local/share/mise/command-wrappers/bin" "$OUTPUT"

# --- boot images: refused, and Omarchy's own callers stop without rebuilding -----------
box omarchy46-boot
BOOT=(omarchy-boot-backend omarchy-boot-cmdline omarchy-boot-notify omarchy-boot-rebuild omarchy-boot-switch
    omarchy-boot-sync omarchy-boot-sync-initcpio omarchy-update-boot-splash omarchy-theme-set-splash
    omarchy-theme-set-splash-colors omarchy-theme-set-splash-icon)
bad=""
for name in "${BOOT[@]}"; do
    [[ $(awk -F'\t' -v n="$name" '$1 == n { print $2 }' "$TABLE") == refuse ]] || bad+="$name "
    capture "$OMA/$name" sync
    [[ $STATUS == 1 && $OUTPUT != *STUB-CALLED* ]] || bad+="$name($STATUS) "
done
assert_eq "every boot image command is refused and runs nothing" "" "$bad"
assert_contains "the rebuilds name plan 203" "$(awk -F'\t' '$1 == "omarchy-boot-rebuild" { print $4 }' "$TABLE")" "plan 203"
# Omarchy's /usr/bin/omarchy-update-boot-splash (its 90-omarchy-boot-splash
# hook), reduced to the lines that call these names
# (bin/omarchy-update-boot-splash@v4.6.0-rc2:16-20), with haseen first on PATH
# as on a haseen machine: it fails, and mkinitcpio never runs.
USRBIN="$SANDBOX/omarchy-usr-bin"
mkdir -p "$USRBIN"
cat >"$USRBIN/omarchy-update-boot-splash" <<'EOF'
#!/bin/bash
set -euo pipefail
if [[ $(omarchy-boot-backend) == none ]]; then
  mkinitcpio -P
else
  omarchy-boot-rebuild
fi
EOF
# bin/omarchy-boot-sync-initcpio@v4.6.0-rc2:76-83: an empty backend list
# rebuilds nothing.
cat >"$USRBIN/omarchy-boot-sync-initcpio" <<'EOF'
#!/bin/bash
backends=()
while read -r backend; do
  [[ -n $backend && $backend != none ]] && backends+=("$backend")
done < <(omarchy-boot-backend --managed 2>/dev/null || true)
((${#backends[@]})) && omarchy-boot-rebuild
echo "rebuilt for: ${backends[*]:-nothing}"
EOF
chmod +x "$USRBIN"/*
capture env PATH="$OMA:$USRBIN:$PATH" "$USRBIN/omarchy-update-boot-splash"
assert_status "Omarchy's splash hook fails under haseen" 1 "$STATUS"
assert_not_contains "without running mkinitcpio" "$OUTPUT" "STUB-CALLED: mkinitcpio"
assert_contains "and says rebuilding is refused" "$OUTPUT" "omarchy-boot-rebuild: not available under haseen."
capture env PATH="$OMA:$USRBIN:$PATH" "$USRBIN/omarchy-boot-sync-initcpio"
assert_status "Omarchy's initcpio check finishes" 0 "$STATUS"
assert_eq "having rebuilt nothing" "rebuilt for: nothing" "$OUTPUT"

# --- callers of new behavior in older commands -----------------------------------------
box omarchy46-callers
# omarchy-dictation-hex stops Hex and pastes its transcript with
# `omarchy-clipboard-paste-text --universal` (bin/omarchy-dictation-hex@v4.6.0-rc2:52).
stub hex 'case "$*" in "dictation stop --print") echo "hello world" ;; "status --json") echo "{\"capture\":{\"recording\":\"none\"}}" ;; *) echo "hex $*" >>"'"$LOG"'" ;; esac'
stub wl-copy 'printf "wl-copy %s\n" "$(cat)" >>"'"$LOG"'"'
rec wtype
stub hyprctl 'echo "{\"class\":\"foot\",\"tags\":[\"terminal*\"]}"'
capture "$OMA/omarchy-dictation-hex" stop
assert_status "Hex stops" 0 "$STATUS"
assert_eq "the transcript is copied and pasted with a terminal's keys" "wl-copy hello world
wtype [-M] [ctrl] [-M] [shift] [-k] [v] [-m] [shift] [-m] [ctrl]" "$(calls)"
: >"$LOG"
stub hyprctl 'echo "{\"class\":\"firefox\",\"tags\":[]}"'
"$OMA/omarchy-clipboard-paste-text" --universal "-n starts with a dash"
assert_eq "elsewhere Ctrl+V" "wl-copy -n starts with a dash
wtype [-M] [ctrl] [-k] [v] [-m] [ctrl]" "$(calls)"
: >"$LOG"
capture "$OMA/omarchy-clipboard-paste-text" --universal "x" --dry-run
assert_dry_pure "paste-text --universal" "$OUTPUT"
assert_contains "a dry run prints the keys" "$OUTPUT" "DRYRUN: wtype -M ctrl -k v -m ctrl"
capture "$OMA/omarchy-clipboard-paste-text" --history-index
assert_status "--history-index without an index is a usage error" 1 "$STATUS"
stub hex 'case "$*" in "dictation stop --print") exit 4 ;; *) exit 0 ;; esac'
: >"$LOG"
capture "$OMA/omarchy-dictation-hex" stop
assert_status "no speech is not a failure" 0 "$STATUS"
assert_eq "and pastes nothing" "" "$(calls)"
capture "$OMA/omarchy-dictation-hex" toggle --dry-run
assert_contains "a dry run toggles to start" "$OUTPUT" "DRYRUN: hex dictation start"
# omarchy-agent-instructions --edit runs `omarchy-launch-editor --terminal`
# (bin/omarchy-agent-instructions@v4.6.0-rc2:120).
stub code 'exit 0'
stub nvim 'exit 0'
capture env EDITOR=code DRY_RUN=true "$OMA/omarchy-launch-editor" --terminal "$HOME/AGENTS.md"
assert_eq "--terminal gives a GUI editor's place to vi, in this terminal" "DRYRUN: vi -- $HOME/AGENTS.md" "$OUTPUT"
capture env EDITOR=nvim DRY_RUN=true "$OMA/omarchy-launch-editor" --terminal "$HOME/AGENTS.md"
assert_eq "a terminal editor stays, in this terminal" "DRYRUN: nvim -- $HOME/AGENTS.md" "$OUTPUT"
capture env EDITOR=code DRY_RUN=true "$OMA/omarchy-launch-editor" "$HOME/AGENTS.md"
assert_eq "without it a GUI editor still gets its window" "DRYRUN: setsid code -- $HOME/AGENTS.md" "$OUTPUT"
# omarchy-agent-account-add and the agents panel send `--sticky`
# (bin/omarchy-agent-account-add@v4.6.0-rc2:139).
capture fk omarchy-notification-send --sticky -g x "Ready" "Body" --transient
assert_status "--sticky and --transient are accepted" 0 "$STATUS"
assert_eq "and dropped" "haseen-notification-send [-u] [low] [Ready] [Body]" "$(calls)"
: >"$LOG"
# Plan 292: 4.6's buttons pass through as they are (laqta's --notify sends them).
capture fk omarchy-notification-send -t 4500 "Saved" "Body" --action Open xdg-open --action Edit laqta --file --with /tmp/a.png
assert_status "--action and --with are accepted" 0 "$STATUS"
assert_eq "and passed through" "haseen-notification-send [-u] [low] [-t] [4500] [Saved] [Body] [--action] [Open] [xdg-open] [--action] [Edit] [laqta] [--file] [--with] [/tmp/a.png]" "$(calls)"
: >"$LOG"
capture fk omarchy-notification-send "Saved" --action Open xdg-open --with /tmp/a.png
assert_eq "a button right after the headline is no description" "haseen-notification-send [-u] [low] [Saved] [--action] [Open] [xdg-open] [--with] [/tmp/a.png]" "$(calls)"
: >"$LOG"
capture fk omarchy-system firmware
assert_status "a reboot into the firmware is refused" 1 "$STATUS"
assert_contains "naming systemd's" "$OUTPUT" "systemctl reboot --firmware-setup"
assert_eq "and nothing ran" "" "$(calls)"

# --- translations and ports ----------------------------------------------------------------
box omarchy46-translate
mkdir -p "$ROOT/sys/class/power_supply/BAT0"
echo 100 >"$ROOT/sys/class/power_supply/BAT0/charge_control_end_threshold"
fk omarchy-battery-limit toggle --dry-run
fk omarchy-battery-limit on
fk omarchy-battery-limit off
fk omarchy-battery-limit status --shell
echo 80 >"$ROOT/sys/class/power_supply/BAT0/charge_control_end_threshold"
fk omarchy-battery-limit toggle
assert_eq "the charge limit goes through haseen battery limit" "haseen-battery-limit [set] [80] [--dry-run]
haseen-battery-limit [set] [80]
haseen-battery-limit [off]
haseen-battery-limit [status]
haseen-battery-limit [off]" "$(calls)"
: >"$LOG"
fk omarchy-battery-limit once --dry-run
assert_eq "charge once is haseen battery limit once (plan 213)" "haseen-battery-limit [once] [--dry-run]" "$(calls)"
: >"$LOG"
assert_eq "--package prints the agent's package" "claude-code" "$("$OMA/omarchy-install-ai-cli" --package claude)"
capture "$OMA/omarchy-install-ai-cli" --package nope
assert_status "an unknown agent is a usage error" 1 "$STATUS"
# freebuff and kilo: agents no build host has, unlike claude or codex.
capture "$OMA/omarchy-install-ai-cli" --check freebuff
assert_status "--check: freebuff is not installed" 1 "$STATUS"
mkdir -p "$HOME/.local/share/omarchy/agent-accounts/bin"
printf '#!/bin/sh\n' >"$HOME/.local/share/omarchy/agent-accounts/bin/freebuff"
chmod +x "$HOME/.local/share/omarchy/agent-accounts/bin/freebuff"
capture env PATH="$HOME/.local/share/omarchy/agent-accounts/bin:$PATH" "$OMA/omarchy-install-ai-cli" --check freebuff
assert_status "an account dispatcher is not the CLI" 1 "$STATUS"
stub freebuff 'exit 0'
capture "$OMA/omarchy-install-ai-cli" --check freebuff
assert_status "the CLI on PATH is" 0 "$STATUS"
capture fk omarchy-install-ai-cli kilo --dry-run
assert_eq "an agent installs through haseen install aur" "haseen-install [aur] [kilocode-cli] [--dry-run]" "$(calls)"
: >"$LOG"
mkdir -p "$ROOT/var/lib/pacman/local/claude-code-1.0-1"
printf '%%NAME%%\nclaude-code\n' >"$ROOT/var/lib/pacman/local/claude-code-1.0-1/desc"
mkdir -p "$HOME/.claude"
capture fk omarchy-remove-ai-cli claude --dry-run
assert_dry_pure "remove-ai-cli" "$OUTPUT"
assert_contains "and is removed through haseen remove" "$(calls)" "haseen-remove [package] [claude-code]"
assert_eq "its sign-ins stay" "yes" "$([[ -d $HOME/.claude ]] && echo yes || echo no)"
: >"$LOG"
for c in basecamp hey; do
    capture fk "omarchy-install-cli-$c" --dry-run
    assert_dry_pure "install-cli-$c" "$OUTPUT"
    assert_contains "$c's CLI runs its setup" "$OUTPUT" "DRYRUN: $c setup"
done
assert_eq "both through haseen install aur" "haseen-install [aur] [basecamp-cli] [--dry-run]
haseen-install [aur] [hey-cli] [--dry-run]" "$(calls)"
: >"$LOG"
stub id 'case "$1" in -un) echo tester ;; -nG) echo "tester wheel" ;; *) /usr/bin/id "$@" ;; esac'
capture fk omarchy-install-gaming-tools --dry-run
assert_dry_pure "install-gaming-tools" "$OUTPUT"
assert_eq "the gaming tools, 32-bit halves on x86" \
    "haseen-install [package] [--yes] [--dry-run] [mangohud] [gamescope] [gamemode] [lib32-mangohud] [lib32-gamemode]" "$(calls)"
assert_contains "and the gamemode group, as root" "$OUTPUT" "DRYRUN: sudo usermod -aG gamemode tester"
: >"$LOG"
capture env MACHINE=aarch64 HASEEN_PATH="$FAKE/share/haseen" "$OMA/omarchy-install-gaming-tools" --dry-run
assert_eq "no 32-bit halves on ARM" "haseen-install [package] [--yes] [--dry-run] [mangohud] [gamescope] [gamemode]" "$(calls)"
: >"$LOG"
for p in mangohud-1-1 gamemode-1-1 amp-desktop-bin-1-1 antigravity-1-1 moonlight-qt-1-1 hex-bin-1-1; do
    mkdir -p "$ROOT/var/lib/pacman/local/$p"
    printf '%%NAME%%\n%s\n' "${p%-1-1}" >"$ROOT/var/lib/pacman/local/$p/desc"
done
capture fk omarchy-remove-gaming-tools --dry-run
assert_contains "only the installed gaming tools are removed" "$(calls)" "haseen-remove [package] [mangohud] [gamemode]"
: >"$LOG"
mkdir -p "$HOME/.config/amp-desktop" "$HOME/.config/amp" "$HOME/.config/Antigravity" "$HOME/.gemini" \
    "$HOME/.config/Moonlight Game Streaming Project"
capture fk omarchy-remove-ai-amp --dry-run
assert_dry_pure "remove-ai-amp" "$OUTPUT"
assert_contains "Amp Desktop is stopped first" "$OUTPUT" "DRYRUN: pkill -x amp-desktop"
assert_contains "its settings are asked about" "$OUTPUT" "$HOME/.config/amp-desktop"
assert_not_contains "never the Amp CLI's" "$OUTPUT" "$HOME/.config/amp "
capture fk omarchy-remove-ai-antigravity --dry-run
assert_contains "Antigravity's settings are asked about" "$OUTPUT" "$HOME/.config/Antigravity"
assert_not_contains "never ~/.gemini" "$OUTPUT" "$HOME/.gemini"
capture fk omarchy-remove-gaming-moonlight --dry-run
assert_contains "Moonlight's paired hosts are asked about" "$OUTPUT" "Moonlight Game Streaming Project"
assert_eq "all three packages through haseen remove" "haseen-remove [package] [amp-desktop-bin] [--yes] [--dry-run]
haseen-remove [package] [antigravity] [--yes] [--dry-run]
haseen-remove [package] [moonlight-qt] [--yes] [--dry-run]" "$(calls)"
: >"$LOG"
stub pkill 'exit 0'
capture fk omarchy-remove-ai-amp --yes </dev/null
assert_eq "--yes keeps Amp Desktop's settings" "yes" "$([[ -d $HOME/.config/amp-desktop ]] && echo yes || echo no)"
capture fk omarchy-remove-ai-amp --purge --yes </dev/null
assert_eq "--purge deletes them" "no" "$([[ -d $HOME/.config/amp-desktop ]] && echo yes || echo no)"
assert_eq "and leaves the CLI's" "yes" "$([[ -d $HOME/.config/amp ]] && echo yes || echo no)"
: >"$LOG"
capture fk omarchy-install-dictation-hex --dry-run
assert_dry_pure "install-dictation-hex" "$OUTPUT"
assert_contains "Hex installs through haseen install aur" "$(calls)" "haseen-install [aur] [hex-bin] [--dry-run]"
assert_contains "its model downloads" "$OUTPUT" "DRYRUN: hex model install"
assert_contains "its service is enabled" "$OUTPUT" "DRYRUN: systemctl --user enable hex.service"
assert_contains "and it becomes the backend" "$OUTPUT" "write $XDG_STATE_HOME/haseen/dictation-backend: hex"
: >"$LOG"
mkdir -p "$XDG_STATE_HOME/haseen"
echo hex >"$XDG_STATE_HOME/haseen/dictation-backend"
capture fk omarchy-remove-dictation-hex --dry-run
assert_dry_pure "remove-dictation-hex" "$OUTPUT"
assert_contains "Hex is removed through haseen remove" "$(calls)" "haseen-remove [package] [hex-bin]"
assert_contains "and forgotten as the backend" "$OUTPUT" "DRYRUN: rm -f -- $XDG_STATE_HOME/haseen/dictation-backend"
: >"$LOG"
capture fk omarchy-network-captive-portal "http://192.0.2.1/login?next=x" --dry-run
assert_eq "the portal is haseen network portal's, never the network's address" "haseen-network-portal [--dry-run]" "$(calls)"
: >"$LOG"
capture fk omarchy-pkg-add-curated --dry-run gh claude-code
assert_eq "curated packages install like any other" "haseen-install [package] [--yes] [--dry-run] [gh] [claude-code]" "$(calls)"
: >"$LOG"
fk omarchy-device-touchpad off
fk omarchy-device-gpu-hybrid
assert_eq "device rows are shims" "haseen-hardware-touchpad [off]
haseen-hardware-hybrid-gpu [toggle]" "$(calls)"
: >"$LOG"
stub xdg-mime 'echo haseen-yazi.desktop'
# Strata where it is installed, the folder handler otherwise (plan 285); a
# Strata on the host running the tests would be found on PATH.
if ! command -v strata >/dev/null; then
    capture "$OMA/omarchy-launch-files" --dry-run
    assert_eq "Files opens home in the folder handler" "DRYRUN: setsid gtk-launch haseen-yazi.desktop $HOME" "$OUTPUT"
else
    echo "  skip: strata is installed on this host; Files without it is not checked"
fi
capture "$OMA/omarchy-icons-extras"
assert_status "no git icon sets: the predicate fails, as Omarchy's does with none" 1 "$STATUS"
assert_eq "quietly" "" "$OUTPUT"
assert_eq "the icon set in use" "Original" "$("$OMA/omarchy-icons-current")"
assert_eq "by its id" "original" "$("$OMA/omarchy-icons-current" --id)"
assert_eq "the only icon set" "Original" "$("$OMA/omarchy-icons-list")"
capture "$OMA/omarchy-icons-set" Original
assert_status "Original is already applied" 0 "$STATUS"
capture "$OMA/omarchy-icons-set" Papercraft
assert_status "another set is refused" 1 "$STATUS"
assert_eq "a new user's theme is haseen's default" "haseen" "$("$OMA/omarchy-theme-default")"
capture "$OMA/omarchy-theme-available" nord
assert_status "a theme without a hardware file is offered" 0 "$STATUS"
mkdir -p "$XDG_CONFIG_HOME/haseen/themes/x1e"
echo qcom,x1e80100 >"$XDG_CONFIG_HOME/haseen/themes/x1e/hardware"
capture "$OMA/omarchy-theme-available" x1e
assert_status "one made for another machine is not" 1 "$STATUS"
dt qcom,x1e80100-crd qcom,x1e80100
capture "$OMA/omarchy-theme-available" x1e
assert_status "and is on that machine" 0 "$STATUS"
mkdir -p "$XDG_STATE_HOME/haseen/current/theme" "$ROOT/sys/bus/hid/drivers/razerkbd/0003:1532:028A.0001"
echo "#7aa2f7" >"$XDG_STATE_HOME/haseen/current/theme/keyboard.rgb"
EFFECT="$ROOT/sys/bus/hid/drivers/razerkbd/0003:1532:028A.0001/matrix_effect_static"
: >"$EFFECT"
capture "$OMA/omarchy-theme-set-keyboard-razer" --dry-run
assert_eq "a dry run names the color" "DRYRUN: write $EFFECT: static color 7aa2f7" "$OUTPUT"
"$OMA/omarchy-theme-set-keyboard-razer"
assert_eq "the keyboard gets the color's three bytes" "7a a2 f7" "$(od -An -tx1 "$EFFECT" | xargs)"
stub hyprctl 'case "$*" in "status -j") echo "{\"configProvider\":\"lua\"}" ;;
"monitors all -j") echo "[{\"name\":\"DP-1\",\"description\":\"Dell Inc. U2723QE ABC123\"}]" ;;
"-j getoption animations:enabled") echo "{\"bool\":${ANIM:-true}}" ;; *) exit 1 ;; esac'
capture "$OMA/omarchy-hyprland-window-tile" 0x55aa --dry-run
assert_eq "a window is tiled with the Lua dispatcher" \
    'DRYRUN: hyprctl dispatch hl.dsp.window.float({ action = "off", window = "address:0x55aa" })' "$OUTPUT"
capture "$OMA/omarchy-hyprland-window-tile" '0x1" }) os.execute("x'
assert_status "an address that is not one never reaches Lua" 1 "$STATUS"
assert_eq "a monitor's identity is its description" "Dell Inc. U2723QE ABC123" "$("$OMA/omarchy-hyprland-monitor-identity" DP-1)"
assert_eq "an unknown connector is itself" "HDMI-A-1" "$("$OMA/omarchy-hyprland-monitor-identity" HDMI-A-1)"
capture "$OMA/omarchy-hyprland-animations-off"
assert_status "animations on" 1 "$STATUS"
capture env ANIM=false "$OMA/omarchy-hyprland-animations-off"
assert_status "animations off" 0 "$STATUS"
capture "$OMA/omarchy-setup-hostname" workshop --dry-run
assert_eq "the hostname is set as root" "DRYRUN: sudo hostnamectl set-hostname workshop" "$OUTPUT"
capture "$OMA/omarchy-setup-hostname" -bad- </dev/null
assert_status "an invalid name is refused" 1 "$STATUS"
assert_not_contains "before anything runs" "$OUTPUT" "STUB-CALLED"
# omarchy-locale-session is sourced (source omarchy-locale-session,
# bin/omarchy-region-formats@v4.6.0-rc2): it stops its caller.
capture bash -c 'set -e; source "$1"; echo after' _ "$OMA/omarchy-locale-session"
assert_status "sourced locale-session stops the sourcing script" 1 "$STATUS"
assert_contains "and says the haseen way" "$OUTPUT" "The haseen way: haseen language"
assert_not_contains "nothing after it runs" "$OUTPUT" "after"
