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
# Before anything is installed, the upgrade saves the package with pkg
# create, copies its folders to the backup folder, and marks the packages it
# depends on as wanted, so that pkg autoremove does not take Postfix, ClamAV,
# SpamAssassin and the rest. The package is locked then (pkg lock), if it is
# not already, so that pkg install leaves it alone: its port is gone, and
# when pkg can not install something it depends on next to what is
# installed (an old postgresql15-client, say), it removes an unlocked
# package instead. The upgrade unlocks it to remove it (pkg delete) once the
# packages are installed; rollback.sh puts the lock back as it was. It moves
# the configuration to /usr/local/etc/maia-mailguard, leaves links at the
# old places, and installs 1.05 for what the host uses.
#
# When pkg has removed the package already, before the upgrade (pkg_gone),
# the upgrade carries on from what the package left in its folders: there is
# nothing to save or remove, and rollback.sh can not put the package back.

pkg_old_conf=/usr/local/etc/maia
pkg_old_share=/usr/local/share/maia
pkg_old_web=/usr/local/www/maia

# package_find: what the package is. Sets pkg_label (maia-1.0.4_12),
# pkg_deps_count, and pkg_deps_missing, what it depends on that is not
# installed (pkg upgrade can leave it so: a postgresql15-client replaced by a
# newer one, while the package was locked). The package has maiad and the scripts, which are upgraded
# whether they are in use or dormant (upgrade/roles.sh finds which); its web
# interface is not upgraded (has_web=0): unused, it goes with the package.
package_find() {
    pkg_locked=0; pkg_deps_missing=
    if [ "$pkg_gone" = 1 ]; then
        pkg_label="maia 1.0.4"; pkg_deps_count=0
    else
        pkg_label=$(pkg query '%n-%v' maia)
        pkg_deps_count=$(pkg query '%dn' maia | wc -l | tr -d ' ')
        [ "$(pkg query '%k' maia)" = 1 ] && pkg_locked=1
        for _d in $(pkg query '%dn' maia); do
            pkg info -e "$_d" || pkg_deps_missing="$pkg_deps_missing $_d"
        done
        pkg_deps_missing=${pkg_deps_missing# }
    fi
    has_scanner=1; has_scripts=1; has_web=0
    return 0
}

# package_announce: what removing the package means, for the announcement.
package_announce() {
    warn "This is a big change: Maia here is $pkg_label, from the FreeBSD package."
    if [ "$pkg_gone" = 1 ]; then
        echo "  - The package is no longer installed. What it left in its folders is"
        echo "    copied to the backup folder first; rollback.sh puts that back, but can"
        echo "    not put the package back."
    else
        echo "  - The package is saved first, with pkg create in the backup folder, and"
        echo "    rollback.sh puts it back with pkg add. Then it is removed (pkg delete"
        echo "    maia)."
        if [ "$pkg_locked" = 1 ]; then
            echo "  - It is locked (pkg lock), and stays locked while packages are installed,"
            echo "    so that pkg leaves it alone; it is unlocked to be removed. rollback.sh"
            echo "    locks it again."
        else
            echo "  - It is locked (pkg lock) while packages are installed, so that pkg leaves"
            echo "    it alone, and unlocked to be removed."
        fi
        if [ -n "$pkg_deps_missing" ]; then
            echo "  - It depends on packages that are not installed: $pkg_deps_missing."
            echo "    Unlocked, pkg install could remove it for that, as it can not install"
            echo "    them next to what is installed; locked, it is left alone."
        fi
    fi
    echo "  - The FreeBSD port and package (security/maia) no longer exist: they were"
    echo "    removed from the ports tree, so the package can not be installed again"
    echo "    from a repository, and pkg upgrade will not update Maia."
    echo "  - From now on Maia is updated from its source tree, by running its"
    echo "    installer (or upgrade/maia-upgrade.sh) from a newer one."
    if [ "$pkg_gone" = 1 ]; then
        echo "  - Which packages it depended on is not known any more: pkg autoremove may"
        echo "    offer to remove some that maiad and the scripts use. Check its list"
        echo "    before saying yes to it."
    else
        echo "  - The $pkg_deps_count packages it depends on, Postfix, ClamAV and SpamAssassin"
        echo "    among them, are marked as wanted (pkg set -A 0), so that pkg autoremove"
        echo "    does not remove them with it$( [ -n "$pkg_deps_missing" ] && echo ' (those installed)')."
    fi
    echo "  - The packages this version of maiad and its scripts need are installed"
    echo "    with pkg install (freebsd/scripts/scanner-packages.sh); that can upgrade"
    echo "    packages already installed. No database server is installed."
    echo "  - Its files move to where 1.05 has them, and a link is left at each old place:"
    echo "      $pkg_old_conf -> $conf_dir"
    echo "      $pkg_old_share -> /usr/local/share/maia-mailguard"
    echo "    The configuration files keep what they say. The .bak and .dist files"
    echo "    go to the backup folder."
    if [ -d "$pkg_old_web" ] && [ "$role_web" = 0 ]; then
        echo "  - Its web interface, $pkg_old_web, is not used on this host: it goes with"
        echo "    the package (anything left there is kept in the backup folder)."
    fi
    echo "  - maiad keeps its place, the vscan account and /var/maiad."
    echo "    pkg may say to remove the vscan account by hand: don't, maiad still uses it."
    if [ "$role_scan" = 1 ] && [ "$pkg_gone" = 0 ]; then
        echo "  - The new maiad is started on the configuration it had. If it does not"
        echo "    answer, the upgrade offers to put $pkg_label back."
    elif [ "$role_scan" = 1 ]; then
        echo "  - The new maiad is started on the configuration it had."
    fi
}

# package_save: before anything is installed, the package saved with pkg
# create, its folders copied to the backup folder, and the packages it
# depends on marked as wanted (a locked one is unlocked for that, and locked
# again). The package is locked, if it is not, until package_remove: the
# backup folder records how it was (maia-locked, or maia-lock-added), for
# rollback.sh. Of a package pkg has removed, only what it left in its
# folders is copied.
pkg_saved=0
package_save() {
    make_backup
    stage "Saving $pkg_label"
    if [ "$pkg_gone" = 0 ]; then
        if pkg create -o "$backup" maia >/dev/null && ls "$backup"/maia-*.pkg >/dev/null 2>&1; then
            ok "saved as $(ls "$backup"/maia-*.pkg)"
        else
            rm -rf "$backup"; backup_made=0
            fail "pkg create could not save the package: nothing was changed"
            return 1
        fi
    fi
    # everything in its folders, as it is now
    for d in "$pkg_old_conf" "$pkg_old_share" "$pkg_old_web"; do
        if [ -d "$d" ] && [ ! -L "$d" ]; then
            mkdir -p "$backup/files$(dirname "$d")"
            cp -Rp "$d" "$backup/files$d"
            echo "$d" >>"$backup/dirs.txt"
        fi
    done
    ok "its folders are copied to $backup/files"
    [ "$pkg_gone" = 1 ] && { pkg_saved=1; return 0; }
    # what it depends on stays: each one installed only for the package is
    # marked as wanted (the list is in the backup folder)
    : >"$backup/packages-marked.txt"
    for dep in $(pkg query '%dn' maia); do
        if [ "$(pkg query '%a' "$dep" 2>/dev/null)" = 1 ]; then
            _relock=0
            [ "$(pkg query '%k' "$dep")" = 1 ] && pkg unlock -y "$dep" >/dev/null && _relock=1
            pkg set -y -A 0 "$dep" </dev/null >/dev/null && echo "$dep" >>"$backup/packages-marked.txt"
            [ "$_relock" = 1 ] && pkg lock -y "$dep" >/dev/null
        fi
    done
    ok "the $pkg_deps_count packages it depends on are marked as wanted ($(wc -l <"$backup/packages-marked.txt" | tr -d ' ') of them had been installed only for it)"
    if [ "$(pkg query '%k' maia)" = 1 ]; then
        : >"$backup/maia-locked"
        ok "it is locked, and stays so while packages are installed (rollback.sh locks it again)"
    elif pkg lock -y maia >/dev/null; then
        : >"$backup/maia-lock-added"
        ok "it is locked while packages are installed, so that pkg leaves it alone"
    else
        warn "it could not be locked: pkg install may remove it (it is saved)"
    fi
    pkg_saved=1
    return 0
}

# package_remove: removes the package, unless pkg install has, and moves its
# configuration to the 1.05 places, leaving links.
package_remove() {
    if pkg info -e maia; then
        stage "Removing $pkg_label"
        pkg unlock -y maia >/dev/null 2>&1
        if ! pkg delete -y maia; then
            fail "pkg delete maia failed"
            return 1
        fi
        ok "$pkg_label is removed"
    elif [ "$pkg_gone" = 0 ]; then
        ok "pkg install removed $pkg_label already (it is saved in $backup)"
    fi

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
    # (Where pkg removed the package, the templates left are the changed ones:
    # it deleted those like their .dist, and the .dist too.)
    for f in "$backup/files$pkg_old_conf"/templates/*.tpl; do
        [ -f "$f" ] || continue
        if [ "$pkg_gone" = 1 ] || { [ -f "$f.dist" ] && ! cmp -s "$f" "$f.dist"; }; then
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
