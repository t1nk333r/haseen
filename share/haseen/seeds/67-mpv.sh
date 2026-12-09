# shellcheck shell=bash
# mpv, haseen's default video player. Sourced by bin/haseen-seed-user.
#
# haseen:seed $CONFIG/mpv/mpv.conf|video player: the folder as a playlist, resume where you stopped
#
# The desktop layer installs mpv and makes it the video/* handler
# (layers/desktop/packages.txt, default/applications/mimeapps.list), so the
# player a double-click opens behaves like one: the rest of the folder plays
# next, the last frame stays up, and every file resumes. Seeded once; the
# user's afterwards (plan 254).
seed_main() {
    seed_user_file "$DEFAULTS/mpv/mpv.conf" "$CONFIG/mpv/mpv.conf"
}
