#!/bin/sh
# SECURITY (2026-11-28): our code under /media/developer must not be writable by anyone but root.
# root runs/bind-mounts these folders at every boot (early.sh at ~13 s, hooks 29–43, daemons that re-run their .py every
# minute), but deploys from Windows and LG's app installer left them 777 → any process with ANY uid could swap e.g.
# poweron-home.sh or framegate.py and get root. Every writer of these folders is root (explorer backend, power-on daemon,
# epg/adblock/framegate, ssh deploys), so nothing loses access. Idempotent and fast (only touches what is wrong).
#  - our folders + our com.user.* apps + Homebrew Channel's app/service (its dropbear and exec service run as root):
#    owner root:root, group/other write bit removed (exec bits kept). LG's app installer resets app folders to 777 on
#    every (re)install → also run by install/install.js and the apps' tv-install.sh; LG's devmode.sh does
#    `chmod -R 777 /media/developer` at every boot → also run right after it (see the devmode.sh copy below).
#  - sticky bit on the shared parents (/media/developer, apps, apps/usr, apps/usr/palm, …/applications, …/services,
#    …/packages): nobody can rename/delete a root
#    folder there and put a fake one in its place. Stock entries (.ssh, jail_app.conf, tmp, log) untouched.
# Original modes are saved once to /media/developer/myhome-sec/perms-before.txt.
# Off: touch /media/developer/myhome-sec/perms.off.   Undo: sh /media/developer/myhome-sec/perms-restore.sh
D=/media/developer
P=$D/apps/usr/palm
S=$D/myhome-sec
LOG=/tmp/myhome-sec.log
[ -e $S/perms.off ] && { echo "perms: off" >> $LOG; exit 0; }
# LG's devmode.service (~35 s into boot) runs `chmod -R 777 /media/developer` EVERY boot. So bind-mount a copy of the
# stock /etc/systemd/system/scripts/devmode.sh with ONE added line right after that chmod: run this hook → the 777
# window shrinks from ~7 s (until this boot hook) to well under a second. The copy lives in /var/lib/myhome (outside
# /media/developer, never chmodded). Stock file never modified; if LG changes that line, nothing is mounted.
# `sh 28-perms-lock.sh devmode` = only this mount (fast; called by early.sh at ~13 s, before devmode.service starts).
DM=/etc/systemd/system/scripts/devmode.sh
if ! grep -q 28-perms-lock $DM 2>/dev/null; then
  if grep -q '^ *chmod -R 777 \${TMPDEVDIR} \${MEDIADEVDIR}$' $DM; then
    mkdir -p /var/lib/myhome
    awk '{ print } /^ *chmod -R 777 \$\{TMPDEVDIR\} \$\{MEDIADEVDIR\}$/ { print "    # myhome: our code folders root-only again right away (hook 28)"; print "    [ -f /var/lib/webosbrew/init.d/28-perms-lock.sh ] && sh /var/lib/webosbrew/init.d/28-perms-lock.sh || :" }' $DM > /var/lib/myhome/devmode.sh &&
      chown root:root /var/lib/myhome/devmode.sh && chmod 755 /var/lib/myhome/devmode.sh &&
      mount --bind /var/lib/myhome/devmode.sh $DM && echo "perms: devmode.sh patched at t=$(cut -d' ' -f1 /proc/uptime)s" >> $LOG
  else echo "perms: devmode.sh chmod line not found -> not patched" >> $LOG; fi
fi
[ "$1" = devmode ] && exit 0
mkdir -p $S && chown root:root $S && chmod 755 $S
B=$S/perms-before.txt
LIST="$D/myhome-home $D/myhome-saver $D/myhome-poweron $D/myhome-adblock $D/myhome-browser $D/myhome-keyfilter $D/myhome-sec
 $D/notif-patched $D/inputcommon-patched $D/maliit-qml $D/a11y-empty $D/criu-backup $D/lg-photos-backup $D/lgbrowser-backup
 $D/.explorer-trash $D/perflog
 $P/applications/com.user.browser $P/applications/com.user.explorer $P/applications/com.user.iptv
 $P/packages/com.user.browser $P/packages/com.user.explorer $P/packages/com.user.iptv
 $P/applications/org.webosbrew.hbchannel $P/services/org.webosbrew.hbchannel.service $P/packages/org.webosbrew.hbchannel
 $P/applications/youtube.leanback.v4 $P/packages/youtube.leanback.v4 $D/apps/var $D/apps/.scripts"
# (2026-11-28) + YouTube (public group = can reach Homebrew's root exec, so its code must not be swappable) and the
# installer's opkg database / scripts (appinstalld runs as root and reads them) — all written only by root.
n=0
for p in $LIST; do
  [ -e "$p" ] || continue
  bad=$(find "$p" \( ! -user 0 -o ! -group 0 -o -perm -0020 -o -perm -0002 \) ! -type l 2>/dev/null | head -1)
  [ -n "$bad" ] || continue
  # one-time record of what it was (mode uid gid path) for perms-restore.sh; never overwritten. Per path, so paths
  # added to LIST later also get their baseline (before: only the very first run recorded anything).
  grep -q " $p\$" $B 2>/dev/null || find "$p" ! -type l -print0 2>/dev/null | xargs -0 stat -c '%a %u %g %n' >> $B
  chown -R -h root:root "$p"; chmod -R go-w "$p"; n=$((n+1))
done
[ -f $B ] && [ ! -f $B.done ] && [ $n -gt 0 ] && touch $B.done   # the first run that fixed something is the baseline
for p in $D $D/apps $D/apps/usr $P $P/applications $P/services $P/packages; do
  [ -d "$p" ] || continue
  [ -k "$p" ] && continue
  [ -f $S/sticky-before.txt ] && grep -q " $p\$" $S/sticky-before.txt || stat -c '%a %n' "$p" >> $S/sticky-before.txt
  chmod +t "$p"; n=$((n+1))
done
[ $n -gt 0 ] && echo "perms: locked $n item(s) at t=$(cut -d' ' -f1 /proc/uptime)s" >> $LOG
# undo script (rewritten each time so it always matches the saved lists)
cat > $S/perms-restore.sh <<'EOF'
#!/bin/sh
# Put back the modes/owners recorded by 28-perms-lock.sh (then: touch perms.off, or remove the hook, or it re-locks at boot).
S=/media/developer/myhome-sec
[ -f $S/perms-before.txt ] && while read -r m u g f; do [ -e "$f" ] && chown -h "$u:$g" "$f" && chmod "$m" "$f"; done < $S/perms-before.txt
[ -f $S/sticky-before.txt ] && while read -r m f; do chmod "$m" "$f"; done < $S/sticky-before.txt
echo restored
EOF
chmod 755 $S/perms-restore.sh
exit 0
