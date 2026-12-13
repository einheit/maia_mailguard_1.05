<?php


    /*
     * stats_row(): Makes sure the account has its row in maia_stats, which
     *              holds its statistics: every count 0 and the dates empty
     *              until something is added. Two pages (or a page and
     *              maiad) can make it at the same moment; the INSERT that
     *              comes second is refused, as user_id is the table's key,
     *              and the row is there all the same.
     */
function stats_row($user_id)
{
    global $dbh;

    $sth = $dbh->prepare("SELECT user_id FROM maia_stats WHERE user_id = ?");
    $sth->execute(array($user_id));
    if ($sth->fetch()) {
        return;
    }
    try {
        $sth = $dbh->prepare("INSERT INTO maia_stats (user_id) VALUES (?)");
        $sth->execute(array($user_id));
    } catch (PDOException $e) {
        $sth = $dbh->prepare("SELECT user_id FROM maia_stats WHERE user_id = ?");
        $sth->execute(array($user_id));
        if (!$sth->fetch()) {
            throw $e;   // not made by someone else: a real error
        }
    }
}


    /*
     * stats_merge(): Adds items to an account's statistics of one kind
     *                (ham, spam, fp, fn, virus, ...): $add gives their
     *                number (items), total_size, oldest and newest date,
     *                smallest and largest size and, for the kinds with a
     *                score, total_score, lowest and highest. One item is
     *                one of each; another account's statistics of that
     *                kind are merged the same way.
     *
     *                One UPDATE does it, so that what maiad or another page
     *                adds at the same time is not lost, as it was when the
     *                numbers were read first and new ones written back.
     *                Where the account has none of the kind yet, the items
     *                added give every column. The count is set last:
     *                MySQL gives a later column the value an earlier one
     *                has just been set to, PostgreSQL the old one, and no
     *                other column here reads one set before it.
     */
function stats_merge($user_id, $kind, $add)
{
    global $dbh;

    if (empty($add['items'])) {
        return;
    }
    $first = "total_" . $kind . "_items = 0";
    $set = array("total_" . $kind . "_size = CASE WHEN $first THEN ? ELSE total_" . $kind . "_size + ? END");
    $args = array($add['total_size'], $add['total_size']);
    $dates = array("oldest" => ">", "newest" => "<");
    foreach ($dates as $end => $later) {
        if (isset($add[$end]) && $add[$end] !== "") {
            $column = $end . "_" . $kind . "_date";
            $set[] = "$column = CASE WHEN $first OR $column IS NULL OR $column $later ? THEN ? ELSE $column END";
            array_push($args, $add[$end], $add[$end]);
        }
    }
    $ends = array("smallest_" . $kind . "_size" => array("smallest", ">"),
                  "largest_" . $kind . "_size" => array("largest", "<"));
    if (in_array($kind, array("suspected_ham", "ham", "suspected_spam", "spam", "fp", "fn"))) {
        $set[] = "total_" . $kind . "_score = CASE WHEN $first THEN ? ELSE total_" . $kind . "_score + ? END";
        array_push($args, $add['total_score'], $add['total_score']);
        $ends["lowest_" . $kind . "_score"] = array("lowest", ">");
        $ends["highest_" . $kind . "_score"] = array("highest", "<");
    }
    foreach ($ends as $column => $end) {
        $set[] = "$column = CASE WHEN $first OR $column " . $end[1] . " ? THEN ? ELSE $column END";
        array_push($args, $add[$end[0]], $add[$end[0]]);
    }
    $set[] = "total_" . $kind . "_items = total_" . $kind . "_items + ?";
    $args[] = $add['items'];
    $args[] = $user_id;

    stats_row($user_id);
    $sth = $dbh->prepare("UPDATE maia_stats SET " . implode(", ", $set) . " WHERE user_id = ?");
    $sth->execute($args);
}



    /*
     * update_mail_stats(): Recalculate the statistics of the specified
     *                      type (suspected spam/ham), to ensure their
     *                      integrity after items of this type have been
     *                      deleted.
     */
