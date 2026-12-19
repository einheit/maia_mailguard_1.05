#!/usr/bin/env bash
#
# arch installer
#

OS=`uname | tr '[A-Z]' '[a-z]'`

# What every installer shares: the unattended mode (see
# docs/linux-unattended-install.txt), and the messages and their colours.
if [ ! -f "${OS}/scripts/installer-lib.sh" ]; then
  echo "Run this installer from the top of the Maia source tree." >&2
  exit 1
fi
. "./${OS}/scripts/installer-lib.sh"

# The packages it installs: linux/packages/arch.sh, which the upgrade
# reads too (see docs/upgrade.txt)
. "./${OS}/packages/arch.sh"

stage "Maia Mailguard: the installer for Arch Linux"

# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed

echo "This install script is for arch Linux and mysql DB"
echo "if using postgresql or other DB, you need to manually"
echo "edit configs in /etc/maia/ and ~www/maia/config.php"
echo 
echo "This script installs and configures the postfix MTA"
echo "If you wish to use something other than postfix,"
echo "you will need to install and set up that MTA after"
echo "the completion of this script, or install manually"
echo 
ask "<ENTER> to continue or CTRL-C to stop..."
pause
echo 

# set path for the install - 
# Arch puts the programs of Perl packages (cpanm, sa-update) in
# /usr/bin/vendor_perl and the like, which only a login shell has in its PATH.
PATH=`pwd`/${OS}/scripts:$PATH:/usr/bin/site_perl:/usr/bin/vendor_perl:/usr/bin/core_perl
export PATH

# get the info, write parames to a file
get-info.sh || exit 1

echo "If there are no errors, this script will run to completion."
echo
echo "Note that the install could take a good while, dependng on"
echo "available computing power and network bandwidth."
echo
echo "Feel free to take a break!"
echo
ask "proceed? <ENTER> to continue or CTRL-C to stop..."
pause

stage "Installing the base packages"
# install stage 1 packages

# upodate
pacman -Syu --noconfirm

# set locale for apt 
pacman -S --noconfirm glibc-locales
cp ${OS}/extras/locale.gen /etc
locale-gen

# basic requirements 
pacman -S --noconfirm git perl postfix make gcc patch curl wget file vi less

# find out what we need to change
process-changes.sh

#
install_scanner_packages
# a database on another server: do its details reach it? (installer-lib.sh)
db_reachable


stage "Installing ClamAV"
#
# clamav - installed before the maia directories are set up, so that the
# clamav group exists when the temp directory is handed to it below
#
pacman -S --noconfirm clamav
# clamd listens where maiad looks for it (maiad.conf), as on Debian; Arch's
# clamd.conf has no socket set.
sed -i -e '/^#\{0,1\}LocalSocket /d' -e '/^#\{0,1\}LocalSocketGroup /d' \
       -e '/^#\{0,1\}LocalSocketMode /d' -e '/^#\{0,1\}FixStaleSocket /d' /etc/clamav/clamd.conf
cat >> /etc/clamav/clamd.conf <<CLAMD
LocalSocket /run/clamav/clamd.ctl
LocalSocketGroup clamav
LocalSocketMode 666
FixStaleSocket yes
CLAMD
freshclam

stage "Setting up the maia account, maiad and its scripts"
#
# add maia user and chown all its files/dirs
#
useradd -d /var/lib/maia maia
mkdir -p /var/lib/maia
chmod 755 /var/lib/maia
chown -R maia:maia /var/lib/maia

# create and chown dirs
mkdir -p /var/log/maia
chown -R maia:maia /var/log/maia

