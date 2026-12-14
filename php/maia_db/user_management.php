<?php
    /*
     * who_am_i(): Returns a string describing the effective user, and the
     *             administrator (if the admin is impersonating a user).
     */
function who_am_i($uid, $euid)
{
    global $lang;

    $fake_user = get_user_name($euid);
    if ($uid != $euid) {
          $real_user = get_user_name($uid);
        if (is_a_domain_default_user($euid)) {
            if (is_system_default_user($euid)) {
                $i_am = $lang['text_banner_system_user'];
            } else {
                $i_am = sprintf($lang['text_banner_domain_user'], $fake_user);
            }
        } else {
            $i_am = sprintf($lang['text_banner_administrator'], $real_user, $fake_user);
        }
    } else {
        $i_am = sprintf($lang['text_banner_user'], $fake_user);
    }
        return ($i_am);
}


    /*
     * ok_to_impersonate(): Returns true if user $uid is allowed to
     *                      impersonate user $euid, false otherwise.
     *                      Note that this is only used to determine
     *                      whether the impersonator should be allowed
     *                      to view and administer the user's mail
     *                      items.  This test is not necessary for
     *                      adjusting a user's settings.
     */
function ok_to_impersonate($euid, $uid)
{
    global $dbh;

    // It's harmless to impersonate yourself ;)
    if (($euid == $uid) && ($euid > 0) && ($uid > 0)) {
        return true;
    } else {

        // Domain default users can be impersonated by admins
        // responsible for those domains, and the superadmin.
        // Only the superadmin can impersonate the system default
        // user (@.).
        if (is_a_domain_default_user($euid) || get_config_value("enable_privacy_invasion") == "Y") {

            if (is_superadmin($uid)) {
                  return true;
            } else {
                if (is_a_domain_default_user($euid)) {
                    $domain_id = get_domain_id(get_user_name($euid));
                      return (is_admin_for_domain($uid, $domain_id));
                } else if (!is_superadmin($euid)) {

                    $sth = $dbh->prepare("SELECT email FROM users WHERE maia_user_id = ?");
                    $sth->execute(array($euid));

		    while ($row = $sth->fetch(PDO::FETCH_ASSOC)) {
                        $domain_id = get_domain_id("@" . get_domain_from_email($row["email"]));
                        if (is_admin_for_domain($uid, $domain_id)) {
                              return true;
                        }
                    }

                    return false;

                } else {
                    return false;
                }
            }
                // Impersonating other users is an invasion of privacy,
                // even for administrators, unless explicitly overridden above.
        } else {
            return false;
        }
    }
}


    /*
     * may_act_as(): Returns true if user $uid may act as user $euid:
     *               see and change $euid's settings, addresses and
     *               allow/block list as $euid. Whether $uid may also
     *               read $euid's mail is ok_to_impersonate()'s to say.
     *
     *               Everyone may act as themselves, and the superadmin
     *               as anyone. A domain administrator may act as the
     *               default user of a domain they administer, and as an
     *               ordinary user with an address in one of their
     *               domains: not as the system default user, another
     *               administrator or the superadmin, whose login and
     *               password the settings page would let them change.
     *               Nobody else may act as anyone.
     */
function may_act_as($uid, $euid)
{
    global $dbh;

    if ($uid < 1 || $euid < 1) {
        return false;
    }
    if ($euid == $uid) {
        return true;
    }
    $level = get_user_level($uid);
    if ($level == "S") {
        return true;
    }
    if ($level != "A") {
        return false;
    }

    $sth = $dbh->prepare("SELECT user_name, user_level FROM maia_users WHERE id = ?");
    $sth->execute(array($euid));
    if (!($row = $sth->fetch(PDO::FETCH_ASSOC))) {
        return false;
    }
    if ($row["user_name"] == "@.") {
        return false;
    }
    if (substr($row["user_name"], 0, 1) == "@") {
        return is_admin_for_domain($uid, get_domain_id($row["user_name"]));
    }
    if ($row["user_level"] != "U") {
        return false;
    }

    $sth = $dbh->prepare("SELECT email FROM users WHERE maia_user_id = ?");
    $sth->execute(array($euid));
    while ($row = $sth->fetch(PDO::FETCH_ASSOC)) {
        $domain_id = get_domain_id("@" . get_domain_from_email($row["email"]));
        if (is_admin_for_domain($uid, $domain_id)) {
            return true;
        }
    }
    return false;
}


    /*
     * get_user_name(): Returns the name of the specified user.  For
     *                  auto-created accounts, this will be the same
     *                  as the user's e-mail address, until the user
     *                  finally logs in.
     */