function update_mail_stats($user_id, $type)
{
    global $dbh;

    if ($type == "suspected_spam") {
        $token = "AND maia_mail_recipients.type IN ('S','P') ";
    } elseif ($type == "suspected_ham") {
        $token = "AND maia_mail_recipients.type = 'H' ";
    } else {
        $token = "AND maia_mail_recipients.type = '' "; // shouldn't even be valid
    }

    if (!empty($token)) {

        $sth = $dbh->prepare(
            "SELECT MIN(received_date) AS mindate, " .
                         "MAX(received_date) AS maxdate, " .
                         "MIN(score) AS minscore, " .
                         "MAX(score) AS maxscore, " .
                         "SUM(score) AS totalscore, " .
                         "MIN(size) AS minsize, " .
                         "MAX(size) AS maxsize, " .
                         "SUM(size) AS totalsize, " .
                         "COUNT(id) AS items " .
                  "FROM maia_mail, maia_mail_recipients " .
                  "WHERE maia_mail.id = maia_mail_recipients.mail_id " .
                  $token .
                  "AND maia_mail_recipients.recipient_id = ?"
        );
        $res = $sth->execute(array($user_id));
        sql_check($sth, "update_mail_stats", $res);

        if ($row = $sth->fetch()) {

            // (the row first: made here at the same moment as elsewhere,
            // it was made twice and the second INSERT refused)
            stats_row($user_id);
            $updatesth = $dbh->prepare(
                "UPDATE maia_stats SET oldest_" . $type . "_date = ?, " .
                                              "newest_" . $type . "_date = ?, " .
                                              "lowest_" . $type . "_score = ?, " .
                                              "highest_" . $type . "_score = ?, " .
                                              "total_" . $type . "_score = ?, " .
                                              "smallest_" . $type . "_size = ?, " .
                                              "largest_" . $type . "_size = ?, " .
                                              "total_" . $type . "_size = ?, " .
                                              "total_" . $type . "_items = ? " .
                        "WHERE user_id = ?"
            );
            $updatesth->execute(
                array($row["mindate"],
                                         $row["maxdate"],
                                         (isset($row["minscore"]) ? $row["minscore"] : 0),
                                         (isset($row["maxscore"]) ? $row["maxscore"] : 0),
                                         (isset($row["totalscore"]) ? $row["totalscore"] : 0),
                                         (isset($row["minsize"]) ? $row["minsize"] : 0),
                                         (isset($row["maxsize"]) ? $row["maxsize"] : 0),
                                         (isset($row["totalsize"]) ? $row["totalsize"] : 0),
                                         (isset($row["items"]) ? $row["items"] : 0),
                                         $user_id)
            );
              sql_check($sth, "update_mail_stats", $updatesth);
        }
    }
}


    /*
     * record_mail_stats(): Recalculate the specified users' stats records
     *                      for items of the specified (static) type, after
     *                      suspected [spam|ham] is confirmed.
     */
function record_mail_stats($euid, $mail_ids, $type)
{
    global $dbh;
    foreach ((array)$mail_ids as $mail_id) {
        $sth = $dbh->prepare(
            "SELECT received_date, size, score " .
                "FROM maia_mail WHERE id = ?"
        );
        $res = $sth->execute(array($mail_id));

        if ($row = $sth->fetch()) {
            $mail_score = (isset($row["score"]) ? $row["score"] : 0);
            stats_merge(
                $euid, $type, array("items" => 1,
                                    "total_size" => $row["size"],
                                    "oldest" => $row["received_date"],
                                    "newest" => $row["received_date"],
                                    "smallest" => $row["size"],
                                    "largest" => $row["size"],
                                    "total_score" => $mail_score,
                                    "lowest" => $mail_score,
                                    "highest" => $mail_score)
            );
        }
    }
}

    /*
     *  function count_cache_items($euid) returns an
     *      array of item counts for a given user
     *  Combines type 'P' labeled with type 'S' quarantined suspected spam
     */
