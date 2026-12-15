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

# The packages it installs: linux/packages/debian-13-web-only.sh, which the upgrade
# reads too (see docs/upgrade.txt)
. "./${OS}/packages/debian-13-web-only.sh"

stage "Maia Mailguard: the installer for Debian 13, web interface only"

# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed

echo "This installer is for Debian 13 Trixie web portal"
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
stage "Installing packages"
apt install -y make gcc patch
apt install -y curl wget telnet
#
apt install -y file

stage "Setting up Postfix"
# call postfix setup script
systemctl enable postfix
systemctl start postfix
postfix-setup.sh
systemctl restart postfix


stage "Installing the web server and the web interface"
#
# web interface
#

apt install -y apache2 apache2-utils 
mkdir -p /var/www/html/maia
cp -r php/* /var/www/html/maia

install_web_packages

stage "Preparing the web interface's folders"

# temp bug workaround
for i in /var/www/html/maia/themes/*
do
 mkdir -p ${i}/compiled
done

chmod 775 /var/www/html/maia/themes/*/compiled
chown www-data:www-data /var/www/html/maia/themes/*/compiled
# it holds the database password: root's, readable by the web server's PHP
install -o root -g www-data -m 640 config.php /var/www/html/maia/config.php
mkdir /var/www/cache
chown -R www-data.www-data /var/www/cache
chmod 775 /var/www/cache

stage "Restarting the web server"
apachectl restart

host=`grep HOST installer.tmpl | awk -F\= '{ print $2 }'`

stage "The install is done. What to do next:"

echo    "Now would be a good time to verify the web dependencies at"
echo    " http://$host/maia/admin/configtest.php"
echo