function get_user_name($uid)
{
    global $dbh;

    $user_name = "Unknown";
    $sth = $dbh->prepare("SELECT user_name FROM maia_users WHERE id = ?");
    $sth->execute([$uid]);

    while ($row = $sth->fetch(PDO::FETCH_ASSOC)) {
        $user_name = $row["user_name"];
    }

    return $user_name;
}


    /*
     * get_user_id(): Looks up the Maia ID of the specified user
     *                by name. Renames database entry from $email
     *                to $user_name if $user_name is not found
     *                and $email is found.
     */
function get_user_id($user_name, $email)
{
    global $dbh;

    $sth = $dbh->prepare(
        "SELECT id FROM maia_users " .
              "WHERE user_name = ?"
    );
    $sth->execute(array($user_name));

    // Try to look the user up by name first.
    if ($row = $sth->fetch()) {

        $uid = $row["id"];

    } else {


        // Now try looking the user up by e-mail address,
        // in case the user was "auto-created".
        $res = $sth->execute(array($email));

        if ($row = $sth->fetch()) {
            $uid = $row["id"];

            // Set the user's proper name in the database
            // record, to speed up future lookups.
            $sth = $dbh->prepare(
                "UPDATE maia_users SET user_name = ? " .
                     "WHERE id = ?"
            );
            $sth->execute(array($user_name, $uid));

        } else {

            // Not found!
            $uid = 0;

        }
    }

    return $uid;
}


    /*
     * get_user_level(): Returns the user's privilege level,
     *                   one of:
     *
     *                   'U' : User
     *                   'A' : Domain Administrator
     *                   'S' : Superadministrator
     */
function get_user_level($uid)
{
    global $dbh;

    $sth = $dbh->prepare(
        "SELECT user_level FROM maia_users " .
              "WHERE id = ?"
    );

    $sth->execute(array($uid));

    $user_level = "U";
    if ($row = $sth->fetch()) {
        $user_level = $row["user_level"];
    }

    return $user_level;
}

    /*
      * add_user(): Creates a new user record, based on a new e-mail
      *             address and user name.
      */
function add_user($user_name, $email)
{
    global $dbh;
    global $logger;

    // get domain default if available....
    $domain = get_domain_from_email($email);
    $domain_id = get_user_id("@" . $domain, "@" . $domain);
    if ($domain_id != 0) {
        $domain_defaults = get_maia_user_row($domain_id);
    } else {
        $domain_defaults = get_maia_user_row(get_user_id("@.", "@."));
    }


    // Add an entry to the maia_users table
    $sth = $dbh->prepare(
        "INSERT INTO maia_users (user_name, reminders, charts, language, auto_whitelist, " .
              "items_per_page, theme_id, quarantine_digest_interval, truncate_subject, truncate_email, spamtrap) " .
              "VALUES (?,?,?,?,?,?,?,?,?,?,'N')"
    );
    $res = $sth->execute(
        array($user_name,
             $domain_defaults["reminders"],
             $domain_defaults["charts"],
             $domain_defaults["language"],
             $domain_defaults["auto_whitelist"],
             $domain_defaults["items_per_page"],
             $domain_defaults["theme_id"],
             $domain_defaults["quarantine_digest_interval"],
             $domain_defaults["truncate_subject"],
             $domain_defaults["truncate_email"])
    );
    
    // Get the UID of this new record
    $sth = $dbh->prepare("SELECT id FROM maia_users WHERE user_name = ?");
    $res = $sth->execute(array($user_name));

    if ($row = $sth->fetch()) {
        $uid = $row["id"];
    }

    // Link this e-mail address to this user
    $email_id = add_email_address_to_user($uid, $email);

    // Make this e-mail address the user's primary address
    set_primary_email($uid, $email_id);

    return $uid;
}


    /*
     * transfer_email_address_to_user(): Transfers an e-mail address
     *                                   from one user to another.
     */
