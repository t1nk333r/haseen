# shellcheck shell=bash
# Plan 273: haseen's own theme ships no images, and before this plan `haseen
# theme fetch` had none for it either, so a user on it whose background
# folder is empty has no background at all. Its backgrounds now come from
# HANCORE's Greek Noir: start the same detached fetch `haseen theme set`
# starts, which links the first image when there is no background yet. Only
# then: a user with images of their own is not sent a download they did not
# ask for (`haseen theme fetch haseen` gets them). HASEEN_THEME_FETCH=0 turns
# it off, as for `theme set`. Safe to re-run: once the images are cached the
# theme has backgrounds, and there is nothing to do.

# shellcheck source=../lib/common.sh
source "$HASEEN_PATH/lib/common.sh"
# shellcheck source=../layers/theme/theme-lib.sh
source "$HASEEN_PATH/layers/theme/theme-lib.sh"

[[ $(theme_current_name 2>/dev/null) == haseen ]] || exit 0
[[ -z $(theme_backgrounds haseen) ]] || exit 0
theme_fetch_in_background haseen
