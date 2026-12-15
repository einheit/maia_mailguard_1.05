#!/bin/sh
# process-changes.sh: writes maia.conf, maiad.conf and config.php in the
# directory the installer runs in, from openbsd/cfg_tpl and the parameters
# in installer.tmpl. The installer puts them in place afterwards.
#
# The values go through the environment to perl, so that a password with
# "#", "/" or "&" in it is written as it is.

. "$(dirname "$0")/installer-lib.sh"

tmpl() { sed -n "s/^$1=//p" installer.tmpl | head -n 1; }

MAIA_HOST=$(tmpl HOST)
MAIA_DOMAIN=$(tmpl DOMAIN)
MAIA_DBHOST=$(tmpl DBSERVER)
MAIA_DBUSER=$(tmpl DBUSER)
MAIA_DBNAME=$(tmpl DBNAME)
MAIA_PASSWORD=$(tmpl MAIAPASS)
MAIA_WEBSRV=$(tmpl WEBSRV)
# The web interface runs chrooted in /var/www (php-fpm), where MariaDB's
# socket is not: it reaches a database on this host over TCP.
MAIA_WEBDBHOST=$MAIA_DBHOST
[ "$MAIA_DBHOST" = localhost ] && MAIA_WEBDBHOST=127.0.0.1
export MAIA_HOST MAIA_DOMAIN MAIA_DBHOST MAIA_DBUSER MAIA_DBNAME MAIA_PASSWORD MAIA_WEBSRV MAIA_WEBDBHOST

for f in maia.conf maiad.conf config.php; do
  rm -f "$f"
  if ! perl -p -e '
        s/__HOST__/$ENV{MAIA_HOST}/g;
        s/__DOMAIN__/$ENV{MAIA_DOMAIN}/g;
        s/__WEBDBHOST__/$ENV{MAIA_WEBDBHOST}/g;
        s/__DBHOST__/$ENV{MAIA_DBHOST}/g;
        s/__DBUSER__/$ENV{MAIA_DBUSER}/g;
        s/__DBNAME__/$ENV{MAIA_DBNAME}/g;
        s/__PASSWORD__/$ENV{MAIA_PASSWORD}/g;
        s{http://example\.com/}{http://$ENV{MAIA_WEBSRV}/maia/}g;
      ' "openbsd/cfg_tpl/$f.tmpl" >"$f"; then
    fail "could not write $f"
    exit 1
  fi
  chmod 600 "$f"
done
ok "maia.conf, maiad.conf and config.php are written"