function transfer_email_address_to_user($old_owner_id, $new_owner_id, $email)
{
    global $dbh;

    // Link the e-mail address to the new owner
    $sth = $dbh->prepare("UPDATE users SET maia_user_id = ? WHERE email = ?");
    $sth->execute(array($new_owner_id, $email));

    // If the old owner has no other e-mail addresses, merge
    // the old owner's assets into the new owner's account
    // and delete the old owner.
    $sth = $dbh->prepare("SELECT id FROM users WHERE maia_user_id = ?");
    $res = $sth->execute(array($old_owner_id));

    if (!$sth->fetch()) {
        transfer_mail_to_user($old_owner_id, $new_owner_id);
        transfer_wblist_to_user($old_owner_id, $new_owner_id);
        transfer_domain_admin_to_user($old_owner_id, $new_owner_id);
        transfer_stats_to_user($old_owner_id, $new_owner_id);
           update_mail_stats($new_owner_id, "suspected_ham");
           update_mail_stats($new_owner_id, "suspected_spam");
        delete_user($old_owner_id);
    }
}


    /*
     * transfer_stats_to_user(): Merges one user's mail statistics
     *                           into another's.
     */
function transfer_stats_to_user($old_owner_id, $new_owner_id)
{
    global $dbh;

    $sth = $dbh->prepare("SELECT * FROM maia_stats WHERE user_id = ?");
    $sth->execute(array($old_owner_id));
    if (!($old = $sth->fetch())) {
        return;
    }
    // Each kind in one UPDATE (stats_merge()): what maiad adds to the new
    // owner's statistics meanwhile is kept, and a kind the new owner had
    // none of takes the old owner's numbers as they are (its smallest size
    // and oldest date were left at 0 and empty before).
    foreach (array("ham", "wl", "bl", "fp", "fn", "spam", "virus", "bad_header", "banned_file", "oversized") as $kind) {
        $add = array("items" => $old["total_" . $kind . "_items"],
                     "total_size" => $old["total_" . $kind . "_size"],
                     "oldest" => $old["oldest_" . $kind . "_date"],
                     "newest" => $old["newest_" . $kind . "_date"],
                     "smallest" => $old["smallest_" . $kind . "_size"],
                     "largest" => $old["largest_" . $kind . "_size"]);
        if (array_key_exists("total_" . $kind . "_score", $old)) {
            $add["total_score"] = $old["total_" . $kind . "_score"];
            $add["lowest"] = $old["lowest_" . $kind . "_score"];
            $add["highest"] = $old["highest_" . $kind . "_score"];
        }
        stats_merge($new_owner_id, $kind, $add);
    }
}

    /*
     * drop_rows_new_owner_has(): Before one user's rows in a table are
     *                            handed to another, deletes those the other
     *                            user already has a row for: the same
     *                            message, the same sender on the
     *                            allow/block list, the same domain. The
     *                            table's primary key allows only one each,
     *                            so handing them over as well would fail
     *                            halfway through the merge. The new owner's
     *                            row is the one kept.
     */