function count_cache_items($euid) 
{
    if ($euid == 0) {
        return array(); // at some time, we may want to return the total count,
                      // but the current desert_sand theme calls this during
                      // login.php, and that could be an expensive query.
    }
    global $dbh;
    $sth = $dbh->prepare(
        "SELECT type,
                          COUNT(mail_id) AS qcount,
                          MAX(mail_id) AS maxid
                   FROM maia_mail_recipients
                   WHERE recipient_id = ?
                   GROUP BY type"
    );
    $sth->execute(array($euid));
    static $results = array();
    if (empty($results)) {  // cached if called multiple times in one page load.
        while ($row = $sth->fetch()) {
            $results[$row['type']] = array('count' => $row['qcount'],
                                           'max'   => $row['maxid']);
        }
    }

    if (array_key_exists('P', $results)) { //need to combine/transfer to type  'S'
        if (array_key_exists('S', $results)) {
            $results['S']['count'] += $results['P']['count'];
            $results['S']['max'] = max($results['P']['max'], $results['S']['max']);
        } else {
            $results['S'] = array('count' => $results['P']['count'],
                                  'max'   => $results['P']['max']);
        }
        unset($results['P']);
    }

    return $results;
}


    /*
     * mail_list_types(): The names of the mail lists, as used in the
     *                    cache_type parameter of list-cache.php and
     *                    view.php.
     */
function mail_list_types()
{
    return array("ham", "spam", "virus", "attachment", "header");
}


    /*
     * count_total_mail(): Returns the total number of mail items received
     *                     by the specified user, or by all users if $user_id == 0.
     */
function count_total_mail($user_id)
{
    global $dbh;

    $sth = $dbh->prepare(
        "SELECT enable_false_negative_management, " .
                     "enable_virus_scanning, enable_spam_filtering, " .
                     "enable_bad_header_checking, enable_banned_files_checking " .
              "FROM maia_config WHERE id = 0"
    );
    $sth->execute();

    if ($row = $sth->fetch()) {
        $enable_false_negative_management = ($row["enable_false_negative_management"] == 'Y');
        $enable_virus_scanning = ($row["enable_virus_scanning"] == 'Y');
        $enable_spam_filtering = ($row["enable_spam_filtering"] == 'Y');
        $enable_bad_header_checking = ($row["enable_bad_header_checking"] == 'Y');
        $enable_banned_files_checking = ($row["enable_banned_files_checking"] == 'Y');
    }

    if ($user_id > 0) {
        $prefix = "SELECT (";
        $suffix = " WHERE user_id = ?";
    } else {
        $prefix = "SELECT SUM(";
        $suffix = "";
    }
    $select = $prefix . "total_ham_items + " .
                  "total_wl_items + " .
                        "total_bl_items";
    if ($enable_spam_filtering) {
        $select .= " + total_fp_items" .
                   " + total_suspected_spam_items" .
                   " + total_spam_items";
        if ($enable_false_negative_management) {
            $select .= " + total_suspected_ham_items" .
                       " + total_fn_items";
        }
    }
    if ($enable_virus_scanning) {
        $select .= " + total_virus_items";
    }
    if ($enable_bad_header_checking) {
        $select .= " + total_bad_header_items";
    }
    if ($enable_banned_files_checking) {
        $select .= " + total_banned_file_items";
    }
        $select .= ") AS count FROM maia_stats" . $suffix;
        $sth = $dbh->prepare($select);

    if ($user_id > 0) {
        $sth->execute(array($user_id));
    } else {
        $sth->execute();
    }
        $count = 0;
    if ($row = $sth->fetch()) {
        $count = $row["count"];
    }

        return $count;
}


    /*
     * count_item_days(): Returns the number of days between the oldest and
     *                    newest mail item of the specified type received by
     *                    the specified user, or all users if $user_id == 0.
     *                    $type can be one of:
     *
     *                        "suspected_ham"  : Suspected Ham
     *                        "ham"            : Confirmed Ham
     *                        "suspected_spam" : Suspected Spam
     *                        "spam"           : Confirmed Spam
     *                        "wl"             : Whitelisted Sender
     *                        "bl"             : Blacklisted Sender
     *                        "fp"             : False Positive
     *                        "fn"             : False Negative
     *                        "virus"          : Virus/Malware
     *                        "banned_file"    : Banned File Attachment
     *                        "bad_header"     : Invalid Mail Header
     */
