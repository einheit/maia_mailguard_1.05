#!/bin/sh
#
# FreeBSD 15 installer
#

OS=`uname | tr '[A-Z]' '[a-z]'`

# What every installer shares: the unattended mode (see
# docs/freebsd-unattended-install.txt), and the messages and their colours.
if [ ! -f "${OS}/scripts/installer-lib.sh" ]; then
  echo "Run this installer from the top of the Maia source tree." >&2
  exit 1
fi
. "./${OS}/scripts/installer-lib.sh"

DBG=0

stage "Maia Mailguard: the installer for FreeBSD 15"

# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed

echo "This install script is for FreeBSD 15 and a mysql DB"
echo "if using postgresql or other DB, you'll need to manually"
echo "edit the maia/maiad config files & the php config file"
echo

# set path for the install
PATH=`pwd`/${OS}/scripts:$PATH
export PATH

# get the info, write params to a file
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
pkg update
pkg install -y git
pkg install -y postfix
pkg install -y wget

# find out what we need to change
if [ $DBG != "0" ]; then
  echo "processing changes..."
  read -p "continue? " junk
fi

process-changes.sh

if [ $DBG != "0" ]; then
  echo "checkpoint 1"
  read junk
fi

# the Perl modules, SpamAssassin, maiad's helper programs and ClamAV
. "./${OS}/scripts/scanner-packages.sh"
install_scanner_packages
# a database on another server: do its details reach it? (installer-lib.sh)
db_reachable


stage "Setting up the vscan account, maiad and its scripts"
# create vscan account 
pw user add vscan -c "Scanning Virus Account" -d /var/maiad -m -s /bin/sh

if [ $DBG != 0 ]; then
  echo "checkpoint 2"
  read junk
fi

mkdir -p /var/log/maia
chown -R vscan:vscan /var/log/maia

mkdir -p /var/maiad/tmp
mkdir -p /var/maiad/db
mkdir -p /usr/local/share/maia-mailguard/scripts
mkdir -p /usr/local/etc/maia-mailguard/templates

