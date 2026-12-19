Maia Mailguard on OpenBSD
=========================

How Maia is installed on OpenBSD, and what is particular to it.

  Releases     OpenBSD 7.9 and 8.0, the releases OpenBSD supports
  Installer    installers/openbsd.sh, which ./install runs
  Unattended   "Unattended install", below
  Upgrading    run ./install again: docs/upgrade.txt

  ./install

or, from the top of the source tree, as root:

  sh installers/openbsd.sh

The installer asks a few questions, then puts everything on one machine:
Postfix, ClamAV, SpamAssassin, maiad and Maia's scripts, the web interface
with OpenBSD's httpd and PHP 8.3, and, when asked to, MariaDB with Maia's
database.

What sets OpenBSD apart: the web server is OpenBSD's own httpd, not
Apache, and it and PHP run chrooted in /var/www; Postfix replaces
OpenBSD's own smtpd; and the accounts are named OpenBSD's way, _maia and
_clamav.


What goes where
---------------

Maia has the layout of its Linux installs, which suits OpenBSD: the
configuration in /etc, maiad in /usr/local/sbin, and its working folders
in the home of the account it runs as. maiad and the scripts are the
Linux copies, unchanged: OpenBSD's own Perl is /usr/bin/perl too.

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
  /var/run/maia                     its pid and lock files; the rc script
                                    makes the folder
  /etc/rc.d/maiad                   its rc script (rcctl start maiad)
  /var/www/maia                     the web interface, with config.php
                                    (root's, readable by www, mode 640)
  /var/db/spamassassin              SpamAssassin's rules, from sa-update
  /etc/mail/spamassassin            its configuration, with Maia's
                                    clamav.cf and sanesecurity.cf

What the web interface loads is inside the chroot: see "The web
interface".


Accounts
--------

  _maia     maiad and the scripts run as it; home /var/lib/maia, no login
            shell. Run a command as it with
            su -s /bin/sh _maia -c COMMAND
  _clamav   ClamAV's. maiad keeps this group too ($daemon_group in
            maiad.conf), to reach clamd's socket, and /var/lib/maia/tmp,
            where maiad unpacks mail, belongs to it (mode 2775) so that
            clamd can read it.
  www       httpd's and PHP-FPM's. The themes' compiled folders are
            _maia:www, 775.


Packages
--------

Everything is an OpenBSD package, installed with pkg_add, except:

