Maia Mailguard on NetBSD
========================

How Maia is installed on NetBSD, and what is particular to it.

  Releases     NetBSD 10 and 11, the releases NetBSD supports (10.2 and
               11.1 are tested)
  Installer    installers/netbsd.sh, which ./install runs
  Unattended   "Unattended install", below
  Upgrading    run ./install again: docs/upgrade.txt

  ./install

or, from the top of the source tree, as root:

  sh installers/netbsd.sh

The installer asks a few questions, then puts everything on one machine:
ClamAV, SpamAssassin, maiad and Maia's scripts, the web interface with
Apache and PHP 8.3, and, when asked to, MariaDB with Maia's database, and
Postfix from pkgsrc, which takes over from NetBSD's own and hands mail to
maiad.

What sets NetBSD apart: everything comes from pkgsrc and lives under
/usr/pkg, Postfix too, though NetBSD has a Postfix of its own; Perl is
pkgsrc's, so maiad and the scripts are pointed at it as they are
installed; and Perl's MySQL driver is built from CPAN, as pkgsrc's does
not work with MariaDB.


What goes where
---------------

Maia has the layout of its Linux installs: the configuration in /etc,
maiad in /usr/local/sbin, and its working folders in the home of the
account it runs as.

  /etc/maia/maia.conf, maiad.conf   the configuration (root's, readable
                                    by _maia, mode 640: they hold the
                                    database password)
  /usr/local/sbin/maiad             maiad, root's (docs/maiad-install-path.txt)
  /var/lib/maia                     the _maia account's home:
    scripts/                        Maia's scripts (configtest.pl, ...)
    templates/                      the mail templates
    tmp/, db/                       maiad's working folders
    maiad                           a link to /usr/local/sbin/maiad
  /var/log/maia/maiad.log           maiad's log
  /var/run/maia                     its pid and lock files; the rc.d
                                    script makes the folder
  /etc/rc.d/maiad                   its rc.d script (maiad=YES in
                                    /etc/rc.conf)
  /var/www/maia                     the web interface, with config.php
                                    (root's, readable by www, mode 640)
  /var/www/cache                    HTML Purifier's cache
  /var/htmlpurifier                 HTML Purifier (a link to
                                    /var/htmlpurifier-4.18.0)
  /var/lib/maia/vendor              the PEAR modules, installed with
                                    Composer (composer.lock beside it)
  /usr/pkg/lib/php/8.3              PEAR's folder, Smarty 3, and
                                    phpseclib with its mcrypt_compat
                                    ("pear config-get php_dir" says where)
  /usr/pkg/etc/spamassassin         SpamAssassin's configuration, with
                                    Maia's clamav.cf and sanesecurity.cf
  /var/spamassassin                 its rules, from sa-update
  /usr/pkg/etc/httpd/maia.conf      Apache's configuration for /maia/

maiad and the scripts are the Linux copies. NetBSD has no Perl of its own,
so the installer points their first line at pkgsrc's, /usr/pkg/bin/perl,
as it installs them (netbsd/scripts/pkgsrc-perl.sh), and the upgrade does
the same each time it replaces them.

pkgsrc keeps its programs in /usr/pkg/bin and /usr/pkg/sbin, and its
configuration in /usr/pkg/etc. Have both bin folders in PATH, in cron jobs
too: sa-update, sa-learn, freshclam and the mariadb client are there.


Accounts
--------

  _maia     maiad and the scripts run as it; home /var/lib/maia, no login
            shell. Run a command as it with su -m _maia -c COMMAND
  clamav    ClamAV's. maiad keeps this group too ($daemon_group in
            maiad.conf), to reach clamd's socket, and /var/lib/maia/tmp,
            where maiad unpacks mail, belongs to it (mode 2775) so that
            clamd can read it.
  www       Apache's and PHP-FPM's. The themes' compiled folders are
            _maia:www, the cache folder www:www, both 775.

The account is _maia, named the way NetBSD names its services' accounts.


Packages
--------

The packages are pkgsrc's binary packages, installed with pkgin; on a
system without pkgin the installer adds it first, with pkg_add. Each one
is checked afterwards, and for one that is missing the installer shows
what pkg_add said. The rest:

- Perl's MySQL driver, built from CPAN: see below.
- The PEAR modules the web interface loads, with Composer, from
  files/composer/composer.lock (files/composer/README.txt), in
  /var/lib/maia/vendor: Mail_mimeDecode (Maia's own copy, fixed for PHP 8),
  Pager, Net_Socket, Net_SMTP, Auth_SASL, Log, Net_POP3, Maia's own IMAP
  client in place of PEAR's Net_IMAP, and what these need. Composer and the
  modules come from github.com, and git is installed for it. Should that
  fail, they come from the copies shipped in files/pear instead
  (pear.php.net is only an archive now; files/pear/README.txt), with pear
  install --offline: Mail, Mail_Mime, Mail_mimeDecode, Pager, Net_Socket,
  Net_SMTP, Auth_SASL, Log, Net_POP3, Numbers_Roman, Numbers_Words and
  Math_BigInteger, and what these need, with Maia's copies of
  Mail_mimeDecode and of its IMAP client.
- Smarty 3.1.34 and HTML Purifier 4.18.0, from files/ in the source tree.
- mcrypt: pkgsrc has no PHP mcrypt extension. phpseclib and its
  mcrypt_compat, fetched from GitHub, go in PEAR's folder and take its
  place. The web interface needs it only to show mail that maiad stored
  encrypted.
- Razor (Razor2::Client::Agent 2.88), for SpamAssassin's Razor checks:
  pkgsrc has no package of it, so it is built from CPAN with cpanm, as
  Perl's MySQL driver is (below). It needs the comp set's compiler too.
- The X libraries, NetBSD's xbase set, on a host without them: pkgsrc's
  gd library, which PHP's gd extension needs for the charts on the
  statistics pages, is built against freetype and fontconfig in
  /usr/X11R7. The installer fetches the set for this release and machine
  from cdn.netbsd.org, checks it against the release's SHA512 list, and
  unpacks it into /. It holds X libraries and programs, not an X server.
  The upgrade does the same where PHP can not load gd.

Not installed:

- rar: pkgsrc's is RARLAB's Linux program, which would bring Linux
  emulation with it. maiad unpacks RAR archives with unrar, which is
  installed, and with 7-Zip.


Perl's MySQL driver
-------------------

pkgsrc's p5-DBD-mysql is DBD::mysql 5, which works only with MySQL 8.0's
client library. That library can not be installed beside MariaDB: pkgin
would remove MariaDB's client to make room for it. So the installer never
installs p5-DBD-mysql, and neither should you: "pkgin install
p5-DBD-mysql" on a Maia host takes MariaDB's client away.

Instead it builds DBD::mysql 4.052, the last version that works with
MariaDB's client, from CPAN against that client, with cpanm. That takes a
few seconds, and needs the base system's compiler (the comp set, which a
standard install has) and CPAN on the Internet.

After pkgsrc's Perl moves to a new version, the driver has to be built
again: configtest.pl then reports DBD::mysql missing, and running the
installer again (which upgrades the install) builds it.

The PostgreSQL driver, p5-DBD-postgresql, is pkgsrc's package.


The services
------------

pkgsrc leaves its rc.d scripts among its examples, in
/usr/pkg/share/examples/rc.d. The installer copies those it uses to
/etc/rc.d, and sets each to start at boot in /etc/rc.conf, as it does
maiad's own:

  maiad=YES        /etc/rc.d/maiad start|stop|status
  postfix=YES      NetBSD's own script, starting pkgsrc's Postfix (below)
  clamd=YES
  freshclamd=YES   keeps ClamAV's signatures up to date
  apache=YES       the web interface
  php_fpm83=YES    runs its PHP pages
  mariadb=YES      when the database was installed here

After a pkgsrc upgrade of one of those packages, compare its script in
/usr/pkg/share/examples/rc.d with the copy in /etc/rc.d.

- Postfix is pkgsrc's, with its configuration in /usr/pkg/etc/postfix,
  as Postfix comes from packages on Maia's other platforms: the newest
  Postfix, updated with pkgin. NetBSD's own, in the base system, is there
  so that a system's mail works; the installer stops it and points the
  mail programs at pkgsrc's in /etc/mailer.conf (the old file is kept as
  /etc/mailer.conf-save-NNNN), and has NetBSD's /etc/rc.d/postfix start
  pkgsrc's, with the three lines its package's notes give, in
  /etc/rc.conf.d/postfix:

    postfix_command='/usr/pkg/sbin/postfix'
    required_files='/usr/pkg/etc/postfix/main.cf'
    postconf='/usr/pkg/sbin/postconf'

  The two share the queue, /var/spool/postfix. What was set in
  /etc/postfix is not carried over: set it again in /usr/pkg/etc/postfix.
  Postfix hands mail to maiad on 127.0.0.1:10024 and takes it back on
  127.0.0.1:10025, as on the other platforms (the maia_config lines in
  /usr/pkg/etc/postfix/master.cf).

  Mind root's PATH: NetBSD's /root/.profile puts the base system first
  (/sbin:/usr/sbin:/bin:/usr/bin:/usr/pkg/sbin:/usr/pkg/bin), so postconf,
  postqueue and postfix are NetBSD's own, in /usr/sbin, which work on
  /etc/postfix and its Postfix, not the one running. Run pkgsrc's by their
  path, or put /usr/pkg/sbin first in root's PATH:

    /usr/pkg/sbin/postconf message_size_limit
    /usr/pkg/sbin/postqueue -p
    /usr/pkg/sbin/postfix reload

  sendmail, mailq and newaliases go through /etc/mailer.conf, so they are
  pkgsrc's already.

  An install from before 1.0.6 set up NetBSD's own Postfix, in
  /etc/postfix, and the upgrade leaves it so: it looks at the Postfix
  /etc/mailer.conf names. Installing pkgsrc's Postfix by hand without
  the steps above leaves NetBSD's own running, and /usr/pkg/sbin/postconf
  then changes a main.cf that is not in use.
