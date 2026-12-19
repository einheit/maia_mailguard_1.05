#!/usr/bin/env bash
#
# debian 13 installer
#

OS=`uname | tr '[A-Z]' '[a-z]'`

# What every installer shares: the unattended mode (see
# docs/linux-unattended-install.txt), and the messages and their colours.
if [ ! -f "${OS}/scripts/installer-lib.sh" ]; then
  echo "Run this installer from the top of the Maia source tree." >&2
  exit 1
fi
. "./${OS}/scripts/installer-lib.sh"

# The packages it installs: linux/packages/debian-13.sh, which the upgrade
# reads too (see docs/upgrade.txt)
. "./${OS}/packages/debian-13.sh"

stage "Maia Mailguard: the installer for Debian 13"

# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed

echo "This install script is for Debian 13 Trixie using mysql"
echo "if using postgresql or other DB, you'll need to manually"
echo "edit configs in /etc/maia/ and ~www/maia/config.php"
echo 
echo "Be sure the system is up to date before running this script!"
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
PATH=`pwd`/${OS}/scripts:$PATH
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

# suppress dialog boxes for package installs
export DEBIAN_FRONTEND=noninteractive

# basic sanity check -
apt update

# set locale for apt 
apt install -y locales
cp ${OS}/extras/locale.gen /etc
/usr/sbin/locale-gen

# make sure git is installed for fixes
apt install -y git

# make sure perl is installed 
apt -y install perl

# make sure we have postfix
apt remove --purge exim4  exim4-base  exim4-config exim4-daemon-light
apt install -y postfix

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
apt install -y clamav 
apt install -y clamav-daemon
apt install -y clamav-freshclam

# Where AppArmor confines clamd (the default on Debian and Ubuntu), its profile
# lets it read amavisd-new's temp directory but not maia's: allow that one too.
if [ -f /etc/apparmor.d/usr.sbin.clamd ] && [ -d /etc/apparmor.d/local ]; then
  if ! grep -q -F '/var/lib/maia/tmp/' /etc/apparmor.d/local/usr.sbin.clamd 2>/dev/null; then
    printf '%s\n' '# maia mailguard: let clamd read the mail maiad asks it to scan' \
                  '/var/lib/maia/tmp/ r,' \
                  '/var/lib/maia/tmp/** r,' >> /etc/apparmor.d/local/usr.sbin.clamd
  fi
  if command -v apparmor_parser >/dev/null 2>&1; then
    apparmor_parser -r /etc/apparmor.d/usr.sbin.clamd || warn "could not reload the clamd AppArmor profile"
  fi
fi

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

mkdir -p /etc/maia
# they hold the database password: root's, readable by the maia account
install -o root -g maia -m 640 maia.conf maiad.conf /etc/maia/

stage "Installing maiad's helper programs"
# maiad helpers
apt install -y arc arj cabextract
apt install -y lzop pax lhasa rpm2cpio
apt install -y unrar || apt install -y unrar-free || warn "unrar not found"
# 7-Zip: maiad unpacks 7z, xz, lzma, zst and ISO files with it ($sevenzip)
apt install -y 7zip || apt install -y p7zip-full || warn "7-Zip not found"

# a handy tool for a quick check
cp -a ${OS}/extras/check-maia-ports.sh /usr/local/bin/

# configtest.pl should work now unless installing a local DB server


stage "Installing the web server and the web interface"
#
# web interface
#

apt install -y apache2 apache2-utils 
mkdir -p /var/www/html/maia
cp -r php/* /var/www/html/maia

# enable services
cp ${OS}/extras/maiad.service /etc/systemd/system
systemctl enable maiad

DBINST=`grep DB_INSTALL installer.tmpl | wc -l`
DB_INST=`expr $DBINST`

# install mysql server if called for -
if [ $DB_INST -eq 1 ]; then
  echo "creating maia database..."
  # suppress dialog boxes during mysql install -
  # max_allowed_packet: rows as large as the messages maiad keeps
  # (installer-lib.sh)
  apt install -q -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"  \
  mariadb-server && \
  sleep 1 && \
  db_packet_conf /etc/mysql/mariadb.conf.d/90-maia.cnf && \
  systemctl restart mysql && \
  sleep 1 && \
  mysqladmin create maia && \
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
systemctl disable --now spamd

install_web_packages

stage "Preparing the web interface's folders"

# temp bug workaround
for i in /var/www/html/maia/themes/*
do
 mkdir -p ${i}/compiled
done

chmod 775 /var/www/html/maia/themes/*/compiled
chown maia:www-data /var/www/html/maia/themes/*/compiled
# it holds the database password: root's, readable by the web server's PHP
install -o root -g www-data -m 640 config.php /var/www/html/maia/config.php
mkdir /var/www/cache
chown www-data:maia /var/www/cache
chmod 775 /var/www/cache

stage "Restarting the web server"
apachectl restart

ok "stage 2 complete"

stage "Setting up Postfix"
# call postfix setup script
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
echo    "log into the url below (note the "super=register" arg)"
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

