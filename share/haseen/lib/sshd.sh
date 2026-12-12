# shellcheck shell=bash disable=SC2034  # SSHD_DROPIN is read by bin/haseen-setup-sshd
# sshd.sh — the SSH drop-in haseen writes (plans 185 and 276), shared by
# `haseen setup sshd` and haseen console's root helper, which must write the
# same bytes (core/console/src/ssh.rs; tests/test-console.sh compares them).
# sshd keeps the first value it reads for a keyword, and sshd_config includes
# sshd_config.d/*.conf in name order at its top: the drop-in sorts first, so
# no other drop-in can turn passwords or root login back on.

SSHD_DROPIN=/etc/ssh/sshd_config.d/01-haseen.conf

# sshd_dropin_text — the drop-in: no root login, no passwords.
sshd_dropin_text() {
    cat <<'TEXT'
# Written by `haseen setup sshd`.
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
TEXT
}