function drop_rows_new_owner_has($table, $owner_column, $key_column, $old_owner_id, $new_owner_id)
{
    global $dbh;

    $sth = $dbh->prepare("SELECT " . $key_column . " FROM " . $table . " WHERE " . $owner_column . " = ?");
    $sth->execute(array($new_owner_id));
    $has = array();
    while (($key = $sth->fetchColumn()) !== false) {
        $has[(string) $key] = true;
    }
    $sth->closeCursor();
    if (!$has) {
        return;
    }
    $sth->execute(array($old_owner_id));
    $shared = array();
    while (($key = $sth->fetchColumn()) !== false) {
        if (isset($has[(string) $key])) {
            $shared[] = $key;
        }
    }
    $sth->closeCursor();
    $del = $dbh->prepare("DELETE FROM " . $table . " WHERE " . $owner_column . " = ? AND " . $key_column . " = ?");
    foreach ($shared as $key) {
        $del->execute(array($old_owner_id, $key));
    }
}


    /*
     * transfer_domain_admin_to_user(): Transfer domain administration
     *                                  privileges from one user to another.
     */
function transfer_domain_admin_to_user($old_owner_id, $new_owner_id)
{
    global $dbh;

    drop_rows_new_owner_has("maia_domain_admins", "admin_id", "domain_id", $old_owner_id, $new_owner_id);
    $sth = $dbh->prepare("UPDATE maia_domain_admins SET admin_id = ? WHERE admin_id = ?");
    $sth->execute(array($new_owner_id, $old_owner_id));

}


    /*
    * transfer_wblist_to_user(): Merge one user's whitelist and blacklist
    *                            into another's.
    */
function transfer_wblist_to_user($old_owner_id, $new_owner_id)
{
    global $dbh;

    drop_rows_new_owner_has("wblist", "rid", "sid", $old_owner_id, $new_owner_id);
    $sth = $dbh->prepare("UPDATE wblist SET rid = ? WHERE rid = ?");
    $sth->execute(array($new_owner_id, $old_owner_id));

}


    /*
    * transfer_mail_to_user(): Transfer one user's e-mail assets (quarantine
    *                          and ham cache) to another.
    */
function transfer_mail_to_user($old_owner_id, $new_owner_id)
{
    global $dbh;

    drop_rows_new_owner_has("maia_mail_recipients", "recipient_id", "mail_id", $old_owner_id, $new_owner_id);
    $sth = $dbh->prepare("UPDATE maia_mail_recipients SET recipient_id = ? WHERE recipient_id = ?");
    $sth->execute(array($new_owner_id, $old_owner_id));
}


    /*
    * delete_user(): Deletes a user and all of his assets.
    */
function delete_user($uid)
{
    global $dbh;

    // Delete any e-mail addresses this user owns
    delete_user_email_addresses($uid);

    // Delete the user's statistics, and their history
    $sth = $dbh->prepare("DELETE FROM maia_stats WHERE user_id = ?");
    $sth->execute(array($uid));
    $sth = $dbh->prepare("DELETE FROM maia_stats_history WHERE user_id = ?");
    $sth->execute(array($uid));

    // Delete the user's white/blacklist entries
    delete_user_wb_entries($uid);

    // Delete the user's domain admin records
    $sth = $dbh->prepare("DELETE FROM maia_domain_admins WHERE admin_id = ?");
    $sth->execute(array($uid));

    // Delete the user's mail references
    delete_user_mail_references($uid);

    // Delete the user's record itself
    $sth = $dbh->prepare("DELETE FROM maia_users WHERE id = ?");
    $sth->execute(array($uid));

}

    /*
    * is_system_default_user(): Returns true if the given user
    *                           is the system's pseudo-user.
    */
function is_system_default_user($uid)
{
    return (get_user_name($uid) == "@.");
}


    /*
    * is_a_domain_default_user(): Returns true if the given user
    *                             is a domain-class pseudo-user.
    */
function is_a_domain_default_user($uid)
{
    $user_name = get_user_name($uid);
    return ($user_name[0] == "@");
}

    /*
    * add_address_to_user(): Add a address to the users table
    *
    */
