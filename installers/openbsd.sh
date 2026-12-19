#!/bin/sh
#
# OpenBSD installer: Maia Mailguard on OpenBSD 7.9 or 8.0, the releases
# OpenBSD supports. See docs/README-openbsd.txt.
#
# Run as root from the top of the source tree (./install runs it):
#
#   sh installers/openbsd.sh
#
# or unattended, with the parameters in installer.tmpl:
#
#   MAIA_INSTALL_UNATTENDED=1 sh installers/openbsd.sh
#
# Maia gets the layout of its Linux installs, which suits OpenBSD: its
# configuration in /etc/maia, maiad in /usr/local/sbin, and its scripts,
# mail templates and working folders in /var/lib/maia, the home of the
# _maia account maiad runs as. maiad and the scripts are the Linux copies:
# OpenBSD's Perl is /usr/bin/perl too. Postfix from packages takes over
# from OpenBSD's own smtpd, clamd scans for viruses, and MariaDB holds the
# database when it is installed here. The web interface is in
# /var/www/maia, served by OpenBSD's httpd with PHP 8.3's php-fpm, both
# chrooted in /var/www.

if [ "$(uname)" != OpenBSD ] || [ ! -f openbsd/scripts/installer-lib.sh ]; then
  echo "Run this installer on OpenBSD, from the top of the Maia source tree." >&2
  exit 1
fi
. ./openbsd/scripts/installer-lib.sh

stage "Maia Mailguard: the installer for OpenBSD"

if [ "$(id -u)" != 0 ]; then
  fail "run the installer as root"
  exit 1
fi
release=$(uname -r)
case "$release" in
7.9|8.0) ;;
*)
  warn "this installer is for OpenBSD 7.9 and 8.0; this is OpenBSD $release"
  needs_attention
  ;;
esac

# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed

PATH=$(pwd)/openbsd/scripts:$PATH
export PATH

# the parameters, in installer.tmpl
get-info.sh || exit 1
tmpl() { sed -n "s/^$1=//p" installer.tmpl | head -n 1; }
fqdn=$(tmpl FQDN)
domain=$(tmpl DOMAIN)
dbname=$(tmpl DBNAME)
dbuser=$(tmpl DBUSER)
relay=$(tmpl RELAY)
db_install=0
grep -q -x DB_INSTALL installer.tmpl && db_install=1

echo "The install takes a while: it installs packages, fetches ClamAV's"
echo "signatures and SpamAssassin's rules."
ask "Press Enter to start, or Ctrl-C to stop:"
pause

stage "Writing the configuration"
process-changes.sh || exit 1

. ./openbsd/scripts/scanner-packages.sh
install_scanner_packages
# a database on another server: do its details reach it? (installer-lib.sh)
db_reachable

# conf_set FILE KEY VALUE: KEY set to VALUE in a clamd-style configuration
# file: the lines that set it already go, and the setting is added.
conf_set() {
  sed -i "/^$2[[:space:]]/d" "$1"
  echo "$2 $3" >>"$1"
}

stage "Setting up ClamAV"
# The configuration files come with a line that keeps clamd and freshclam
# from starting until it is removed. clamd's socket goes in its database
# folder, which stays across reboots, in the _clamav group, mode 660 (clamd
# makes it as _clamav, so cannot give it to a group that account is not
# in). maiad reaches it because maiad.conf's $daemon_group names _clamav
# as well: maiad is started as root and keeps only the groups named there.
sed -i '/^Example/d' /etc/clamd.conf /etc/freshclam.conf
install -d -o _clamav -g _clamav -m 755 /var/db/clamav
conf_set /etc/clamd.conf LocalSocket /var/db/clamav/clamd.sock
conf_set /etc/clamd.conf LocalSocketGroup _clamav
conf_set /etc/clamd.conf LocalSocketMode 660
conf_set /etc/clamd.conf FixStaleSocket yes
if freshclam --quiet; then
  ok "freshclam fetched the signatures"
else
  warn "freshclam could not fetch the signatures: clamd starts once it has them"
fi
rcctl enable clamd freshclam
# clamd takes a while to load the signatures
rcctl set clamd timeout 300

stage "Setting up the _maia account, maiad and its scripts"
install -d -m 755 /var/lib/maia
groupinfo -e _maia || groupadd _maia
if ! userinfo -e _maia; then
  useradd -g _maia -G _clamav -L daemon -d /var/lib/maia -s /sbin/nologin \
    -c "Maia Mailguard" _maia
