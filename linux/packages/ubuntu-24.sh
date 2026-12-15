# ubuntu-24.sh: the packages installers/ubuntu-24.sh installs, moved here from
# it so that upgrade/maia-upgrade.sh can install them too, when something
# this version needs is missing on a host it upgrades. A link that is
# there already is left as it is.
#
#   install_scanner_packages   the Perl modules maiad and the scripts need
#   install_web_packages       PHP, its modules, Smarty, the PEAR modules and
#                              HTML Purifier, for the web interface
#
# Read from the top of the source tree, after installer-lib.sh, with
# linux/scripts in PATH.

install_scanner_packages() {
  stage "Installing packages"
  apt install -y make gcc patch
  apt install -y curl wget telnet
  #
  apt install -y file
  apt install -y libarchive-zip-perl
  apt install -y libberkeleydb-perl
  apt install -y libconvert-tnef-perl
  apt install -y libconvert-uulib-perl
  apt install -y libcrypt-openssl-rsa-perl
  apt install -y libdata-uuid-perl
  apt install -y libdbd-mysql-perl libdbd-pg-perl
  apt install -y libdbi-perl
  apt install -y libdigest-sha-perl
  apt install -y libencode-detect-perl
  apt install -y libforks-perl
  apt install -y libmail-dkim-perl
  apt install -y libnet-cidr-lite-perl
  apt install -y libnet-ldap-perl
  apt install -y libnet-server-perl
  apt install -y libtemplate-perl
  apt install -y libtext-csv-perl
  apt install -y libunix-syslog-perl
  apt install -y perl-Net-DNS-Nameserver
  apt install -y razor
  apt install -y libmail-spf-perl
  apt install -y spamassassin
  apt install -y liblwp-protocol-https-perl
  stage "Installing Perl modules from CPAN"
  #
  #
  # non-interactive cpan installs
  #

  apt install -y cpanminus

  cpanm Digest::SHA1
  cpanm IP::Country::Fast
  cpanm LWP
  cpanm Net::LDAP::LDIF
  cpanm Crypt::Blowfish
  #cpanm Razor2::Client::Agent
}

install_web_packages() {
  stage "Installing the PHP modules"
  apt install -y libapache2-mod-php
  apt install -y php-mysql
  apt install -y php-pgsql
  apt install -y php-mbstring
  apt install -y php-bcmath
  apt install -y php-gd
  apt install -y php-xml
  apt install -y php-imap
  apt install -y php-pear
  # mcrypt: the web interface decrypts quarantined mail that maiad stored
  # encrypted ($key_file) with it
  apt install -y php-mcrypt

  apt install -y smarty3
  [ -e /usr/share/php/Smarty ] || ln -s /usr/share/php/smarty3/ /usr/share/php/Smarty

  stage "Installing the PEAR modules"

  pear clear-cache
  pear update-channels

  #pear upgrade --force PEAR
  pear install Mail_mimeDecode
  pear install Pager
  pear install Net_Socket
  pear install Net_SMTP
  pear install Auth_SASL
  pear install Log-1.13.3
  #pear install Image_Color
  #pear install channel://pear.php.net/Image_Canvas-0.5.0
  #pear install channel://pear.php.net/Image_Graph-0.8.0
  pear install Numbers_Roman
  pear install Numbers_Words-0.18.2
  pear install Net_POP3
  pear install Net_IMAP
  pear list

  # install html purifier separately -
  tar -C /var -xvf files/htmlpurifier-4.18.0.tar.gz
  [ -e /var/htmlpurifier ] || ln -s /var/htmlpurifier-4.18.0 /var/htmlpurifier
  chown -R root:root /var/htmlpurifier*

  stage "Fixing up Mail_mimeDecode"
  fixup-Mail_mimeDecode.sh
}
