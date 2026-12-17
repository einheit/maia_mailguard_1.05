The PEAR modules Maia's web interface loads, with Composer
=========================================================

Maia's installers and its upgrade install the PEAR modules the web
interface loads with Composer, from the lock file here (composer_modules,
in each platform's scripts/installer-lib.sh):

  composer.json     the modules and their versions
  composer.lock     the exact version and Git commit of each, and of what
                    they need in turn
  mail-mimedecode/  Mail_mimeDecode as PHP 8 needs it (below): a Composer
                    package of its own, which composer.json points at here
  net-imap/         Maia's IMAP client, in place of PEAR's Net_IMAP
                    (below): a package of its own too

PEAR is discontinued, and pear.php.net is a static archive. The modules are
Composer packages in PEAR's own repositories on GitHub. Net_POP3, which
Packagist does not carry, is named in composer.json with its repository and
commit.

What the installers do
----------------------

They fetch Composer 2.11.4 from GitHub and check it against its SHA-256,

  564e8ef1c09f08d3e3244b652e61379ee5153a8ea014debce0490ac9f81ec8de

the same on GitHub and on getcomposer.org; install git when it is missing;
and run "composer install" from the lock file, in a folder of their own, by
Git: each module is the commit the lock file names, cloned from GitHub
(GitHub limits the archives an address may download through its API in an
hour). They need github.com and no other site: not Packagist, nor
pear.php.net. The modules, without Git's own data, replace the folder vendor
once they are complete, with composer.json and composer.lock beside it:

  Linux    /usr/share/maia/vendor
  FreeBSD  /usr/local/share/maia-mailguard/vendor
  OpenBSD  /var/www/maia-php/vendor, inside the chroot of httpd and php-fpm,
           where it is /maia-php/vendor
  NetBSD   /var/lib/maia/vendor

The web interface's autoload.php loads Composer's loader from there before
anything else does (core.php, admin/configtest.php), and the loader puts the
modules first on PHP's include path: no PHP setting is needed.
admin/configtest.php says where PHP finds them, in its row "PEAR modules
from". The upgrade installs them again when this lock file differs from the
copy beside vendor.

When Composer can not install them, the installers install the copies in
files/pear instead, with PEAR's installer (files/pear/README.txt), and
Maia's copies of Mail_mimeDecode and of its IMAP client. The
FreeBSD installers have FreeBSD's packages of them installed besides. With
MAIA_COMPOSER_REQUIRED=1 in the environment, for tests, that is a failure
instead.

Mail_mimeDecode
---------------

PEAR's release 1.5.6 of Mail_mimeDecode stops PHP 8 on quoted-printable
mail (it calls create_function). mail-mimedecode/Mail/mimeDecode.php is the
fixed file the installers used to fetch at install time: mimeDecode.php of
github.com/jdimeglio/mimeDecode-fix-PHP8 at commit
3e24106ae86486191b93f601b12b44b47b72efe8, unchanged:

  SHA-256 1e7f2b16e9fe03ba71dcb2278029b83bd3499573f6b8cfde57bdbb379ea64bed

Its licence (BSD, three clauses) is in its header. When it is changed, it
needs a new "version" in mail-mimedecode/composer.json and in composer.json,
and the lock file made again: hosts whose modules are as the lock file
names them already keep theirs.

Net_IMAP
--------

auth_imap() loads Net/IMAP.php and uses the class Net_IMAP in it: its
constructor, login() and disconnect(). PEAR's Net_IMAP releases are not
used any more: 1.1.3 and earlier can not connect under PHP 8, and 1.1.4 can
hang when a STARTTLS handshake fails. net-imap/Net/IMAP.php is Maia's own
IMAP client, with just that, needing PEAR.php alone. It connects with TLS
from the start (ssl:// on port 993) or with STARTTLS when the server offers
it, and sends the password unencrypted when the server does not, as PEAR's
did, unless config.php's $auth_imap_allow_plaintext is false. It checks the
server's certificate, except for a server on this host (localhost,
127.0.0.0/8, ::1), unless $auth_imap_tls_verify says otherwise, and gives
up after a time; its header lists the settings in config.php it reads. It
comes from the Maia Docker images (github.com/tognet/maiamailguard-docker,
web/Net_IMAP.php at commit b018b7f865255371e2cd9f447bfade57c39f584f,
SHA-256 ff7012d59f5d5a9ccdfd2eaf0363d08183f24c3c1bbe58dce345c3e933d95e81),
which refuses both unless told otherwise; Maia's copy has PEAR Net_IMAP's
defaults there instead.

When the installers fall back to files/pear, they put Maia's copies of
Mail_mimeDecode and of the IMAP client in PEAR's folder (maia_copies, in
installer-lib.sh), keeping a file of PEAR's there as Net/IMAP.php-orig.
Changed, it needs a new "version" in net-imap/composer.json and in
composer.json, and the lock file made again, as Mail_mimeDecode does.

Making the lock file again
--------------------------

After a change to composer.json, where Packagist can be reached, with the
same Composer release:

  cd files/composer
  composer update --no-install --no-plugins --no-scripts
