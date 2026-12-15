# freebsd-package.sh: the parts of maia-upgrade.sh for Maia 1.0.4 installed
# from the FreeBSD package (security/maia, maia-1.0.4_*). maia-upgrade.sh reads
# it when it finds that package; see docs/upgrade.txt.
#
# The package keeps Maia in other places than 1.05 does:
#
#   /usr/local/etc/maia           configuration and mail templates
#   /usr/local/share/maia/scripts the scripts
#   /usr/local/www/maia           the web interface
#
# maiad (/usr/local/sbin/maiad), its rc script (/usr/local/etc/rc.d/maiad),
# maiad_enable, the vscan account and /var/maiad are where 1.05 has them.
#
# The upgrade removes the package (pkg delete), after saving it with pkg
# create and marking the packages it depends on as wanted, so that pkg
# autoremove does not take Postfix, ClamAV, SpamAssassin and the rest. It
# moves the configuration to /usr/local/etc/maia-mailguard, leaves links at
# the old places, and installs 1.05 for what the host uses.

pkg_old_conf=/usr/local/etc/maia
pkg_old_share=/usr/local/share/maia
pkg_old_web=/usr/local/www/maia

# package_find: what the package is, and what of it this host uses. Sets
# pkg_label (maia-1.0.4_12), has_scanner, has_cron, has_scripts, has_web,
# and pkg_web_users (the web server files that name its web folder).
package_find() {
    pkg_label=$(pkg query '%n-%v' maia)
    pkg_deps_count=$(pkg query '%dn' maia | wc -l | tr -d ' ')
    has_scanner=0; has_cron=0; has_scripts=0; has_web=0
    # the scanner: maiad set to start, or running
    case "$(sysrc -n maiad_enable 2>/dev/null)" in
    [Yy][Ee][Ss]|[Tt][Rr][Uu][Ee]|[Oo][Nn]|1) has_scanner=1 ;;
    esac
    service maiad onestatus >/dev/null 2>&1 && has_scanner=1
    # the scripts, run by cron
    if { crontab -l -u vscan 2>/dev/null; crontab -l -u root 2>/dev/null; cat /etc/crontab /etc/cron.d/* /usr/local/etc/cron.d/* 2>/dev/null; } \
            | grep -v '^[[:space:]]*#' | grep -q "$pkg_old_share/scripts"; then
        has_cron=1
    fi
    [ $((has_scanner + has_cron)) -gt 0 ] && has_scripts=1
    # the web interface: a web server's configuration that names its folder,
    # or a link to it in a web server's folders
    pkg_web_users=$( { grep -r -l -E "$pkg_old_web([^-_.a-zA-Z0-9]|\$)" \
            /usr/local/etc/apache2* /usr/local/etc/nginx /usr/local/etc/lighttpd 2>/dev/null
        find /usr/local/www -maxdepth 3 -type l 2>/dev/null | while read -r l; do
            [ "$(readlink "$l")" = "$pkg_old_web" ] || [ "$(readlink "$l")" = "$pkg_old_web/" ] && echo "$l"
        done; } | sort -u)
    [ -n "$pkg_web_users" ] && has_web=1
    return 0
}

# package_announce: what removing the package means, for the announcement.
package_announce() {
    warn "This is a big change: Maia here is $pkg_label, from the FreeBSD package."
    echo "  - The package is removed (pkg delete maia). Before that it is saved with"
    echo "    pkg create in the backup folder, and rollback.sh puts it back with pkg add."
    echo "  - The FreeBSD port and package (security/maia) no longer exist: they were"
    echo "    removed from the ports tree, so the package can not be installed again"
    echo "    from a repository, and pkg upgrade will not update Maia."
    echo "  - From now on Maia is updated from its source tree, by running its"
    echo "    installer (or upgrade/maia-upgrade.sh) from a newer one."
    echo "  - The $pkg_deps_count packages it depends on, Postfix, ClamAV and SpamAssassin"
    echo "    among them, are marked as wanted (pkg set -A 0), so that pkg autoremove"
    echo "    does not remove them with it."
    echo "  - The packages this version of maiad and its scripts need are installed"
    echo "    with pkg install (freebsd/scripts/scanner-packages.sh); that can upgrade"
    echo "    packages already installed. No database server is installed."
    echo "  - Its files move to where 1.05 has them, and a link is left at each old place:"
    echo "      $pkg_old_conf -> $conf_dir"
    echo "      $pkg_old_share -> /usr/local/share/maia-mailguard"
    echo "    The configuration files keep what they say. The .bak and .dist files"
    echo "    go to the backup folder."
    echo "  - Its web interface, $pkg_old_web, is not used on this host: it goes with"
    echo "    the package (anything left there is kept in the backup folder)."
    echo "  - maiad keeps its place, maiad_enable, the vscan account and /var/maiad."
    echo "    pkg may say to remove the vscan account by hand: don't, maiad still uses it."
    echo "  - The new maiad is started on the configuration it had. If it does not"
    echo "    answer, the upgrade offers to put $pkg_label back."
}

# package_remove: saves the package, marks what it depends on as wanted,
# removes it, and moves its configuration to the 1.05 places, leaving links.
package_remove() {
    make_backup
    stage "Saving and removing the $pkg_label package"
    if pkg create -o "$backup" maia >/dev/null && ls "$backup"/maia-*.pkg >/dev/null 2>&1; then
        ok "saved as $(ls "$backup"/maia-*.pkg)"
    else
        fail "pkg create could not save the package: nothing was removed"
        return 1
    fi
    # everything in its folders, as it is now
    for d in "$pkg_old_conf" "$pkg_old_share" "$pkg_old_web"; do
        if [ -d "$d" ] && [ ! -L "$d" ]; then
            mkdir -p "$backup/files$(dirname "$d")"
            cp -Rp "$d" "$backup/files$d"
        fi
    done
    # what it depends on stays: each one installed only for the package is
    # marked as wanted (the list is in the backup folder)
    : >"$backup/packages-marked.txt"
    for dep in $(pkg query '%dn' maia); do
        if [ "$(pkg query '%a' "$dep" 2>/dev/null)" = 1 ]; then
            pkg set -y -A 0 "$dep" </dev/null >/dev/null && echo "$dep" >>"$backup/packages-marked.txt"
        fi
    done
    ok "the $pkg_deps_count packages it depends on are marked as wanted ($(wc -l <"$backup/packages-marked.txt" | tr -d ' ') of them had been installed only for it)"
    if ! pkg delete -y maia; then
        fail "pkg delete maia failed"
        return 1
    fi
    ok "$pkg_label is removed"

    stage "Moving the configuration to $conf_dir"
    make_dirs "$conf_dir"
    for f in maia.conf maiad.conf; do
        if [ -f "$backup/files$pkg_old_conf/$f" ]; then
            cp -p "$backup/files$pkg_old_conf/$f" "$conf_dir/$f" && echo "$conf_dir/$f" >>"$backup/new.txt"
            ok "$pkg_old_conf/$f is now $conf_dir/$f"
        fi
    done
    # A mail template changed here (unlike its .dist) is kept; this version
    # goes beside it as .pkgnew. The others are replaced by this version's.
    for f in "$backup/files$pkg_old_conf"/templates/*.tpl; do
        [ -f "$f" ] || continue
        if [ -f "$f.dist" ] && ! cmp -s "$f" "$f.dist"; then
            make_dirs "$templates_dir"
            cp -p "$f" "$templates_dir/$(basename "$f")" && echo "$templates_dir/$(basename "$f")" >>"$backup/new.txt"
        fi
    done
    # the scripts find the templates here too, as on a new install
    make_dirs "$templates_dir"
    make_dirs /usr/local/share/maia-mailguard
    if [ ! -e /usr/local/share/maia-mailguard/templates ]; then
        ln -s "$templates_dir" /usr/local/share/maia-mailguard/templates \
            && echo /usr/local/share/maia-mailguard/templates >>"$backup/new.txt"
    fi
    # the old places become links to the new ones
    for pair in "$pkg_old_conf $conf_dir" "$pkg_old_share /usr/local/share/maia-mailguard"; do
        set -- $pair
        make_dirs "$2"
        rm -rf "$1"
        ln -s "$2" "$1" && echo "$1" >>"$backup/new.txt"
        ok "$1 is a link to $2"
    done
    # its web interface is not used here: what the package left of it is in
    # the backup folder
    if [ -d "$pkg_old_web" ] && [ ! -L "$pkg_old_web" ]; then
        rm -rf "$pkg_old_web"
        ok "removed what the package left in $pkg_old_web (kept in the backup folder)"
    fi
    return 0
}
