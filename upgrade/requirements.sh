# requirements.sh: the part of maia-upgrade.sh that finds what this version
# needs that is missing here, and installs it the way this system's
# installer does. See docs/upgrade.txt.
#
# What maiad and the scripts need is what this version's configtest.pl
# reports as required and not installed, or too old. What the web
# interface needs is what this version's admin/configtest.php reports as
# failed, run with PHP's command line on the config.php the web interface
# will have.
#
# The installer's package lines are in linux/packages/<installer>.sh
# (install_scanner_packages, install_web_packages), or on FreeBSD in
# freebsd/scripts/scanner-packages.sh and web-packages.sh. Run by an
# installer, the upgrade uses that installer's (MAIA_INSTALLER, from
# installer-lib.sh); run by itself, the one /etc/os-release names. A system
# without one gets the list of what is missing.

# packages_find: which installer's package lines this system has. Sets
# pk_name (debian-12, freebsd-15, ...), pk_scan and pk_web (1 when its
# install_scanner_packages and install_web_packages are there), and
# pk_why_not (why they are not).
packages_find() {
    pk_name=; pk_scan=0; pk_web=0; pk_why_not=
    PATH=$(pwd)/$OS/scripts:$PATH
    export PATH
    if [ "$OS" = freebsd ]; then
        pk_name=freebsd-$(freebsd-version -u 2>/dev/null | cut -d . -f 1)
        . "./freebsd/scripts/scanner-packages.sh"
        . "./freebsd/scripts/web-packages.sh"
        pk_scan=1; pk_web=1
        # The web packages are PHP 8.3's: on a host with another PHP, pkg
        # would replace it, and what else uses it with it
        _php=$(pkg query -x '%n' '^php[0-9]+$' 2>/dev/null | grep -v -x php83 | head -n 1)
        if [ -n "$_php" ]; then
            pk_web=0
            pk_why_not="PHP here is $_php, and the installer's packages are PHP 8.3's (php83)"
        fi
        return 0
    fi
    pk_name=${MAIA_INSTALLER:-}
    if [ -z "$pk_name" ] && [ -f /etc/os-release ]; then
        pk_name=$( . /etc/os-release
            case "$ID" in
            arch) echo arch ;;
            *) echo "$ID-${VERSION_ID%%.*}" ;;
            esac )
    fi
    if [ -n "$pk_name" ] && [ -f "linux/packages/$pk_name.sh" ]; then
        . "./linux/packages/$pk_name.sh"
        command -v install_scanner_packages >/dev/null 2>&1 && pk_scan=1
        command -v install_web_packages >/dev/null 2>&1 && pk_web=1
    else
        pk_why_not="this source tree has no installer for this system (${pk_name:-unknown})"
        pk_name=
    fi
    return 0
}

# packages_refresh: before the first package is installed, the package
# lists are brought up to date where the installer does that first (apt
# update, on Debian and Ubuntu), once
pk_refreshed=0
packages_refresh() {
    [ "$pk_refreshed" = 1 ] && return 0
    pk_refreshed=1
    if [ "$OS" = linux ] && command -v apt >/dev/null 2>&1; then
        DEBIAN_FRONTEND=noninteractive
        export DEBIAN_FRONTEND
        stage "Updating the package lists"
        apt update
    fi
    return 0
}

# scan_missing CONF: what maiad and the scripts need that is missing, by
# this version's configtest.pl reading CONF (a maia.conf); in
# $tmp/scan-missing
scan_missing() {
    _conf=$1
    if [ -z "$_conf" ] || [ ! -f "$_conf" ]; then
        echo '1;' >"$tmp/empty-maia.conf"
        _conf=$tmp/empty-maia.conf
    fi
    sed "s|$conf_dir/maia.conf|$_conf|g" "$scripts_src/configtest.pl" >"$tmp/configtest.pl"
    perl "$tmp/configtest.pl" >"$tmp/configtest-before" 2>&1
    # (the driver for the database this host does not use is not needed)
    _other=nothing-else
    case "$(perl -e 'our $dsn; do $ARGV[0]; print $dsn =~ /^dbi:(\w+):/i ? lc($1) : ""' "$_conf" 2>/dev/null)" in
    mysql|mariadb) _other='required if you use PostgreSQL' ;;
    pg) _other='required if you use MySQL' ;;
    esac
    grep -e 'NOT INSTALLED (required' -e 'UPGRADE REQUIRED' "$tmp/configtest-before" \
        | grep -v -F "$_other" >"$tmp/scan-missing"
    return 0
}

# php_cli: whether PHP's command line is here
php_cli() { command -v php >/dev/null 2>&1; }

# web_missing CONFIG: what the web interface needs that is missing, by this
# version's admin/configtest.php run with PHP's command line on CONFIG; in
# $tmp/web-missing, one line each. The rows about the web interface's own
# folders are left out: the upgrade makes those.
web_missing() {
    rm -rf "$tmp/web-check"
    mkdir -p "$tmp/web-check/admin"
    cp php/admin/configtest.php "$tmp/web-check/admin/"
    cp php/encrypt.php "$tmp/web-check/"
    cp "$1" "$tmp/web-check/config.php"
    ( cd "$tmp/web-check/admin" && php configtest.php ) >"$tmp/web-check.html" 2>&1
    {
        # a PHP error stops it: that is missing too
        grep -i -e 'Fatal error' -e 'Uncaught' "$tmp/web-check.html" | head -n 1 | sed 's/<[^>]*>//g'
        tr -d '\n' <"$tmp/web-check.html" | sed 's#</tr>#\n#g' | grep '<b>FAILED</b>' \
            | sed -e 's#<td bgcolor="\#CCCCCC">\([^<]*\)</td>#\1: #' -e 's/<[^>]*>//g' -e 's/FAILED: *//' \
                  -e 's/  */ /g' -e 's/\. .*/./' \
            | grep -v -e '^File Permissions:' -e '^HTMLPurifier cache:'
    } | grep . >"$tmp/web-missing"
    return 0
}

# web_restart: the web servers that run here, and PHP-FPM, start again with
# the PHP modules just installed, as the installers restart them
web_restart() {
    stage "Restarting the web server, for the PHP modules installed"
    web_servers | cut -d '|' -f 1 >"$tmp/web-servers-running"
    if [ "$OS" = freebsd ]; then
        echo php-fpm >>"$tmp/web-servers-running"
        while read -r _s; do
            service "$_s" status >/dev/null 2>&1 && { service "$_s" restart || warn "$_s did not restart"; }
        done <"$tmp/web-servers-running"
    else
        systemctl list-units --type=service --state=running --no-legend 'php*-fpm*' 2>/dev/null \
            | awk '{ print $1 }' >>"$tmp/web-servers-running"
        while read -r _s; do
            systemctl -q is-active "$_s" 2>/dev/null && { systemctl restart "$_s" || warn "$_s did not restart"; }
        done <"$tmp/web-servers-running"
    fi
    return 0
}
