#!/bin/sh
# get-info.sh: asks for the install's parameters and writes them to
# installer.tmpl, in the directory the installer runs in (the top of the
# source tree), as the other platforms' installers do:
#
#   HOST, FQDN, DOMAIN    this host's short and full names, the mail domain
#   DBSERVER, DBNAME      the database server and the database
#   DBUSER, MAIAPASS      the account Maia uses there, and its password
#   WEBSRV                the name the web interface is reached at
#   DB_INSTALL            (a line by itself) a database server is installed
#                         here, and the database created
#   RELAY                 a relay host for outgoing mail, if one is needed
#
# Unattended (MAIA_INSTALL_UNATTENDED=1), nothing is asked: installer.tmpl
# has to be there with them (docs/openbsd-install.txt).

. "$(dirname "$0")/installer-lib.sh"

if [ "$UNATTENDED" = "1" ]; then
  if [ ! -s installer.tmpl ]; then
    fail "MAIA_INSTALL_UNATTENDED=1 needs the parameters in installer.tmpl,"
    fail "in the directory the installer is run from; see docs/openbsd-install.txt"
    exit 1
  fi
  for param in HOST FQDN DOMAIN DBSERVER DBUSER DBNAME MAIAPASS WEBSRV; do
    if ! grep -q "^${param}=." installer.tmpl; then
      fail "installer.tmpl has no value for ${param}"
      exit 1
    fi
  done
  stage "Unattended install, with these parameters:"
  grep -v '^MAIAPASS=' installer.tmpl
  echo "MAIAPASS=(not shown)"
  echo
  exit 0
fi

# answer DEFAULT: the line typed, or DEFAULT for an empty one
answer() {
  read -r _a || _a=
  [ -n "$_a" ] || _a=$1
  echo "$_a"
}

stage "A few questions first"

echo "Is the database server to be installed on this machine? Say no when"
echo "Maia's database is on another server already."
ask "Install a database server here? (y/N)"
localdb=$(answer n)
case "$localdb" in
[yY]*) localdb=1; dbserver=localhost ;;
*)
  localdb=0
  ask "The database server's address or name:"
  dbserver=$(answer "")
  [ -n "$dbserver" ] || { fail "no database server given"; exit 1; }
  ;;
esac

ask "The database's name (Enter for maia):"
dbname=$(answer maia)
ask "The database account Maia uses (Enter for maia):"
dbuser=$(answer maia)

# the password, not shown as it is typed, and asked twice
while :; do
  stty -echo
  ask "That account's password:"
  read -r pass1 || pass1=
  echo
  ask "The password again:"
  read -r pass2 || pass2=
  echo
  stty echo
  if [ -z "$pass1" ]; then
    warn "the password can not be empty"
  elif [ "$pass1" != "$pass2" ]; then
    warn "the two passwords differ"
  else
    break
  fi
done

# OpenBSD keeps the host's full name (hostname(1) prints it); its first
# part is the short name, and the rest the domain
fqdn=$(hostname)
shost=$(hostname -s)
domain=${fqdn#"$shost".}
[ "$domain" != "$fqdn" ] || domain=

echo
echo "This host is $fqdn."
ask "The mail domain (Enter for ${domain:-none}):"
domain=$(answer "$domain")
[ -n "$domain" ] || { fail "no mail domain given"; exit 1; }

echo
echo "Does outgoing mail have to go through a relay host (a smarthost)?"
ask "The relay host, or Enter for none:"
relay=$(answer "")

{
  echo "HOST=$shost"
  echo "FQDN=$fqdn"
  echo "DOMAIN=$domain"
  echo "DBSERVER=$dbserver"
  echo "DBUSER=$dbuser"
  echo "DBNAME=$dbname"
  echo "MAIAPASS=$pass1"
  echo "WEBSRV=$fqdn"
  [ "$localdb" = 1 ] && echo "DB_INSTALL"
  [ -n "$relay" ] && echo "RELAY=$relay"
} >installer.tmpl
chmod 600 installer.tmpl

stage "The install's parameters"
grep -v '^MAIAPASS=' installer.tmpl
echo "MAIAPASS=(not shown)"
echo
echo "They are in installer.tmpl. To change one, edit that file in another"
echo "terminal before going on."
exit 0