function count_item_days($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare("SELECT oldest_" . $type . "_date AS mindate FROM maia_stats WHERE user_id = ?");
        $res = $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare("SELECT MIN(oldest_" . $type . "_date) AS mindate FROM maia_stats");
        $sth->execute();
    }

    $days = 0.0;
    if ($row = $sth->fetch()) {
        sscanf($row["mindate"], "%d-%d-%d %d:%d:%d", $year, $mon, $day, $hour, $min, $sec);
        $tstamp = mktime($hour, $min, $sec, $mon, $day, $year);
        $days = ((time() - $tstamp) / (24 * 60 * 60));
    }

    return $days;
}


    /*
     * lowest_item_score(): Returns the lowest SpamAssassin score recorded
     *                      for a mail item of the specified type for the
     *                      specified user, or all users if $user_id == 0.
     *                      $type can be one of:
     *
     *                          "suspected_ham"  : Suspected Ham
     *                          "ham"            : Confirmed Ham
     *                          "suspected_spam" : Suspected Spam
     *                          "spam"           : Confirmed Spam
     *                          "fp"             : False Positive
     *                          "fn"             : False Negative
     */
function lowest_item_score($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare(
            "SELECT lowest_" . $type . "_score AS score FROM maia_stats " .
            "WHERE user_id = ? AND lowest_" . $type . "_score > -999"
        );
          $res = $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare(
            "SELECT MIN(lowest_" . $type . "_score) AS score FROM maia_stats " .
                "WHERE lowest_" . $type . "_score > -999"
        );
        $sth->execute();
    }

        $score = 0;
    if ($row = $sth->fetch()) {
        $score = $row["score"];
    }

        return $score;
}


    /*
     * highest_item_score(): Returns the highest SpamAssassin score recorded
     *                       for a mail item of the specified type for the
     *                       specified user, or all users if $user_id == 0.
     *                       $type can be one of:
     *
     *                           "suspected_ham"  : Suspected Ham
     *                           "ham"            : Confirmed Ham
     *                           "suspected_spam" : Suspected Spam
     *                           "spam"           : Confirmed Spam
     *                           "fp"             : False Positive
     *                           "fn"             : False Negative
     */
function highest_item_score($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare(
            "SELECT highest_" . $type . "_score AS score FROM maia_stats " .
            "WHERE user_id = ? AND highest_" . $type . "_score < 999"
        );
          $res = $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare(
            "SELECT MAX(highest_" . $type . "_score) AS score FROM maia_stats " .
                "WHERE highest_" . $type . "_score < 999"
        );
        $sth->execute();
    }

        $score = 0;
    if ($row = $sth->fetch()) {
        $score = $row["score"];
    }

        return $score;
}


    /*
     * total_item_score(): Returns the sum of all SpamAssassin scores
     *                     recorded for a mail item of the specified
     *                     type for the specified user, or all users
     *                     if $user_id == 0.  $type can be one of:
     *
     *                         "suspected_ham"  : Suspected Ham
     *                         "ham"            : Confirmed Ham
     *                         "suspected_spam" : Suspected Spam
     *                         "spam"           : Confirmed Spam
     *                         "fp"             : False Positive
     *                         "fn"             : False Negative
     */
function total_item_score($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare("SELECT total_" . $type . "_score AS score FROM maia_stats WHERE user_id = ?");
        $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare("SELECT SUM(total_" . $type . "_score) AS score FROM maia_stats");
        $sth->execute();
    }

    $score = 0;
    if ($row = $sth->fetch()) {
        $score = $row["score"];
    }

    return $score;
}


    /*
     * smallest_item_size(): Returns the size of the smallest mail item
     *                       of the specified type received by the specified
     *                       user, or all users if $user_id == 0.  $type can
     *                       be one of:
     *
     *                           "suspected_ham"  : Suspected Ham
     *                           "ham"            : Confirmed Ham
     *                           "suspected_spam" : Suspected Spam
     *                           "spam"           : Confirmed Spam
     *                           "wl"             : Whitelisted Sender
     *                           "bl"             : Blacklisted Sender
     *                           "fp"             : False Positive
     *                           "fn"             : False Negative
     *                           "virus"          : Virus/Malware
     *                           "banned_file"    : Banned File Attachment
     *                           "bad_header"     : Invalid Mail Header
     */
