<?php
    /*
     * autoload.php: the PEAR modules Maia loads, as Composer installs them.
     *
     * Maia's installers and its upgrade install the PEAR modules with
     * Composer, from files/composer/composer.lock in Maia's source, into a
     * folder named vendor outside the web interface's folder. Composer's
     * loader, vendor/autoload.php, puts them first on PHP's include path,
     * where require_once "Log.php" and the like find them. core.php and
     * admin/configtest.php load this file before any of them.
     *
     * Where none of the folders below has Composer's loader, nothing
     * changes: the modules are found on PHP's include path as before, where
     * PEAR's own installer or the system's packages put them.
     */

    foreach (array(
        '/usr/share/maia/vendor',                  // Linux, and the Docker images
        '/usr/local/share/maia-mailguard/vendor',  // FreeBSD
        '/var/lib/maia/vendor',                    // NetBSD
        '/maia-php/vendor',                        // OpenBSD, in the chroot of httpd and php-fpm
        '/var/www/maia-php/vendor',                // OpenBSD, PHP's command line
    ) as $maia_vendor) {
        if (@is_file($maia_vendor . '/autoload.php')) {
            require_once $maia_vendor . '/autoload.php';
            break;
        }
    }
    unset($maia_vendor);
