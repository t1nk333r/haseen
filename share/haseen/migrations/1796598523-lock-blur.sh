# shellcheck shell=bash
# Plan 221: the lock screen shows a blurred copy of the background, rendered
# once per background change into ~/.local/state/haseen/lock/. A background
# chosen before plan 221 has no copy yet, so the lock would stay flat until
# the next change: render it now. Safe to re-run: an up-to-date copy is left
# alone, no background or no ImageMagick does nothing.

# shellcheck source=../lib/common.sh
source "$HASEEN_PATH/lib/common.sh"
# shellcheck source=../layers/theme/theme-lib.sh
source "$HASEEN_PATH/layers/theme/theme-lib.sh"

if have magick && [[ -e $THEME_BACKGROUND_LINK ]]; then
    theme_lock_background_render || warn "the lock screen's background was not blurred (run: haseen theme bg blur)"
fi
