#!/usr/bin/env bash
#
# rocky 10 installer
#

OS=`uname | tr '[A-Z]' '[a-z]'`

# What every installer shares: the unattended mode (see
# docs/linux-unattended-install.txt), and the messages and their colours.
if [ ! -f "${OS}/scripts/installer-lib.sh" ]; then
  echo "Run this installer from the top of the Maia source tree." >&2
  exit 1
fi
. "./${OS}/scripts/installer-lib.sh"

stage "Maia Mailguard: the installer for Rocky Linux 10"

# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed

echo "This script is written for rocky 10 using a mysql DB" 
echo "If using postgresql or other DB, you'll need to manually"
echo "edit configs in /etc/maia/ and ~www/maia/config.php"
echo 
echo "Be sure the system is up to date before running this script!"
echo 
echo "This script installs and configures the postfix MTA"
echo "If you wish to use something other than postfix,"
echo "you will need to install and set up that MTA after"
echo "the completion of this script, or install manually"
echo
echo "Note that selinux will be set to permissive mode."
echo
echo "For full functionality, an appropriate selinux policy"
echo "needs to be installed for maia in selinux enforcing mode"
echo 
ask "<ENTER> to continue or CTRL-C to stop..."
pause
echo 

# set path for the install - 
PATH=`pwd`/${OS}/scripts:$PATH
export PATH

# set selinux to warn mode
setenforce 0

stage "Installing the base packages"
# EPEL and CRB hold packages Maia needs, ClamAV, 7-Zip, SpamAssassin and
# several Perl modules among them; a fresh Rocky Linux has neither enabled
yum install -y epel-release dnf-plugins-core
dnf config-manager --set-enabled crb

# basic dependencies - 
# (--allowerasing: a minimal install has curl-minimal, which curl replaces)
yum install -y --allowerasing curl wget make gcc sudo net-tools less which rsync rsyslog git

# get the info, write params to file
get-info.sh || exit 1

echo "If there are no errors, this script will run to completion."
echo
echo "Note that the install could take a good while, dependng on"
echo "available computing power and network bandwidth."
echo
echo "Feel free to take a break!"
ask "proceed? <ENTER> to continue or CTRL-C to stop..."
pause

stage "Installing Perl and Postfix"
# looks like we need to make sure perl and postfix are installed first
yum install -y perl
yum install -y postfix
systemctl enable postfix
systemctl restart postfix

# apply changes to config files
process-changes.sh

# set up conditions for maia to operate
yum install -y firewalld
systemctl enable firewalld
firewall-cmd --permanent --add-service smtp
firewall-cmd --permanent --add-service smtps
firewall-cmd --permanent --add-service http
firewall-cmd --reload

# continue with install
yum install -y telnet
yum install -y file
yum install -y tar
yum install -y perl-DBI 
yum install -y spamassassin
yum install -y perl-Archive-Zip
yum install -y perl-BerkeleyDB
yum install -y perl-Convert-UUlib
yum install -y perl-DBD-MySQL perl-DBD-Pg
yum install -y perl-Net-Server
yum install -y perl-Net-DNS-Nameserver
yum install -y perl-Text-CSV
yum install -y perl-Net-CIDR-Lite
yum install -y perl-LDAP
yum install -y perl-Unix-Syslog
yum install -y perl-Razor-Agent
#yum install -y perl-Template-Toolkit
yum install -y perl-CPAN 
yum install -y perl-Geo-IP
#yum install -y perl-forks
#yum install -y perl-Data-UUID
#yum install -y perl-Convert-TNEF
#yum install -y perl-Digest-SHA1

# needed for cpanm
yum install -y perl-LWP-Protocol-https

stage "Installing Perl modules from CPAN"
#
# non-interactive cpan installs
#
yum install -y perl-App-cpanminus

cpanm Convert::TNEF
cpanm Convert::UUlib
cpanm Data::UUID
cpanm Digest::SHA1
cpanm forks
cpanm Geo-IP
cpanm IO::Socket::INET6
cpanm IO::Stringy
cpanm IP::Country::Fast
cpanm MIME::Parser
cpanm Template
cpanm Crypt::Blowfish


# maia antivirus 
stage "Installing ClamAV"
yum install -y clamav 
yum install -y clamav-update 
yum install -y clamav-data 
yum install -y clamav-server

cp -a /etc/clamd.d/scan.conf /etc/clamd.d/scan.conf-`date +%F`
cp ${OS}/extras/scan.conf-rhel-10 /etc/clamd.d/scan.conf
# scan.conf puts clamd's socket in /run/clamav, which nothing else makes;
# /run is emptied at every boot, so systemd makes it each time
echo 'd /run/clamav 0755 clamscan virusgroup -' > /etc/tmpfiles.d/clamd-maia.conf
systemd-tmpfiles --create /etc/tmpfiles.d/clamd-maia.conf

yum install -y httpd httpd-tools
systemctl enable httpd

stage "Setting up the maia account, maiad and its scripts"
#
# add maia user and chown/chmod its files/dirs
#
useradd -d /var/lib/maia maia
mkdir -p /var/lib/maia
chmod 755 /var/lib/maia

# create and chown dirs
mkdir -p /var/log/maia
chown -R maia:maia /var/log/maia

mkdir -p /var/log/clamav
chmod 775 /var/lib/clamav/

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
chown -R maia:maia /var/lib/maia/db
chown -R maia:virusgroup /var/lib/maia/tmp
chmod 2775 /var/lib/maia/tmp