function smallest_item_size($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare(
            "SELECT smallest_" . $type . "_size AS size FROM maia_stats WHERE user_id = ? AND smallest_" .
                  $type . "_size > 0"
        );
        $res = $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare(
            "SELECT MIN(smallest_" . $type . "_size) AS size FROM maia_stats WHERE smallest_" . $type .
                  "_size > 0"
        );
        $sth->execute();
    }

    $size = 0;
    if ($row = $sth->fetch()) {
        $size = $row["size"];
    }

    return $size;
}


    /*
     * largest_item_size(): Returns the size of the largest mail item
     *                      of the specified type received by the specified
     *                      user, or all users if $user_id == 0.  $type can
     *                      be one of:
     *
     *                          "suspected_ham"  : Suspected Ham
     *                          "ham"            : Confirmed Ham
     *                          "suspected_spam" : Suspected Spam
     *                          "spam"           : Confirmed Spam
     *                          "wl"             : Whitelisted Sender
     *                          "bl"             : Blacklisted Sender
     *                          "fp"             : False Positive
     *                          "fn"             : False Negative
     *                          "virus"          : Virus/Malware
     *                          "banned_file"    : Banned File Attachment
     *                          "bad_header"     : Invalid Mail Header
     */
function largest_item_size($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare("SELECT largest_" . $type . "_size AS size FROM maia_stats WHERE user_id = ?");
        $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare("SELECT MAX(largest_" . $type . "_size) AS size FROM maia_stats");
        $sth->execute();
    }

    $size = 0;
    if ($row = $sth->fetch()) {
        $size = $row["size"];
    }

    return $size;
}


    /*
     * total_item_size(): Returns the sum of the sizes of all mail items
     *                    of the specified type received by the specified
     *                    user, or all users if $user_id == 0.  $type can
     *                    be one of:
     *
     *                        "suspected_ham"  : Suspected Ham
     *                        "ham"            : Confirmed Ham
     *                        "suspected_spam" : Suspected Spam
     *                        "spam"           : Confirmed Spam
     *                        "wl"             : Whitelisted Sender
     *                        "bl"             : Blacklisted Sender
     *                        "fp"             : False Positive
     *                        "fn"             : False Negative
     *                        "virus"          : Virus/Malware
     *                        "banned_file"    : Banned File Attachment
     *                        "bad_header"     : Invalid Mail Header
     */
function total_item_size($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare("SELECT total_" . $type . "_size AS size FROM maia_stats WHERE user_id = ?");
        $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare("SELECT SUM(total_" . $type . "_size) AS size FROM maia_stats");
        $sth->execute();
    }

    $size = 0;
    if ($row = $sth->fetch()) {
        $size = $row["size"];
    }

    return $size;
}


    /*
     * count_items(): Returns the total number of mail items of the specified
     *                type received by the specified user, or all users if
     *                $user_id == 0.  $type can be one of:
     *
     *                    "suspected_ham"  : Suspected Ham
     *                    "ham"            : Confirmed Ham
     *                    "suspected_spam" : Suspected Spam
     *                    "spam"           : Confirmed Spam
     *                    "wl"             : Whitelisted Sender
     *                    "bl"             : Blacklisted Sender
     *                    "fp"             : False Positive
     *                    "fn"             : False Negative
     *                    "virus"          : Virus/Malware
     *                    "banned_file"    : Banned File Attachment
     *                    "bad_header"     : Invalid Mail Header
     */
function count_items($user_id, $type)
{
    global $dbh;

    if ($user_id > 0) {
        $sth = $dbh->prepare("SELECT total_" . $type . "_items AS count FROM maia_stats WHERE user_id = ?");
        $res = $sth->execute(array($user_id));

    } else {
        $sth = $dbh->prepare("SELECT SUM(total_" . $type . "_items) AS count FROM maia_stats");
        $sth->execute();
    }

    $count = 0;
    if ($row = $sth->fetch()) {
        $count = $row["count"];
    }

    return $count;
}


    /*
     * calculate_ppv(): Calculates the Positive Predictive Value (PPV), which is
      *                  the percentage of Suspected Spam that ultimately becomes
      *                  Confirmed Spam.
      */
