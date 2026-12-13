#!/usr/bin/env bash 

mydbpass=""
needsmarthost=0
localdb=0

# Unattended install: with MAIA_INSTALL_UNATTENDED=1 nothing is asked, and
# the parameters are taken from an installer.tmpl that is already there
# (see docs/linux-unattended-install.txt).
if [ "${MAIA_INSTALL_UNATTENDED:-0}" = "1" ]; then
  if [ ! -s installer.tmpl ]; then
    echo "MAIA_INSTALL_UNATTENDED=1 needs the parameters in installer.tmpl," >&2
    echo "in the directory the installer is run from; see" >&2
    echo "docs/linux-unattended-install.txt" >&2
    exit 1
  fi
  for param in HOST FQDN DOMAIN DBSERVER DBUSER DBNAME MAIAPASS WEBSRV
  do
    if ! grep -q "^${param}=." installer.tmpl; then
      echo "installer.tmpl has no value for ${param}" >&2
      exit 1
    fi
  done
  echo "unattended install, with these parameters:"
  grep -v '^MAIAPASS=' installer.tmpl
  echo "MAIAPASS=(not shown)"
  echo
  exit 0
fi

# find out whether to install local db server
echo "Are we installing a db server on this machine?"
echo "if there is already a maia database server, the answer is no"
echo -n  "install a local maia db server? (y/N)"
read junk

[ "${junk}X" == "X" ] && junk="n"
if [ $junk == 'y' ] || [ $junk == 'Y' ]; then
  localdb=1
  dbserver=localhost
fi

if [ $localdb -eq 0 ]; then
  echo -n "Enter the IP or resolvable name of the maia DB server:  "
  read dbserver
fi

echo
echo -n "Enter the maia database name (default: maia): "
read dbname
[ "${dbname}X" == "X" ] && dbname="maia"
    
echo
echo -n "Enter the maia db username (default: maia): "
read dbuser
[ "${dbuser}X" == "X" ] && dbuser="maia"
  
# get the maia password
echo
stty -echo
echo -n "Enter the maia db password: "
read mydbpass
stty echo
echo

#
# get short hostname, domain name, and relayhost
#

shost=`hostname -s`
fqdn=`hostname -f`
domain=`echo $fqdn | sed s/${shost}\.//g`
  
echo "does this server require an smtp relayhost/smarthost?"
echo -n "enter relayhost if required, otherwise just press enter: "
read smarthost
[ "${smarthost}X" == "X" ] || needsmarthost=1
echo

#
# review settings - 
#

echo "Current settings..."
echo

echo "the short hostname is $shost"
echo
echo "the fully qualified hostname is $fqdn"
echo
echo "the domain seems to be $domain"
echo
echo "database user: $dbuser"
echo
echo "database name: $dbname"
echo
echo "password for maia db: $mydbpass"
echo

if [ $needsmarthost == 1 ]; then
  echo "SMTP smarthost: $smarthost"
else
  echo "no SMTP smarthost set"
fi

echo

#
# final confirmation -
#

echo "HOST=$shost" > installer.tmpl
echo "FQDN=$fqdn" >> installer.tmpl
echo "DOMAIN=$domain" >> installer.tmpl
echo "DBSERVER=$dbserver" >> installer.tmpl
echo "DBUSER=$dbuser" >> installer.tmpl
echo "DBNAME=$dbname" >> installer.tmpl
echo "MAIAPASS=$mydbpass" >> installer.tmpl
echo "WEBSRV=$fqdn" >> installer.tmpl

[ $localdb == 1 ] && echo "DB_INSTALL" >> installer.tmpl
[ $needsmarthost == 1 ] && echo "RELAY=$smarthost" >> installer.tmpl

echo "installation parameters:"
cat installer.tmpl
echo 
echo "Verify the parameters above are correct"
echo
echo "If there are any incorrect parameters, open another terminal,"
echo "edit installer.tmpl and hit enter to continue"
echo
echo "Continue?" 
read junk
echo

