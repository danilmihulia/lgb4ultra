#!/bin/sh
# SECURITY (2026-12-01): keep LG firmware updates away — a new firmware (e.g. the webOS 26 platform upgrade LG offered
# on 2026-12-01) would very likely close the root exploit and wipe all of this, and LG firmware can't be rolled back.
# Homebrew Channel's "Block system updates" does the same thing, but from its startup script at ~33 s — LG's update
# service starts at ~30 s and checked the server first (2026-12-01: "update available" notice on a PS5 boot). So:
#  - called by early.sh at ~13 s (and again as boot hook 27 as a fallback): a copy of /etc/hosts is bind-mounted over
#    it (same as Homebrew Channel does; stock file never modified) and LG's update servers point to 127.0.0.1;
#  - also covers nsu.lge.com and snu-dev.lge.com, which the update binary knows but Homebrew's list misses.
# Homebrew Channel's own block (at ~33 s) and our adblock (hook 42) then add their lines on top — duplicates are harmless.
# Off: touch /media/developer/myhome-sec/updateblock.off (+ reboot). Updates then still blocked by Homebrew Channel's
# option unless that is switched off too.
LOG=/tmp/myhome-sec.log
HOSTS="snu.lge.com snu-dev.lge.com nsu.lge.com su.lge.com su-dev.lge.com su-ssl.lge.com"
MARK="# myhome: LG firmware update servers (hook 27)"
[ -e /media/developer/myhome-sec/updateblock.off ] && { echo "updateblock: off" >> $LOG; exit 0; }
grep -qF "$MARK" /etc/hosts 2>/dev/null && exit 0
# /etc/hosts lives on a read-only overlay: write only into a bind-mounted copy
if ! grep -q " /etc/hosts " /proc/mounts; then
  cp /etc/hosts /tmp/myhome-hosts && mount --bind /tmp/myhome-hosts /etc/hosts ||
    { echo "updateblock: mount FAILED" >> $LOG; exit 0; }
fi
# Our adblock (hook 42) drops everything after its '# MYHOME-ADBLOCK' line every minute → our lines go BEFORE it.
# Rewrite in place (cat >), never mv: /etc/hosts is a mount point.
L=$(printf '%s\n127.0.0.1 %s\n::1 %s' "$MARK" "$HOSTS" "$HOSTS")
awk -v l="$L" '/^# MYHOME-ADBLOCK/ && !d { print l; d=1 } { print } END { if (!d) print l }' /etc/hosts > /tmp/myhome-hosts.new &&
  grep -qF "$MARK" /tmp/myhome-hosts.new && cat /tmp/myhome-hosts.new > /etc/hosts &&
  echo "updateblock: LG update servers blocked at t=$(cut -d' ' -f1 /proc/uptime)s" >> $LOG
rm -f /tmp/myhome-hosts.new
exit 0