- clamd listens on /var/clamav/clamd.sock, set in /usr/pkg/etc/clamd.conf,
  in the clamav group, mode 660 (LocalSocketGroup, LocalSocketMode). maiad
  is started as root and keeps only the groups maiad.conf's $daemon_group
  names, so that names clamav as well as _maia: '_maia clamav'. A socket
  in a group maiad does not keep is out of its reach, and every message is
  then scanned by the backup scanner, clamscan, which is much slower.
  clamd makes the socket as clamav, so it can not give it to the _maia
  group. An install from before 1.0.6, or from 1.0.6's first installer,
  has maiad keep _maia alone, and the latter asks clamd for the _maia
  group; the upgrade says so, and gives the commands that set both right.
- SpamAssassin is the package; sa-update keeps its rules in
  /var/spamassassin/<version>, which maia.conf names ($system_rules_dir),
  and the installer loads them into Maia's database with
  load-sa-rules.pl. maiad runs SpamAssassin itself: spamd is not used.
- MariaDB, with DB_INSTALL: the server package; its rc.d script makes the
  system tables the first time it starts, in /var/db/mariadb. The
  database uses utf8mb4, with its account for localhost and for any host.
- Message size: Postfix takes messages of up to 25 MB (message_size_limit
  in /usr/pkg/etc/postfix/main.cf, where main.cf sets none of its own), as
  maiad does (maia_config.size_limit, on the web interface's System
  Configuration page; oversize_policy says what becomes of larger ones).
  maiad keeps a quarantined message whole, in one row, and takes none
  larger than the database server's max_allowed_packet, less 1024 bytes.
  MariaDB installed here has it at 64 MB, in a block of its own at the end
  of /usr/pkg/etc/my.cnf (MariaDB's own default is 16 MB). A database
  server elsewhere needs max_allowed_packet = 64M, under [mysqld];
  configtest.pl says when it is below maiad's limit. While maiad scans a
  large message, its process takes many times the message's size in
  memory: some 225 MB for 16 MB.


The web interface
-----------------

Apache serves it at http://HOST/maia/, and PHP 8.3's PHP-FPM (php_fpm83)
runs its pages, through its socket, /var/run/php-fpm83. NetBSD's own
httpd can not run PHP-FPM, so Apache comes from pkgsrc. The installer
puts netbsd/etc/httpd-maia.conf in /usr/pkg/etc/httpd/maia.conf, adds a
line reading it at the end of /usr/pkg/etc/httpd/httpd.conf, and turns on
mod_proxy and mod_proxy_fcgi there.

The PHP extensions it uses (bcmath, gd, iconv, imap, mbstring, mysqli,
pdo_mysql, pdo_pgsql, pgsql) are packages, which turn themselves on with a
file each in /usr/pkg/etc/php/8.3/php.d. PHP's command line is php83.


Unattended install
------------------

With MAIA_INSTALL_UNATTENDED=1 in the environment the installer asks
nothing, and takes the parameters from installer.tmpl, in the directory
it is run from (the top of the source tree). It is the file it writes
itself after asking its questions:

  HOST=mx
  FQDN=mx.example.com
  DOMAIN=example.com
  DBSERVER=localhost
  DBUSER=maia
  DBNAME=maia
  MAIAPASS=the-database-password
  WEBSRV=mx.example.com
  DB_INSTALL
  RELAY=smtp.example.com

  HOST      the short host name
  FQDN      the fully qualified host name
  DOMAIN    the mail domain
  DBSERVER  the database server; localhost with DB_INSTALL
  DBUSER    the database account Maia uses
  DBNAME    the database
  MAIAPASS  that account's password
  WEBSRV    the name the web interface is reached at

DB_INSTALL, a line by itself, installs MariaDB here and creates the
database. Leave it out when the database is on another server. RELAY
names a relay host for outgoing mail; leave it out when none is needed.
ROOTPASS, if MariaDB's root account has a password, gives it.

Without DB_INSTALL, the installer checks, once Perl's database drivers are
installed, that the details reach the database on the other server, before
it installs the configuration. When they do not, it says why (nothing
answers there, the host name is unknown, the password is refused, no such
database), and asks for the details again; unattended, it stops, unless
installer.tmpl has a line DB_LATER, for a database that is set up after
the install (configtest.pl checks it then).

  MAIA_INSTALL_UNATTENDED=1 sh installers/netbsd.sh </dev/null

A step that needs attention stops the install, where it would wait for
Enter otherwise.


Afterwards
----------

configtest.pl checks what maiad and the scripts need:

  su -m _maia -c /var/lib/maia/scripts/configtest.pl

and admin/configtest.php what the web interface needs:

  http://HOST/maia/admin/configtest.php

Then set up the web interface at http://HOST/maia/internal-init.php, and
register its first administrator at
http://HOST/maia/login.php?super=register.

Cron jobs keep the quarantine, the rules and the statistics up to date:
docs/cronjob.txt has a crontab; on NetBSD the account is _maia
(crontab -u _maia -e), and sa-update is /usr/pkg/bin/sa-update.