function calculate_ppv($spam, $fp)
{
    $total = $spam + $fp;
    if ($total > 0) {
        return ($spam / $total);
    } else {
        return 0;
    }
}


    /*
    * calculate_npv(): Calculates the Negative Predictive Value (NPV), which is
    *                  the percentage of Suspected Ham that ultimately becomes
    *                  Confirmed Ham.
    */
function calculate_npv($ham, $fn)
{
    $total = $ham + $fn;
    if ($total > 0) {
        return ($ham / $total);
    } else {
        return 0;
    }
}


    /*
    * calculate_sensitivity(): Calculates the statistical sensitivity, which is
    *                          the percentage of Confirmed Spam that was properly
    *                          diagnosed as Suspected Spam.
    */
function calculate_sensitivity($spam, $fn)
{
    $total = $spam + $fn;
    if ($total > 0) {
        return ($spam / $total);
    } else {
        return 0;
    }
}


    /*
    * calculate_specificity(): Calculates the statistical specificity, which is
    *                          the percentage of Confirmed Ham that was properly
    *                          diagnosed as Suspected Ham.
    */
function calculate_specificity($ham, $fp)
{
    $total = $ham + $fp;
    if ($total > 0) {
        return ($ham / $total);
    } else {
        return 0;
    }
}


    /*
    * calculate_efficiency(): Calculates the statistical efficiency, which is the
    *                         percentage of the time SpamAssassin diagnosed the
    *                         mail's status correctly.
    */
function calculate_efficiency($spam, $ham, $fp, $fn)
{
    $total = $spam + $ham + $fp + $fn;
    if ($total > 0) {
        return (($spam + $ham) / $total);
    } else {
        return 0;
    }
}


    /*
    * get_filter_stats():
    */
function get_filter_stats($user_id)
{
    global $dbh;

    $enable_false_negative_management = (get_config_value("enable_false_negative_management") == 'Y');
    if ($user_id > 0) {
        $sth = $dbh->prepare(
            "SELECT total_ham_items AS total_ham, " .
                         "total_spam_items AS total_spam, " .
                         "total_fp_items AS total_fp, " .
                         "total_fn_items AS total_fn " .
                  "FROM maia_stats WHERE user_id = ?"
        );
        $res = $sth->execute(array($user_id));
    } else {
        $sth = $dbh->prepare(
            "SELECT SUM(total_ham_items) AS total_ham, " .
                         "SUM(total_spam_items) AS total_spam, " .
                         "SUM(total_fp_items) AS total_fp, " .
                         "SUM(total_fn_items) AS total_fn " .
                  "FROM maia_stats"
        );
        $sth->execute();
    }

    $fp_pct = 0;
    $fn_pct = 0;
    $ppv_pct = 0;
    $npv_pct = 0;
    $sensitivity_pct = 0;
    $specificity_pct = 0;
    $efficiency_pct = 0;
    if ($row = $sth->fetch()) {
        $ham = $row["total_ham"];
        $spam = $row["total_spam"];
        $fp = $row["total_fp"];
        $fn = $row["total_fn"];
        $ppv_pct = calculate_ppv($spam, $fp);
        $specificity_pct = calculate_specificity($ham, $fp);
        if ($enable_false_negative_management) {
              $npv_pct = calculate_npv($ham, $fn);
              $sensitivity_pct = calculate_sensitivity($spam, $fn);
              $efficiency_pct = calculate_efficiency($spam, $ham, $fp, $fn);
            if ($ham + $spam + $fp + $fn > 0) {
                  $fp_pct = $fp / ($ham + $spam + $fp + $fn);
                  $fn_pct = 1 - $efficiency_pct - $fp_pct;
            } else {
                    $fp_pct = 0;
                    $fn_pct = 0;
            }
        } else {
              $npv = 1;
              $sensitivity_pct = 1;
              $efficiency_pct = calculate_efficiency($spam, $ham, $fp, 0);
            if ($ham + $spam + $fp > 0) {
                  $fp_pct = 1 - $efficiency_pct;
            } else {
                    $fp_pct = 0;
            }
                    $fn_pct = 0;
        }
    }

    return array($ppv_pct, $npv_pct, $sensitivity_pct, $specificity_pct,
                      $efficiency_pct, $fp_pct, $fn_pct);
}