fi
usermod -G _clamav _maia
install -d -o _maia -g _maia -m 755 /var/lib/maia /var/lib/maia/db \
  /var/lib/maia/scripts /var/lib/maia/templates /var/log/maia
# what maiad unpacks is scanned there by clamd, in the _clamav group
install -d -o _maia -g _clamav -m 2775 /var/lib/maia/tmp
# maiad is started as root: root's, in a folder only root can change
# (docs/maiad-install-path.txt), with a link at its old Linux place
install -o root -g bin -m 755 linux/maiad /usr/local/sbin/maiad
ln -sfn /usr/local/sbin/maiad /var/lib/maia/maiad
cp -R linux/maia_scripts/. /var/lib/maia/scripts/
cp -R maia_templates/. /var/lib/maia/templates/
chown -R _maia:_maia /var/lib/maia/scripts /var/lib/maia/templates
install -d -o root -g wheel -m 755 /etc/maia
# they hold the database password: root's, readable by _maia
install -o root -g _maia -m 640 maia.conf maiad.conf /etc/maia/
install -o root -g wheel -m 555 openbsd/etc/maiad.rc /etc/rc.d/maiad
rcctl enable maiad
ok "maiad is in /usr/local/sbin, its scripts and templates in /var/lib/maia"

# mysql: the MariaDB client, as root
mysql_root() {
  _root=$(tmpl ROOTPASS)
  if [ -n "$_root" ]; then
    mariadb -u root -p"$_root" "$@"
  else
    mariadb -u root "$@"
  fi
}

if [ "$db_install" = 1 ]; then
  stage "Installing MariaDB and creating the database"
  pkg_add_all mariadb-server || { fail "MariaDB could not be installed"; needs_attention; }
  if [ ! -d /var/mysql/mysql ]; then
    mariadb-install-db >/dev/null || { fail "mariadb-install-db failed"; needs_attention; }
  fi
  # rows as large as the messages maiad keeps (installer-lib.sh)
  db_packet_conf /etc/my.cnf
  rcctl enable mysqld
  rcctl start mysqld
  _n=0
  until mariadb-admin ping >/dev/null 2>&1 || [ "$_n" -ge 60 ]; do
    sleep 1
    _n=$((_n + 1))
  done
  # the account's password with each ' doubled, for SQL
  _pass=$(tmpl MAIAPASS | sed "s/'/''/g")
  if mysql_root <<SQL
