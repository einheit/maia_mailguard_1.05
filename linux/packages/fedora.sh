# fedora.sh: the packages installers/fedora.sh installs, moved here from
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
  stage "Installing the Perl modules"
  # continue with install
  yum install -y telnet
  yum install -y file
  yum install -y tar
  yum install -y perl-DBI 
  yum install -y spamassassin
  yum install -y perl-Archive-Zip
  yum install -y perl-BerkeleyDB
  yum install -y perl-Convert-UUlib
  # DBD::mysql: built from CPAN below, not Fedora's perl-DBD-MySQL
  yum install -y perl-DBD-Pg
  yum install -y perl-Net-Server
  yum install -y perl-Net-DNS-Nameserver
  yum install -y perl-Text-CSV
  yum install -y perl-Net-CIDR-Lite
  yum install -y perl-LDAP
  yum install -y perl-Unix-Syslog
  yum install -y perl-Razor-Agent
  yum install -y perl-Template-Toolkit
  yum install -y perl-CPAN 
  yum install -y perl-Geo-IP
  yum install -y perl-forks
  yum install -y perl-Data-UUID
  yum install -y perl-Convert-TNEF
  yum install -y perl-Digest-SHA1

  # needed for cpanm builds 
  yum install -y perl-LWP-Protocol-https

  stage "Installing Perl modules from CPAN"
  #
  # non-interactive cpan installs
  #
  yum install -y perl-App-cpanminus

  cpanm IP::Country::Fast
  cpanm IO::Socket::INET6
  cpanm IP::Country::Fast
  cpanm Crypt::Blowfish

  # DBD::mysql, built against MariaDB Connector/C. Fedora's perl-DBD-MySQL
  # (5.x) is built against MySQL's client library, which from MySQL 9
  # (Fedora 45's default) can no longer log in to MariaDB with
  # mysql_native_password, the way MariaDB's accounts log in: "Authentication
  # plugin 'mysql_native_password' cannot be loaded". DBD::mysql 5.x builds
  # only against MySQL's library, so it is 4.052, the last 4.x. Connector/C
  # logs in to MySQL servers too (caching_sha2_password). It goes in
  # /usr/local, which Perl reads before Fedora's own modules.
  stage "Building DBD::mysql against MariaDB Connector/C"
  yum install -y gcc make perl-devel mariadb-connector-c-devel
  cpanm --notest --configure-args="--mysql_config=$(command -v mariadb_config)" \
    DVEEDEN/DBD-mysql-4.052.tar.gz || warn "DBD::mysql could not be built: maiad can not reach MariaDB"
}

install_web_packages() {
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
  yum install -y php-Smarty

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
  pear install Numbers_Roman
  pear install Numbers_Words-0.18.2
  pear install Net_POP3
  pear install Net_IMAP
  pear list

  # install html purifier separately -
  tar -C /var -xvf files/htmlpurifier-4.18.0.tar.gz
  [ -e /var/htmlpurifier ] || ln -s /var/htmlpurifier-4.18.0 /var/htmlpurifier

  stage "Fixing up Mail_mimeDecode"
  fixup-Mail_mimeDecode.sh /usr/share/pear/Mail/
  supply-mcrypt.sh /usr/share/pear
}
