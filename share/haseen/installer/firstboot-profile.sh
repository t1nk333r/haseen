# shellcheck shell=sh
# haseen first boot (plan 260): the installer puts this in /etc/profile.d/.
# A login shell on tty1 finishes haseen's install; the script itself checks
# that the user is the one the installer created and removes this file when
# it succeeds. Not exec: a failure leaves the user at a shell.
if [ "$(tty)" = /dev/tty1 ] && [ -r /var/lib/haseen/firstboot.conf ] && [ -x /usr/local/lib/haseen/firstboot ]; then
    /usr/local/lib/haseen/firstboot
fi