mkdir -p  /var/lib/maia/tmp
mkdir -p  /var/lib/maia/db
mkdir -p  /var/lib/maia/scripts
mkdir -p  /var/lib/maia/templates
# maiad is installed owned by root, outside the maia user's home directory.
# The link keeps the path it used to have working.
mkdir -p /usr/local/sbin
install -o root -g root -m 755 ${OS}/maiad /usr/local/sbin/maiad
ln -sfn /usr/local/sbin/maiad /var/lib/maia/maiad
cp -r ${OS}/maia_scripts/* /var/lib/maia/scripts/
cp -r maia_templates/* /var/lib/maia/templates/

chown -R maia:maia /var/lib/maia
chown -R maia:clamav /var/lib/maia/tmp
chmod 2775 /var/lib/maia/tmp

# Arch keeps sa-learn in /usr/bin/vendor_perl, not in /usr/bin, where
# maia.conf's $sa_learn has it (maiadbtool.pl --expire-bayes runs it)
if sa_learn=`command -v sa-learn`; then
  sed -i "s|^\\\$sa_learn = .*|\\\$sa_learn = '$sa_learn';|" maia.conf
else
  warn "sa-learn not found: set \$sa_learn in /etc/maia/maia.conf to where it is"
fi

mkdir -p /etc/maia
# they hold the database password: root's, readable by the maia account
install -o root -g maia -m 640 maia.conf maiad.conf /etc/maia/

stage "Installing maiad's helper programs"
# maiad helpers
pacman -S  --noconfirm arj unarj cabextract lzop pax lhasa rpmextract unrar
# 7-Zip: maiad unpacks 7z, xz, lzma, zst and ISO files with it ($sevenzip)
pacman -S  --noconfirm 7zip || warn "7-Zip not found"

# a handy tool for a quick check
cp -a ${OS}/extras/check-maia-ports.sh /usr/local/bin/

# configtest.pl should work now unless installing a local DB server


stage "Installing the web server and the web interface"
#
# web interface
#

pacman -S --noconfirm apache
mkdir -p /var/www/html/maia
cp -r php/* /var/www/html/maia

# enable services
cp ${OS}/extras/maiad.service /etc/systemd/system
systemctl enable maiad

DBINST=`grep DB_INSTALL installer.tmpl | wc -l`
DB_INST=`expr $DBINST`

# install mysql server if called for -
if [ $DB_INST -eq 1 ]; then
  stage "Creating the maia database"
  # mariadb, not mariadb-lts: the Perl DBD packages need mariadb-libs, which
  # mariadb-lts's libraries conflict with
  # mariadb-install-db makes anonymous accounts, which MariaDB prefers to
  # maia's own when maia connects from localhost; they are dropped.
  # max_allowed_packet: rows as large as the messages maiad keeps
  # (installer-lib.sh)
  pacman -S --noconfirm mariadb && \
  sleep 1 && \
  mariadb-install-db --user=mysql --basedir=/usr --datadir=/var/lib/mysql --skip-test-db && \
  sleep 1 && \
  db_packet_conf /etc/my.cnf.d/maia.cnf && \
  systemctl enable --now mariadb && \
  sleep 1 && \
  mariadb -N -e "SELECT CONCAT('DROP USER ''''@''', Host, ''';') FROM mysql.user WHERE User = ''" | mariadb && \
  sleep 1 && \
  mariadb-admin create maia && \
  sleep 1 && \
  maia-grants.sh
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem granting maia privileges - you will need to set up the DB"
    needs_attention
  fi
  mysql maia < files/maia-mysql-linux.sql
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem importing maia schema - you will need to set up the DB"
    needs_attention
  fi
  db_packet_check mysql
fi

ok "stage 1 complete"

#
# the database should be working at this point.
#

# Arch's spamassassin package comes without rules, as FreeBSD's does. Until
# sa-update has fetched them SpamAssassin scores every message 0, and no
# spam is found.
stage "Fetching the SpamAssassin rules"
sa-update
status=$?
if [ $status -gt 1 ]; then
  warn "sa-update failed (status $status): SpamAssassin has no rules"
  warn "run sa-update once the problem is solved, then restart maiad"
fi

stage "Starting ClamAV and maiad"
# set up and start clamd
systemctl enable --now clamav-daemon
systemctl enable --now clamav-freshclam

# start maiad 
systemctl start maiad

# load the spamassassin rulesets -
#
cp files/*.cf /etc/mail/spamassassin/
# /var/lib/maia/scripts/load-sa-rules.pl
# maiad does not use spamd, it replaces spamd
systemctl disable --now spamassassin

install_web_packages

stage "Preparing the web interface's folders"

# temp bug workaround
for i in /var/www/html/maia/themes/*
do
 mkdir -p ${i}/compiled
done

chmod 775 /var/www/html/maia/themes/*/compiled
chown http:http /var/www/html/maia/themes/*/compiled
# the Smarty 3 that install_web_packages put in /usr/share/php/Smarty
arch-fix-smarty-path.sh config.php || exit 1
# it holds the database password: root's, readable by the web server's PHP
install -o root -g http -m 640 config.php /var/www/html/maia/config.php
mkdir /var/www/cache
chown http:http /var/www/cache
chmod 775 /var/www/cache

ln -s /var/www/html/maia /srv/http

# Apache: PHP through php-fpm, and index.php as the index page of Maia's
# folder, in a file of their own; httpd.conf is not changed. Arch's
# httpd.conf reads conf/conf.d/*.conf.
mkdir -p /etc/httpd/conf/conf.d
grep -q '^[[:space:]]*IncludeOptional[[:space:]]*conf/conf\.d/\*\.conf' /etc/httpd/conf/httpd.conf ||
  echo 'IncludeOptional conf/conf.d/*.conf' >>/etc/httpd/conf/httpd.conf
cp files/php.conf-fpm /etc/httpd/conf/conf.d/php.conf

# PHP: the extensions and settings the web interface needs, in a file of
# their own; php.ini is not changed. An extension PHP loads already, or
# that is not there, is left out (admin/configtest.php names any missing).
ext_dir=`php -r 'echo ini_get("extension_dir");'`
loaded=`php -m`
{
  echo "; Maia Mailguard's web interface: the PHP extensions and settings it"
  echo "; needs. Written by installers/arch.sh; php.ini is not changed."
  for e in bcmath gd gettext iconv ldap mysqli pdo_mysql pdo_pgsql pgsql mcrypt; do
    echo "$loaded" | grep -qix "$e" && continue
    [ -f "$ext_dir/$e.so" ] && echo "extension=$e"
  done
  echo 'short_open_tag = On'
  echo 'include_path = ".:/usr/lib/php:/usr/lib/php/pear"'
  echo 'mbstring.detect_order = auto'
} >/etc/php/conf.d/maia.ini

stage "Restarting the web server"
killall httpd
systemctl enable --now httpd
systemctl enable --now php-fpm


ok "stage 2 complete"

stage "Setting up Postfix"
# call postfix setup script
# Arch's postfix package does not build the aliases database, and without
# it Postfix refuses every local recipient with "Temporary lookup failure"
newaliases
systemctl enable postfix
systemctl start postfix
postfix-setup.sh
systemctl restart postfix

host=`grep HOST installer.tmpl | awk -F\= '{ print $2 }'`

stage "The install is done. What to do next:"

echo	"any other site specific MTA configuration can be applied now - "
echo
echo
echo    "at this point, a good sanity check would be to run"
echo    " su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl"
echo
echo    "You may now need to edit firewall to allow http access"
echo
echo    "If configtest.pl passes, check the web configuration at"
echo    " http://$host/maia/admin/configtest.php"
echo
echo    "if everything passes, and you are creating a database for the"
echo    "first time, i.e. no existing database, create the initial maia user"
echo    "by visiting http://$host/maia/internal-init.php"
echo
echo    "maia will send your login credentials to the email addess you"
echo    "supplied in the internal-init form. Use those credentials to"
echo    "log into the url below (note the super=register arg)"
echo    " http://${host}/maia/login.php?super=register"
echo
echo	"There have been reports of the admin having to log in with"
echo 	"super=register more than once before the admin option appears"
echo	"in their welcome page"
echo
echo	"You can achieve the same thing by setting the user_level to S in" 
echo	"the maia_users table for the admin user"
echo
echo    "You will also need to set up cron jobs to maintain your system"
echo    "See docs/cronjob.txt for more info"
echo