cp -r ${OS}/maia_scripts/* /usr/local/share/maia-mailguard/scripts/
cp -r maia_templates/* /usr/local/etc/maia-mailguard/templates
ln -s /usr/local/etc/maia-mailguard/templates  /usr/local/share/maia-mailguard/
cp ${OS}/sbin/maiad /usr/local/sbin

chown -R root:wheel /usr/local/share/maia-mailguard/
chown -R root:wheel /usr/local/etc/maia-mailguard/
chown root:wheel /usr/local/sbin/maiad

chmod 2775 /var/maiad/tmp
chown -R vscan:vscan /var/maiad
# what maiad unpacks is scanned there by clamd, in ClamAV's group: FreeBSD
# gives maiad's folders in it the clamav group, and maiad makes them
# readable by their group
chown vscan:clamav /var/maiad/tmp

mkdir -p /usr/local/etc/maia-mailguard/
# they hold the database password: root's, readable by the vscan account
install -o root -g vscan -m 640 maia.conf maiad.conf /usr/local/etc/maia-mailguard/
cp ${OS}/etc/maiad.rc /usr/local/etc/rc.d/maiad

# install mysql server if called for -
DBINST=`grep DB_INSTALL installer.tmpl | wc -l`
DB_INST=`expr $DBINST`

### work needed ###
# install mysql server if called for -
if [ $DB_INST -eq 1 ]; then
  stage "Creating the maia database"
  pkg install -y mysql84-server
  echo 'mysql_enable="YES"' >> /etc/rc.conf
  service mysql-server start
  sleep 30
  mysqladmin create maia
  maia-grants.sh
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem granting maia privileges - db needs attention"
    needs_attention
  fi
  mysql maia < files/maia-mysql-freebsd.sql
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem importing maia schema - db needs attention"
    needs_attention
  fi
  # (MySQL 8's own max_allowed_packet, 64 MB, leaves room for the 25 MB
  # messages maiad keeps: nothing to set)
  db_packet_check mysql
fi

ok "stage 1 complete"

#
# the database should be working at this point.
#

cp files/*.cf /usr/local/etc/mail/spamassassin/

# FreeBSD's spamassassin package comes without rules. Until sa-update has
# fetched them SpamAssassin scores every message 0, and no spam is found.
stage "Fetching the SpamAssassin rules"
sa-update
status=$?
if [ $status -gt 1 ]; then
  warn "sa-update failed (status $status): SpamAssassin has no rules"
  warn "run sa-update once the problem is solved, then restart maiad"
fi

/usr/local/share/maia-mailguard/scripts/load-sa-rules.pl

stage "Installing the web server and the web interface"
#
# install the web stuff
#
pkg install -y apache24

mkdir -p /usr/local/www/maia-mailguard
cp -r php/* /usr/local/www/maia-mailguard

. "./${OS}/scripts/web-packages.sh"
install_web_packages

stage "Preparing the web interface's folders"

# temp bug workaround
for i in /usr/local/www/maia-mailguard/themes/*
do
 mkdir -p ${i}/compiled
done

chmod 775 /usr/local/www/maia-mailguard/themes/*/compiled
chown -R vscan:www /usr/local/www/maia-mailguard/themes/*/compiled
# it holds the database password: root's, readable by PHP-FPM (www)
install -o root -g www -m 640 config.php /usr/local/www/maia-mailguard/config.php
mkdir -p /var/www/cache
chmod 775 /var/www/cache
chown www:www /var/www/cache
ln -s /var/www/cache /usr/local/www/maia-mailguard/cache

#
# configure apache for maia
#

# point to the maia mailguard directory
ln -s /usr/local/www/maia-mailguard /usr/local/www/apache24/data/

# PHP through php-fpm, with the proxy modules it needs, and index.php as
# the index page of Maia's folder: in Includes/, which httpd.conf reads, so
# httpd.conf is not changed
cp ${OS}/etc/php.conf /usr/local/etc/apache24/Includes

# PHP's settings: a php.ini that is there already is kept
if [ -f /usr/local/etc/php.ini ]; then
  echo "keeping the /usr/local/etc/php.ini that is there"
else
  cp -a /usr/local/etc/php.ini-production /usr/local/etc/php.ini
fi


# enable the maia related services in /etc/rc.conf
#

echo "Enabling automatic startup of maia services..."

TGT=/etc/rc.conf
cp -a $TGT ${TGT}-save-$$

ITEMS="apache24_enable
php_fpm_enable
maiad_enable
clamav_clamd_enable
clamav_freshclam_enable
mysql_enable
postfix_enable"

for item in $ITEMS
do
    grep $item $TGT || echo "$item=yes" >> $TGT
done

stage "Setting up Postfix"
# call postfix setup script
postfix-setup.sh

# make sure postfix is set up for maia
has_pf_cfg=`grep "maia_config" /usr/local/etc/postfix/master.cf | wc -l`
if [ $has_pf_cfg == '0' ]; then
    cp -a /usr/local/etc/postfix/master.cf /usr/local/etc/postfix/master.cf-save-$$
    echo "#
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
" >> /usr/local/etc/postfix/master.cf
fi

stage "Starting the services"
for i in apache24 php_fpm postfix maiad clamav_clamd clamav_freshclam mysql
do
    present=`grep $i /etc/rc.conf | grep yes`
    count=`echo $present| wc -l`
    if [ $count -eq 1 ]; then
        service $i restart
    fi
done

ok "stage 2 complete"


host=`grep HOST installer.tmpl | awk -F\= '{ print $2 }'`

stage "The install is done. What to do next:"

echo    "any other site specific MTA configuration can be applied now - "
echo
echo
echo    "at this point, a good sanity check would be to run"
echo    " /usr/local/share/maia-mailguard/scripts/configtest.pl"
echo
echo    "You may need to edit firewall rules to allow http access"
echo
echo    "If configtest.pl passes, make sure the http service has been"
echo	"started, and then check the maia mailguard configuration at"
echo    " http://$host/maia-mailguard/admin/configtest.php"
echo
echo    "if everything passes, and you have just created a new maia"
echo	"mailguard database, create the initial maia user"
echo    "by visiting http://$host/maia-mailguard/internal-init.php"
echo
echo    "maia will send your login credentials to the email addess you"
echo    "supplied in the internal-init form. Use those credentials to"
echo    "log into the url below (note the "super=register" arg)"
echo    " http://${host}/maia-mailguard/login.php?super=register"
echo
echo    "You will also need to set up cron jobs to maintain your system"
echo    "See docs/cronjob.txt for more info"
echo