function add_address_to_user($policy_id, $address, $uid, $domain_id)
{
    global $dbh;
    $priority = get_email_address_priority($address);
    $sth = $dbh->prepare("INSERT INTO users (policy_id, email, priority, maia_user_id, maia_domain_id) VALUES (?,?,?,?,?)");
    $sth->execute(array($policy_id, $address, $priority, $uid, $domain_id));

    $sth = $dbh->prepare("SELECT id FROM users WHERE email = ?");
    $res = $sth->execute(array($address));

    if ($row = $sth->fetch()) {
        $email_id = $row["id"];
    } else {
        $email_id = 0;
    }

    return $email_id;
}


    /*
    * add_email_address_to_user(): Links a new e-mail address to the
    *                              specified user's account.
    */
function add_email_address_to_user($uid, $email)
{
    global $dbh;

    // Add a new policy for this user
    $policy_id = add_policy($email);

    // Add the user's e-mail address to the amavisd users table
    $new_address_id = add_address_to_user($policy_id, $email, $uid, 0);
    return $new_address_id;
}


    /*
    * get_primary_email_id(): Returns the ID of the specified user's
    *                         primary e-mail address.
    */
function get_primary_email_id($user_id)
{
    global $dbh;

    $email_id = 0;
    $sth = $dbh->prepare("SELECT primary_email_id FROM maia_users WHERE id = ?");
    $sth->execute(array($user_id));
    if ($row = $sth->fetch()) {
        $email_id = $row["primary_email_id"];
    }

    return $email_id;
}


    /*
    * set_primary_email(): Registers the specified e-mail address
    *                      as the specified user's primary address.
    */
function set_primary_email($user_id, $email_id)
{
    global $dbh;

    $sth = $dbh->prepare("UPDATE maia_users SET primary_email_id = ? WHERE id = ?");
    $sth->execute(array($email_id, $user_id));

}



    /*
    * get_display_language(): Determine which language to use for
    *                         HTML display purposes.  User-specified
    *                         choices are preferred, but the default
    *                         language (specified in config.php) will
    *                         be used if no other language is
    *                         specified.
    */
function get_display_language($user_id)
{
    global $dbh;
    global $default_display_language;

    if (isset($_SESSION["display_language"])) {
        $display_language = trim($_SESSION["display_language"]);
    } else {
        $sth = $dbh->prepare("SELECT language FROM maia_users WHERE id = ?");
        $sth->execute(array($user_id));

        if ($row = $sth->fetch()) {
               $display_language = strtolower($row["language"]);
               $_SESSION["display_language"] = $display_language;
        } else {
            $display_language = $default_display_language;
        }
    }

    // Pages load the files of this language: only a language Maia has
    // (any other code made every page stop with an error).
    return language_or_default($display_language);
}


    /*
    * get_user_value(): Returns a value corresponding to a single
    *                   key from a user's personal settings.  This
    *                   is a convenient way to read one configuration
    *                   setting, but if multiple configuration settings
    *                   are required, it becomes more efficient to use
    *                   a manual query, rather than calling this
    *                   function repeatedly.
    */
function get_user_value($user_id, $key)
{
    global $dbh;

    $sth = $dbh->prepare("SELECT " . $key . " FROM maia_users WHERE id = ?");
    $sth->execute(array($user_id));
    
    if ($row = $sth->fetch()) {
        $value = $row[$key];
    }
    return $value;
}

    /*
    * get_maia_user_row(): Returns a hash corresponding to a user's personal settings.
    *                      Call this to get all values in a user's config.
    */
function get_maia_user_row($user_id)
{
    global $dbh;

    $sth = $dbh->prepare("SELECT * FROM maia_users WHERE id = ? LIMIT 1");
    $sth->execute(array($user_id));

    if ($row = $sth->fetch()) {
        $value = $row;
    }

    return $value;
}