- The PEAR modules the web interface loads, with Composer, from
  files/composer/composer.lock (files/composer/README.txt), in
  /var/www/maia-php/vendor (/maia-php/vendor in the chroot): Mail_mimeDecode
  (Maia's own copy, fixed for PHP 8), Pager, Net_Socket, Net_SMTP,
  Auth_SASL, Log, Net_POP3, Maia's own IMAP client in place of PEAR's
  Net_IMAP, and what these need. Composer and the modules come from
  github.com, and git is installed for it. Should that fail, they come from
  the copies shipped in files/pear instead (pear.php.net is only an archive
  now; files/pear/README.txt), with pear install --offline: Mail, Mail_Mime,
  Mail_mimeDecode, Pager, Net_Socket, Net_SMTP, Auth_SASL, Log, Net_POP3,
  Numbers_Roman, Numbers_Words and Math_BigInteger, and what these need,
  with Maia's copies of Mail_mimeDecode and of its IMAP client.
- Smarty 3.1.34 and HTML Purifier 4.18.0, from files/ in the source tree.

Not packaged for OpenBSD, and so not installed: arj and unarj, nomarch,
rar and unzoo. maiad unpacks those formats with what is there: arc, zoo,
and 7-Zip with its RAR support (7zip-rar on 8.0, p7zip-rar on 7.9).

pkg_add ends without an error when it can not find a package, so the
installer checks each one against the installed list afterwards and names
any that is missing.


The services
------------

  maiad        rcctl check maiad
  postfix
  clamd
  freshclam    keeps ClamAV's signatures up to date
  httpd        the web interface
  php83_fpm    runs its PHP pages
  mysqld       MariaDB, when the database was installed here

They start at boot: rcctl enable has been run for each.

- Postfix 3.11 from packages (postfix--%stable) takes over mail from
  OpenBSD's own smtpd, which is stopped and disabled: postfix-enable,
  from the package, points /etc/mailer.conf at it. Postfix hands mail to
  maiad on 127.0.0.1:10024 and takes it back on 127.0.0.1:10025, as on
  the other platforms (the maia_config lines in /etc/postfix/master.cf).
- clamd listens on /var/db/clamav/clamd.sock, set in /etc/clamd.conf, in
  the _clamav group, mode 660 (LocalSocketGroup, LocalSocketMode). maiad
  is started as root and keeps only the groups maiad.conf's $daemon_group
  names, so that names _clamav as well as _maia: '_maia _clamav'. A socket
  in a group maiad does not keep is out of its reach, and every message is
  then scanned by the backup scanner, clamscan, which is much slower.
  clamd makes the socket as _clamav, so it can not give it to the _maia
  group. An install from before 1.0.6, or from 1.0.6's first installer,
  has maiad keep _maia alone, and the latter asks clamd for the _maia
  group; the upgrade says so, and gives the commands that set both right.
  clamd is given five minutes to start (rcctl set clamd timeout 300), as
  it takes a while to load its signatures.
- SpamAssassin is the package; sa-update keeps its rules in
  /var/db/spamassassin, and the installer loads them into Maia's database
  with load-sa-rules.pl. maiad runs SpamAssassin itself: spamd is not
  used.
- MariaDB, with DB_INSTALL: the server package, initialised with
  mariadb-install-db, the database with utf8mb4, and its account for
  localhost and for any host.
- Message size: Postfix takes messages of up to 25 MB (message_size_limit
  in /etc/postfix/main.cf, where main.cf sets none of its own), as maiad
  does (maia_config.size_limit, on the web interface's System
  Configuration page; oversize_policy says what becomes of larger ones).
  maiad keeps a quarantined message whole, in one row, and takes none
  larger than the database server's max_allowed_packet, less 1024 bytes.
  MariaDB installed here has it at 64 MB, in a block of its own at the end
  of /etc/my.cnf (MariaDB's own default is 16 MB). A database server
  elsewhere needs max_allowed_packet = 64M, under [mysqld]; configtest.pl
  says when it is below maiad's limit. While maiad scans a large message,
  its process takes many times the message's size in memory: some 225 MB
  for 16 MB.


The web interface
-----------------

OpenBSD's httpd serves it at http://HOST/maia/, and PHP 8.3's php-fpm
(php83_fpm) runs its pages; both run chrooted in /var/www. On a host
without /etc/httpd.conf the installer writes one (openbsd/etc/httpd.conf);
on a host that has one, it says to add that file's two /maia/ locations to
its server.

Inside the chroot PHP sees only /var/www, so what the pages load while
they run is copied in there:

  /var/www/maia-php/vendor     the PEAR modules, installed with Composer
                               (/maia-php/vendor in the chroot;
                               composer.lock beside it)
  /var/www/usr/local/share/pear  PEAR's folder: a copy of
                               /usr/local/share/pear, where pear installs
                               the PEAR modules when Composer could not,
                               at the same path inside the chroot
  /var/www/maia-php/Smarty     Smarty 3
  /var/www/var/htmlpurifier    HTML Purifier
  /var/www/cache               HTML Purifier's cache
  /var/www/etc/hosts           for PHP's mail to localhost

/var/www/maia/.user.ini puts /usr/local/share/pear and /maia-php on the
pages' include path, for Maia's pages alone. After pear upgrade, copy
/usr/local/share/pear to /var/www/usr/local/share/pear again.

config.php reaches a database on this host at 127.0.0.1, over TCP, as
MariaDB's socket is outside the chroot. For the same reason its paths are
the chroot's: $purifier_cache is /cache, which is /var/www/cache.

The PHP extensions it uses (gd, imap, mysqli, pdo_mysql, pdo_pgsql, pgsql,
mcrypt) are turned on by links in /etc/php-8.3 to their .ini files in
/etc/php-8.3.sample. PHP's command line is php-8.3, and it is not
chrooted: for it, HTML Purifier has a link at /var/htmlpurifier too.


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

  MAIA_INSTALL_UNATTENDED=1 sh installers/openbsd.sh </dev/null

A step that needs attention stops the install, where it would wait for
Enter otherwise.


Afterwards
----------

configtest.pl checks what maiad and the scripts need:

  su -s /bin/sh _maia -c /var/lib/maia/scripts/configtest.pl

and admin/configtest.php what the web interface needs:

  http://HOST/maia/admin/configtest.php

Then set up the web interface at http://HOST/maia/internal-init.php, and
register its first administrator at
http://HOST/maia/login.php?super=register.

Cron jobs keep the quarantine, the rules and the statistics up to date:
docs/cronjob.txt has a crontab; on OpenBSD the account is _maia
(crontab -u _maia -e).
