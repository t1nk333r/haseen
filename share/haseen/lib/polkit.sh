# shellcheck shell=bash
# polkit.sh — the password prompts the shell holds open (plan 290). Sourced
# after common.sh by `haseen shell restart` and the update's desktop reload.
#
# The haseen shell is the session's polkit agent. Each prompt it shows has a
# polkit-agent-helper@…-UID.service waiting in PAM for the password; when the
# shell stops, each waiting helper's conversation fails, and pam_faillock
# counts that as a failed password. Three lock the account for ten minutes:
# on luna (2026-12-13) a `haseen update` restarted the shell while six
# prompts waited, and sudo refused every password until the lock ended.

# polkit_prompts_waiting — how many of this user's polkit prompts wait for a
# password (a read: systemctl list-units as any user).
polkit_prompts_waiting() {
    local uid
    uid="$(id -u)"
    systemctl list-units --no-legend --plain --state=active "polkit-agent-helper@*-$uid.service" 2>/dev/null |
        grep -c 'polkit-agent-helper@' || true
}

# polkit_restart_blocked — true while a prompt waits: a shell restart now
# would count each one as a failed password. Says what to do.
polkit_restart_blocked() {
    local n
    n="$(polkit_prompts_waiting)"
    ((n > 0)) || return 1
    warn "$n password prompt(s) are waiting: restarting the shell now would count each as a failed password, and three lock your account for ten minutes (pam_faillock)"
    warn "type your password in each prompt (Cancel counts as a failed one too), then restart the shell: haseen shell restart"
    return 0
}
