# scanner-packages.sh: the packages maiad and Maia's scripts need on
# NetBSD: the Perl modules, SpamAssassin, the programs maiad unpacks mail
# with, and ClamAV, from pkgsrc's binary packages. Read by
# installers/netbsd.sh, and by upgrade/maia-upgrade.sh when something maiad
# or the scripts need is missing, after installer-lib.sh:
#
#   . ./netbsd/scripts/scanner-packages.sh
#   install_scanner_packages
#
# NetBSD 10 and 11 have all of them, under the same names. Perl is pkgsrc's,
# /usr/pkg/bin/perl. Both database drivers are installed, so maiad and the
# scripts work with a MariaDB, MySQL or PostgreSQL database; no database
# server is. Net::LDAP::LDIF, which maiadbtool.pl needs, comes with
# p5-perl-ldap. Razor (Razor2::Client::Agent), for SpamAssassin's Razor
# checks, is not packaged: it is built from CPAN (install_razor), as
# DBD::mysql is.
#
# The MySQL driver is the exception. pkgsrc's p5-DBD-mysql is DBD::mysql 5,
# which works only with MySQL 8.0's client library, and that can not be
# installed beside MariaDB: pkgin removes MariaDB's client to make room for
# it. So p5-DBD-mysql is never installed here. DBD::mysql 4.052, the last
# version that works with MariaDB's client, is built from CPAN against it
# instead (install_mysql_driver). It needs the base system's compiler (the
# comp set). A newer Perl from pkgsrc needs it built again: configtest.pl
# then reports DBD::mysql missing, and running the installer again builds
# it.

. ./netbsd/scripts/packages-lib.sh

install_scanner_packages() {
  stage "Installing the Perl modules and SpamAssassin"
  pkgin_all spamassassin \
    p5-Archive-Zip p5-BerkeleyDB p5-Convert-TNEF p5-Convert-UUlib \
    p5-Crypt-Blowfish p5-Crypt-OpenSSL-RSA p5-DBI p5-DBD-postgresql \
    p5-Data-Dumper-Concise p5-Data-UUID p5-DateTime p5-Digest-SHA1 \
    p5-Encode-Detect p5-GeoIP2 p5-HTML-Parser p5-IO-Multiplex p5-IO-Socket-INET6 \
    p5-IO-Socket-SSL p5-IO-stringy p5-IP-Country p5-LWP-Protocol-https \
    p5-gettext p5-MIME-tools p5-Mail-DKIM p5-Mail-SPF p5-MailTools \
    p5-Net-CIDR-Lite p5-Net-DNS p5-Net-SSLeay p5-Net-Server p5-NetAddr-IP \
    p5-Template-Toolkit p5-Text-CSV p5-Unix-Syslog p5-forks p5-perl-ldap \
    || warn "configtest.pl lists what maiad and the scripts miss"

  install_mysql_driver || warn "configtest.pl lists what maiad and the scripts miss"
  install_razor || warn "configtest.pl lists what maiad and the scripts miss"

  stage "Installing maiad's helper programs"
  # 7-Zip: maiad unpacks 7z, xz, lzma, zst and ISO files with it ($sevenzip).
  # (Not rar: pkgsrc's is RARLAB's Linux program, which would bring Linux
  # emulation with it; unrar unpacks RAR archives.)
  pkgin_all 7-zip arc arj cabextract lha lzop nomarch ripole rpm2cpio \
    unarj unrar unzoo zoo

  stage "Installing ClamAV"
  pkgin_all clamav
}

# install_mysql_driver: DBD::mysql 4.052, built from CPAN against MariaDB's
# client library, unless a DBD::mysql that loads is here already
install_mysql_driver() {
  stage "Building Perl's MySQL driver, DBD::mysql 4.052, against MariaDB's client"
  if perl -MDBD::mysql -e 1 2>/dev/null; then
    ok "DBD::mysql $(perl -MDBD::mysql -e 'print $DBD::mysql::VERSION') is here already"
    return 0
  fi
  pkgin_all mariadb-client p5-DBI p5-Devel-CheckLib p5-App-cpanminus || return 1
  if ! command -v cc >/dev/null 2>&1; then
    fail "there is no C compiler to build DBD::mysql with: the base system's"
    fail "comp set is not installed (sysinst can add it)"
    return 1
  fi
  if cpanm --notest DBD::mysql@4.052 >/tmp/dbd-mysql-build.log 2>&1 \
      && perl -MDBD::mysql -e 1 2>/dev/null; then
    ok "DBD::mysql 4.052 is built and installed"
    rm -f /tmp/dbd-mysql-build.log
  else
    fail "DBD::mysql could not be built (it needs CPAN, on the Internet):"
    tail -n 15 /tmp/dbd-mysql-build.log
    return 1
  fi
}

# install_razor: Razor2::Client::Agent 2.88 (razor-agents), for
# SpamAssassin's Razor checks, built from CPAN with cpanm, as pkgsrc has no
# package of it, unless one that loads is here already. Like DBD::mysql, it
# needs the base system's compiler, and a newer Perl from pkgsrc needs it
# built again.
razor_dist=TODDR/Razor2-Client-Agent-2.88.tar.gz
install_razor() {
  stage "Building Razor (Razor2::Client::Agent 2.88) for SpamAssassin"
  if perl -MRazor2::Client::Agent -e 1 2>/dev/null; then
    ok "Razor2::Client::Agent $(perl -MRazor2::Client::Version -e 'print $Razor2::Client::Version::VERSION' 2>/dev/null) is here already"
    return 0
  fi
  pkgin_all p5-Digest-SHA1 p5-URI p5-App-cpanminus || return 1
  if ! command -v cc >/dev/null 2>&1; then
    fail "there is no C compiler to build Razor with: the base system's comp set"
    fail "is not installed (sysinst can add it)"
    return 1
  fi
  if cpanm --notest "$razor_dist" >/tmp/razor-build.log 2>&1 \
      && perl -MRazor2::Client::Agent -e 1 2>/dev/null; then
    ok "Razor2::Client::Agent 2.88 is built and installed"
    rm -f /tmp/razor-build.log
  else
    fail "Razor could not be built (it needs CPAN, on the Internet):"
    tail -n 15 /tmp/razor-build.log
    return 1
  fi
}