CREATE DATABASE IF NOT EXISTS \`$dbname\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$dbuser'@'localhost' IDENTIFIED BY '$_pass';
CREATE USER IF NOT EXISTS '$dbuser'@'%' IDENTIFIED BY '$_pass';
GRANT CREATE, DROP, ALTER, SELECT, INSERT, UPDATE, DELETE ON \`$dbname\`.* TO '$dbuser'@'localhost';
GRANT CREATE, DROP, ALTER, SELECT, INSERT, UPDATE, DELETE ON \`$dbname\`.* TO '$dbuser'@'%';
SQL
  then
    ok "the database $dbname is there, with the account $dbuser"
  else
    fail "the database or its account could not be created"
    needs_attention
  fi
  if [ "$(echo 'SHOW TABLES;' | mysql_root -N "$dbname" | wc -l)" -gt 0 ]; then
    ok "the database has its tables already"
  elif mysql_root "$dbname" <files/maia-mysql-linux.sql; then
    ok "the tables are created"
  else
    fail "the tables could not be created"
    needs_attention
  fi
  db_packet_check mysql_root
fi

stage "Fetching the SpamAssassin rules"
cp files/*.cf /etc/mail/spamassassin/
# sa-update: 0 updated, 1 nothing newer, anything else failed
sa-update
status=$?
if [ "$status" -gt 1 ]; then
  warn "sa-update failed (status $status): SpamAssassin has no rules"
  warn "run sa-update once the problem is solved, then rcctl restart maiad"
fi
/var/lib/maia/scripts/load-sa-rules.pl || warn "load-sa-rules.pl could not load the rules into the database"

stage "Setting up Postfix"
# Postfix 3.11 ("stable"), without a flavour. postfix-enable points the
# mail programs (/etc/mailer.conf) at it; OpenBSD's own smtpd is stopped.
pkg_add -I postfix--%stable
pkg_info -e 'postfix-*' >/dev/null 2>&1 || { fail "Postfix could not be installed"; needs_attention; }
/usr/local/sbin/postfix-enable >/dev/null
rcctl stop smtpd >/dev/null 2>&1
rcctl disable smtpd
# main.cf as it was, before the changes below, as master.cf's is
cp -p /etc/postfix/main.cf "/etc/postfix/main.cf-save-$$"
postconf -e inet_interfaces=all
postconf -e "myhostname=$fqdn"
postconf -e "mydomain=$domain"
postconf -e "content_filter=maia:[127.0.0.1]:10024"
# messages of up to 25 MB, as maiad takes
pf_message_size postconf
# the web interface's mail (PEAR Mail) may come without a Message-ID
postconf -e always_add_missing_headers=yes
[ -n "$relay" ] && postconf -e "relayhost=$relay"
if ! grep -q begin_maia_config /etc/postfix/master.cf; then
  cp -p /etc/postfix/master.cf "/etc/postfix/master.cf-save-$$"
  cat >>/etc/postfix/master.cf <<'MASTER'
#
# begin_maia_config
#
maia    unix    -       -       n       -       2       lmtp
    -o lmtp_data_done_timeout=1200
    -o lmtp_send_xforward_command=yes
#
127.0.0.1:10025 inet n -        n       -       -       smtpd
    -o content_filter=
    -o smtpd_delay_reject=no
    -o smtpd_client_restrictions=permit_mynetworks,reject
    -o smtpd_helo_restrictions=
    -o smtpd_sender_restrictions=
    -o smtpd_recipient_restrictions=permit_mynetworks,reject
    -o smtpd_data_restrictions=reject_unauth_pipelining
    -o smtpd_end_of_data_restrictions=
    -o smtpd_restriction_classes=
    -o mynetworks=127.0.0.0/8
    -o smtpd_error_sleep_time=0
    -o smtpd_soft_error_limit=1001
    -o smtpd_hard_error_limit=1000
    -o smtpd_client_connection_count_limit=0
    -o smtpd_client_connection_rate_limit=0
    -o receive_override_options=no_header_body_checks,no_unknown_recipient_checks,no_milters,no_address_mappings
    -o local_header_rewrite_clients=
    -o smtpd_milters=
    -o local_recipient_maps=
    -o relay_recipient_maps=
#
# end_maia_config
#
MASTER
fi
newaliases
rcctl enable postfix

. ./openbsd/scripts/web-packages.sh
install_web_packages

stage "Setting up the web interface, /var/www/maia"
install -d -o root -g bin -m 755 /var/www/maia
cp -R php/. /var/www/maia/
for t in /var/www/maia/themes/*; do
  [ -d "$t" ] && install -d -o _maia -g www -m 775 "$t/compiled"
done
# it holds the database password: root's, readable by www
install -o root -g www -m 640 config.php /var/www/maia/config.php
install -d -o www -g www -m 775 /var/www/cache
cat >/var/www/maia/.user.ini <<INI
; Maia Mailguard: where PHP finds the PEAR modules and Smarty inside
; php-fpm's chroot, /var/www (openbsd/scripts/web-packages.sh)
include_path = ".:$pear_dir:/maia-php"
INI
if [ ! -f /etc/httpd.conf ]; then
  install -o root -g wheel -m 644 openbsd/etc/httpd.conf /etc/httpd.conf
  ok "/etc/httpd.conf serves the web interface at /maia/"
elif grep -q '"/maia/' /etc/httpd.conf; then
  ok "/etc/httpd.conf serves /maia/ already"
else
  warn "/etc/httpd.conf is there already: add the two /maia/ locations of"
  warn "openbsd/etc/httpd.conf to its server, then rcctl restart httpd"
fi
rcctl enable php83_fpm httpd

stage "Starting the services"
rcctl start clamd || warn "clamd did not start: it needs ClamAV's signatures (freshclam)"
rcctl start freshclam
rcctl restart maiad || fail "maiad did not start: /var/log/maia/maiad.log may say why"
rcctl restart postfix || fail "Postfix did not start"
rcctl restart php83_fpm || fail "php-fpm did not start"
rcctl restart httpd || fail "httpd did not start: httpd -n checks /etc/httpd.conf"

stage "The install is done. What to do next:"
echo "configtest.pl checks what maiad and the scripts need:"
echo "  su -s /bin/sh _maia -c /var/lib/maia/scripts/configtest.pl"
echo
echo "and admin/configtest.php what the web interface needs:"
echo "  http://$fqdn/maia/admin/configtest.php"
echo
echo "Then set up the web interface by visiting"
echo "  http://$fqdn/maia/internal-init.php"
echo "and register its first administrator at"
echo "  http://$fqdn/maia/login.php?super=register"
echo
echo "Cron jobs keep the quarantine and the statistics up to date: see"
echo "docs/cronjob.txt (on OpenBSD, crontab -u _maia -e)."