mkdir -p /etc/maia
cp maia.conf maiad.conf /etc/maia/
cp ${OS}/extras/maiad.service /etc/systemd/system/

# 7-Zip: maiad unpacks 7z, xz, lzma, zst and ISO files with it ($sevenzip)
yum install -y 7zip || warn "7-Zip not found"

stage "Installing maiad's helper programs"
# maiad helpers
#yum install -y arc
yum install -y arj cabextract cpio lzop

# a handy tool for a quick check
cp -a ${OS}/extras/check-maia-ports.sh /usr/local/bin/

# configtest.pl should work now unless installing a local DB server

stage "Installing the web server and the web interface"
#
# web interface
#
mkdir -p /var/www/html/maia
cp -r php/* /var/www/html/maia

# enable services
systemctl enable maiad.service
systemctl enable clamd@scan.service
systemctl enable clamav-freshclam.service

# install mysql client to begin with - 
yum install -y mariadb 

DBINST=`grep DB_INSTALL installer.tmpl | wc -l`
DB_INST=`expr $DBINST`

# install mysql server if called for - 
if [ $DB_INST -eq 1 ]; then
  echo "creating maia database..."
  yum install -y mariadb-server
  systemctl enable mariadb.service
  systemctl start mariadb.service
  mysqladmin create maia
  maia-grants.sh
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem granting maia privileges - db needs attention"
    needs_attention
  fi
  mysql maia < files/maia-mysql-linux.sql 
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem importing maia schema - db needs attention"
    needs_attention
  fi
fi

ok "stage 1 complete"

#
# the database should be working at this point.
#
# start maiad 
systemctl start maiad.service
# run freshclam
echo "running freshclam..."
freshclam
stage "Starting ClamAV and maiad"
# start clamd
systemctl start clamd@scan.service

# load the spamassassin rulesets -
#
cp files/*.cf /etc/mail/spamassassin/
# /var/lib/maia/scripts/load-sa-rules.pl

stage "Installing the PHP modules"
yum install -y php
yum install -y php-pdo
yum install -y php-gd
yum install -y php-process
yum install -y php-xml
yum install -y php-mbstring
yum install -y php-mysqlnd
yum install -y php-pgsql
yum install -y php-bcmath
yum install -y php-devel
yum install -y php-pear
# yum install -y php-Smarty
# smarty missing from rocky 10; fall back to manual install
tar -C /tmp -xzvf files/smarty-3.1.34.tar.gz
mv /tmp/smarty-3.1.34/libs /usr/share/php/Smarty

stage "Installing the PEAR modules"

pear channel-update pear.php.net

pear install Auth_SASL
pear install Log-1.13.3
pear install Mail_Mime
pear install Mail_mimeDecode
pear install Net_Socket
pear install Net_SMTP
pear install Pager
#pear install Image_Color
#pear install Image_Canvas-0.3.5
#pear install Image_Graph-0.8.0
pear install Net_POP3
pear install Net_IMAP
pear install Numbers_Roman
pear install Numbers_Words-0.18.2
pear list

# install html purifier separately -
tar -C /var -xvf files/htmlpurifier-4.18.0.tar.gz
ln -s /var/htmlpurifier-4.18.0 /var/htmlpurifier

### checkpoint 3

stage "Preparing the web interface's folders"

# temp bug workaround
for i in /var/www/html/maia/themes/*
do
 mkdir -p ${i}/compiled
done

chmod 775 /var/www/html/maia/themes/*/compiled
chown apache:maia /var/www/html/maia/themes/*/compiled
cp config.php /var/www/html/maia/
mkdir /var/www/cache
chown apache:maia /var/www/cache
chmod 775 /var/www/cache

stage "Restarting the web server"
systemctl restart httpd

# fix up Mail_mimeDecode
stage "Fixing up Mail_mimeDecode"
${OS}/scripts/fixup-Mail_mimeDecode.sh /usr/share/pear/Mail
supply-mcrypt.sh /usr/share/pear

ok "stage 2 complete"

stage "Setting up Postfix"
# call postfix setup script
postfix-setup.sh
systemctl restart postfix

host=`grep HOST installer.tmpl | awk -F\= '{ print $2 }'`

stage "The install is done. What to do next:"

echo	"any other site specific MTA configuration can be applied now - "
echo

echo 
echo 	"at this point, a good sanity check would be to run"
echo	" su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl" 
echo 
echo	"You may now need to edit firewall to allow http access"
echo	"and set selinux to permissive to allow maia to operate"
echo	"Until appropriate selinux policies can be developed"
echo
echo	"If configtest.pl passes, check the web configuration at"
echo	" http://$host/maia/admin/configtest.php"
echo
echo	"if everything passes, and you are creating a database for the"
echo	"first time, (no existing database) create the initial maia user" 
echo	"by visiting http://$host/maia/internal-init.php"
echo
echo	"maia will send your login credentials to the email addess you"
echo	"supplied in the internal-init form. Use those credentials to"
echo	"log into the url below (note the "super=register" arg)"
echo	" http://${host}/maia/login.php?super=register"
echo
echo	"You will also need to set up cron jobs to maintain your system"
echo	"See docs/cronjob.txt for more info"
echo
echo    "Note that if selinux is enabled, you may need to remediate a"
echo    "number of selinux violations preventing maia components from running."
echo    "The script "fix-selinux-errors.pl" can be run repeatedly until"
echo    "all violations have been remediated."

