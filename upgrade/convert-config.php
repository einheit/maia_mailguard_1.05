<?php
/*
 * convert-config.php: makes the web interface's config.php for this version
 * from one written before 1.05. upgrade/maia-upgrade.sh runs it; see
 * docs/upgrade.txt.
 *
 *   php convert-config.php TEMPLATE OLD-CONFIG > NEW-CONFIG
 *   php convert-config.php --check CONFIG
 *
 * The first form prints TEMPLATE (this version's config.php template) with
 * the settings of OLD-CONFIG in it, and reports on the standard error what
 * it did:
 *
 * - $maia_sql_dsn, a PEAR DB string before 1.05
 *   ("mysqli://user:password@tcp(host:port)/database"), becomes the PDO one
 *   1.05 connects with ("mysql:host=host;port=port;dbname=database"), and its
 *   account and password become $maia_dbuser and $maia_dbuser_pass. The
 *   string is read as PEAR DB read it: a socket (unix(...)), the account and
 *   password encoded as in a URL (%40 for @), PostgreSQL (pgsql://). No
 *   charset is added: the old connection had none.
 * - Every other setting OLD-CONFIG has (a variable it assigns, or a call such
 *   as date_default_timezone_set()) replaces the template's, as it was
 *   written there, over several lines if it took several.
 * - The settings and other statements of OLD-CONFIG that the template does
 *   not have are added at its end, under a comment, as they were written.
 * - The template's other settings, new in this version, keep their values.
 *
 * It exits 1, having printed nothing, when OLD-CONFIG has no $maia_sql_dsn
 * it can convert.
 *
 * The second form includes CONFIG and connects to the database with it, as
 * the web interface does (php/maia_db.php); it exits 1 if that fails.
 *
 * It reads PHP with PHP's own tokenizer, so that strings, comments and
 * settings over several lines are taken as PHP takes them.
 */

error_reporting(E_ALL);

function fail($message, $status = 1)
{
    fwrite(STDERR, "convert-config.php: $message\n");
    exit($status);
}

function note($message)
{
    fwrite(STDERR, "$message\n");
}

/*
 * The top-level statements of a PHP file: for each, the key it sets (see
 * statement_key()), its text as written and where it is in the file.
 */
function statements($code)
{
    $tokens = token_get_all($code);
    $list = array();
    $offset = 0;
    $n = count($tokens);
    $i = 0;
    $in_php = false;
    while ($i < $n) {
        $t = $tokens[$i];
        $text = is_array($t) ? $t[1] : $t;
        $type = is_array($t) ? $t[0] : null;
        if (!$in_php) {
            if ($type === T_OPEN_TAG) {
                $in_php = true;
            }
            $offset += strlen($text);
            $i++;
            continue;
        }
        if ($type === T_CLOSE_TAG) {
            $in_php = false;
            $offset += strlen($text);
            $i++;
            continue;
        }
        if ($type === T_WHITESPACE || $type === T_COMMENT || $type === T_DOC_COMMENT || $text === ';') {
            $offset += strlen($text);
            $i++;
            continue;
        }
        // a statement starts here: it ends at the ; that closes it at this
        // level (an if, a loop, a function: at its last }), or before the
        // closing tag
        $start = $offset;
        $first = $i;
        $depth = 0;
        $control = is_array($t) && in_array($t[0], array(T_IF, T_FOREACH, T_FOR, T_WHILE, T_SWITCH,
                                                          T_FUNCTION, T_CLASS, T_TRY));
        $braced = false;
        $end = null;
        while ($i < $n) {
            $t = $tokens[$i];
            $text = is_array($t) ? $t[1] : $t;
            $type = is_array($t) ? $t[0] : null;
            if ($type === T_CLOSE_TAG && $depth === 0) {
                break;
            }
            $offset += strlen($text);
            $i++;
            if ($text === '(' || $text === '[' || $text === '{' || $type === T_CURLY_OPEN
                    || $type === T_DOLLAR_OPEN_CURLY_BRACES) {
                if ($control && $type === null && $text === '{' && $depth === 0) {
                    $braced = true;
                }
                $depth++;
            } elseif ($text === ')' || $text === ']' || $text === '}') {
                $depth--;
                if ($text === '}' && $depth === 0 && $braced) {
                    // if ... { } else { }: the statement goes on
                    $j = $i;
                    while ($j < $n && is_array($tokens[$j])
                            && in_array($tokens[$j][0], array(T_WHITESPACE, T_COMMENT, T_DOC_COMMENT))) {
                        $j++;
                    }
                    if ($j < $n && is_array($tokens[$j])
                            && in_array($tokens[$j][0], array(T_ELSE, T_ELSEIF, T_CATCH, T_FINALLY))) {
                        continue;
                    }
                    $end = $offset;
                    break;
                }
            } elseif ($text === ';' && $depth === 0) {
                $end = $offset;
                break;
            }
        }
        if ($end === null) {
            $end = $offset;
        }
        $body = substr($code, $start, $end - $start);
        $list[] = array(
            'key' => statement_key(array_slice($tokens, $first, $i - $first)),
            'text' => rtrim($body),
            'start' => $start,
            'end' => $start + strlen(rtrim($body)),
        );
    }
    return $list;
}

/*
 * What a statement sets: '$name' for an assignment to a variable (or
 * '$name[...]' to an element of one), 'name()' for a call of a function,
 * 'name(first argument)' for define(), ini_set() and putenv(), which are
 * called once for each thing they set; null for anything else (if, include
 * and the like).
 */
function statement_key($tokens)
{
    $sig = array();
    foreach ($tokens as $t) {
        if (is_array($t) && in_array($t[0], array(T_WHITESPACE, T_COMMENT, T_DOC_COMMENT))) {
            continue;
        }
        $sig[] = $t;
    }
    if (!$sig) {
        return null;
    }
    $first = $sig[0];
    if (is_array($first) && $first[0] === T_VARIABLE) {
        // the variable, with what indexes it, up to the =
        $key = $first[1];
        $depth = 0;
        for ($k = 1; $k < count($sig); $k++) {
            $text = is_array($sig[$k]) ? $sig[$k][1] : $sig[$k];
            if ($depth === 0 && $text === '=') {
                return $key;
            }
            if ($text === '[') {
                $depth++;
            } elseif ($text === ']') {
                $depth--;
            } elseif ($depth === 0) {
                return null;    // not a plain assignment ($a .= , $a++)
            }
            $key .= $text;
        }
        return null;
    }
    if (is_array($first) && $first[0] === T_STRING && isset($sig[1]) && $sig[1] === '(') {
        $name = strtolower($first[1]);
        if (in_array($name, array('define', 'ini_set', 'putenv')) && isset($sig[2]) && is_array($sig[2])) {
            return $name . '(' . $sig[2][1] . ')';
        }
        return $name . '()';
    }
    return null;
}

/*
 * The parts of a PEAR DB connection string, as DB::parseDSN() read them;
 * false if it is not one.
 */
function parse_pear_dsn($dsn)
{
    if (!preg_match('|^([^:/]+)://(.*)$|s', $dsn, $m)) {
        return false;
    }
    $parsed = array('phptype' => $m[1], 'username' => '', 'password' => '', 'protocol' => 'tcp',
                    'hostspec' => '', 'port' => '', 'socket' => '', 'database' => '', 'options' => '');
    if (preg_match('|^(.+?)\((.*?)\)$|', $parsed['phptype'], $arr)) {
        $parsed['phptype'] = $arr[1];
    }
    $dsn = $m[2];
    if (($at = strrpos($dsn, '@')) !== false) {
        $str = substr($dsn, 0, $at);
        $dsn = substr($dsn, $at + 1);
        if (($pos = strpos($str, ':')) !== false) {
            $parsed['username'] = rawurldecode(substr($str, 0, $pos));
            $parsed['password'] = rawurldecode(substr($str, $pos + 1));
        } else {
            $parsed['username'] = rawurldecode($str);
        }
    }
    $proto = '';
    $proto_opts = '';
    if (preg_match('|^([^(]+)\((.*?)\)/?(.*?)$|s', $dsn, $match)) {
        $proto = $match[1];
        $proto_opts = $match[2];
        $dsn = $match[3];
    } else {
        if (strpos($dsn, '+') !== false) {
            list($proto, $dsn) = explode('+', $dsn, 2);
        }
        if (strpos($dsn, '/') !== false) {
            list($proto_opts, $dsn) = explode('/', $dsn, 2);
        } else {
            $proto_opts = $dsn;
            $dsn = '';
        }
    }
    $parsed['protocol'] = $proto !== '' ? $proto : 'tcp';
    $proto_opts = rawurldecode($proto_opts);
    if ($parsed['protocol'] === 'tcp' && strpos($proto_opts, ':') !== false) {
        list($proto_opts, $parsed['port']) = explode(':', $proto_opts, 2);
    }
    if ($parsed['protocol'] === 'tcp') {
        $parsed['hostspec'] = $proto_opts;
    } elseif ($parsed['protocol'] === 'unix') {
        $parsed['socket'] = $proto_opts;
    }
    if ($dsn !== '') {
        if (($pos = strpos($dsn, '?')) === false) {
            $parsed['database'] = rawurldecode($dsn);
        } else {
            $parsed['database'] = rawurldecode(substr($dsn, 0, $pos));
            $parsed['options'] = substr($dsn, $pos + 1);
        }
    }
    return $parsed;
}

/*
 * The PDO connection string for a PEAR one's parts; false for a database
 * 1.05 does not connect to.
 */
function pdo_dsn($p)
{
    $type = strtolower($p['phptype']);
    if ($type === 'mysql' || $type === 'mysqli') {
        $parts = array();
        if ($p['protocol'] === 'unix') {
            $parts[] = 'unix_socket=' . $p['socket'];
        } else {
            $parts[] = 'host=' . ($p['hostspec'] !== '' ? $p['hostspec'] : 'localhost');
            if ($p['port'] !== '') {
                $parts[] = 'port=' . $p['port'];
            }
        }
        $parts[] = 'dbname=' . $p['database'];
        return 'mysql:' . implode(';', $parts);
    }
    if ($type === 'pgsql') {
        $parts = array();
        if ($p['protocol'] === 'unix') {
            // PostgreSQL's socket: the folder it is in, and its port in its name
            $socket = $p['socket'];
            if (preg_match('|^(.*)/\.s\.PGSQL\.(\d+)$|', $socket, $sm)) {
                $parts[] = 'host=' . ($sm[1] !== '' ? $sm[1] : '/');
                $parts[] = 'port=' . $sm[2];
            } elseif ($socket !== '') {
                $parts[] = 'host=' . $socket;
            }
        } else {
            if ($p['hostspec'] !== '') {
                $parts[] = 'host=' . $p['hostspec'];
            }
            if ($p['port'] !== '') {
                $parts[] = 'port=' . $p['port'];
            }
        }
        $parts[] = 'dbname=' . $p['database'];
        return 'pgsql:' . implode(';', $parts);
    }
    return false;
}

/*
 * The value a statement assigns, when it is one PHP string (no variables
 * in it); null otherwise.
 */
function string_value($statement)
{
    $tokens = token_get_all('<?php ' . $statement);
    $seen_equals = false;
    $value = null;
    foreach ($tokens as $t) {
        if (is_array($t) && in_array($t[0], array(T_OPEN_TAG, T_WHITESPACE, T_COMMENT, T_DOC_COMMENT))) {
            continue;
        }
        $text = is_array($t) ? $t[1] : $t;
        if (!$seen_equals) {
            if ($text === '=') {
                $seen_equals = true;
            }
            continue;
        }
        if ($text === ';') {
            break;
        }
        if ($value !== null || !is_array($t) || $t[0] !== T_CONSTANT_ENCAPSED_STRING) {
            return null;
        }
        $value = eval('return ' . $text . ';');
    }
    return $value;
}

/*
 * Why the Smarty in a $smarty_path can not be this version's: '' when it
 * can, or when the path is not a plain string. This version needs Smarty 3
 * or later; Maia 1.0 had Smarty 2.
 */
function old_smarty($path)
{
    if ($path === null) {
        return '';
    }
    $class = rtrim($path, '/') . '/Smarty.class.php';
    $code = @file_get_contents($class);
    if ($code === false) {
        return "there is no $class, and this version needs Smarty 3 or later";
    }
    if (preg_match('/SMARTY_VERSION\s*=\s*[\'"](?:Smarty[- ])?(\d+)/', $code, $m) && (int) $m[1] >= 3) {
        return '';
    }
    return "the Smarty in $path is older than 3, which this version needs";
}

function check($config)
{
    // as php/maia_db.php connects
    $level = error_reporting(E_ALL);
    ob_start();
    include $config;
    $said = ob_get_clean();
    error_reporting($level);
    if (trim($said) !== '') {
        note("including it printed: " . trim($said));
    }
    foreach (array('maia_sql_dsn', 'maia_dbuser', 'maia_dbuser_pass') as $v) {
        if (!isset($$v)) {
            fail("it does not set \$$v");
        }
    }
    if (!isset($maia_sql_connect_options)) {
        $maia_sql_connect_options = array();
    }
    try {
        $dbh = new PDO($maia_sql_dsn, $maia_dbuser, $maia_dbuser_pass, $maia_sql_connect_options);
        $users = $dbh->query("SELECT COUNT(*) FROM maia_users")->fetchColumn();
    } catch (Exception $e) {
        fail("connecting with $maia_sql_dsn as $maia_dbuser: " . $e->getMessage());
    }
    note("connected with $maia_sql_dsn as $maia_dbuser: maia_users has $users rows");
    exit(0);
}

if (!function_exists('token_get_all')) {
    fail("PHP's tokenizer extension is not loaded");
}
if ($argc === 3 && $argv[1] === '--check') {
    check($argv[2]);
}
if ($argc !== 3) {
    fail("usage: php convert-config.php TEMPLATE OLD-CONFIG > NEW-CONFIG\n"
         . "       php convert-config.php --check CONFIG", 2);
}
list(, $template_file, $old_file) = $argv;
$template = @file_get_contents($template_file);
$old = @file_get_contents($old_file);
if ($template === false || $old === false) {
    fail("can not read " . ($template === false ? $template_file : $old_file), 2);
}

// The old file's statements, the last of each key
$old_statements = statements($old);
$old_by_key = array();
foreach ($old_statements as $s) {
    if ($s['key'] !== null) {
        $old_by_key[$s['key']] = $s;
    }
}

// The database connection
if (!isset($old_by_key['$maia_sql_dsn'])) {
    fail("$old_file has no \$maia_sql_dsn");
}
$old_dsn = string_value($old_by_key['$maia_sql_dsn']['text']);
if ($old_dsn === null) {
    fail("\$maia_sql_dsn in $old_file is not a plain string: " . $old_by_key['$maia_sql_dsn']['text']);
}
$parsed = parse_pear_dsn($old_dsn);
if ($parsed === false) {
    fail("\$maia_sql_dsn in $old_file is not a PEAR DB string (type://account:password@host/database)");
}
$new_dsn = pdo_dsn($parsed);
if ($new_dsn === false) {
    fail("\$maia_sql_dsn in $old_file is for " . $parsed['phptype'] . ": this version connects to MySQL, MariaDB or PostgreSQL");
}
$replace = array(
    '$maia_sql_dsn' => '$maia_sql_dsn = ' . var_export($new_dsn, true) . ';',
    '$maia_dbuser' => '$maia_dbuser = ' . var_export($parsed['username'], true) . ';',
    '$maia_dbuser_pass' => '$maia_dbuser_pass = ' . var_export($parsed['password'], true) . ';',
);
note("\$maia_sql_dsn: $new_dsn, as " . ($parsed['username'] !== '' ? $parsed['username'] : '(no account)')
     . ($parsed['password'] !== '' ? ', with its password' : ', with no password'));
if ($parsed['options'] !== '') {
    note("  the options at the end of the old string were left out: ?" . $parsed['options']);
}
// an account and password the old file has already set are kept
foreach (array('$maia_dbuser', '$maia_dbuser_pass') as $key) {
    if (isset($old_by_key[$key])) {
        unset($replace[$key]);
    }
}

// The template, with the old file's settings in it
$used = array('$maia_sql_dsn' => true);
$out = '';
$at = 0;
$carried = array();
foreach (statements($template) as $s) {
    $key = $s['key'];
    if ($key === null) {
        continue;
    }
    $new = null;
    if (isset($replace[$key])) {
        $new = $replace[$key];
    } elseif (isset($old_by_key[$key])) {
        $new = $old_by_key[$key]['text'];
        $used[$key] = true;
        if (trim($new) !== trim($s['text'])) {
            $carried[] = $key;
        }
    }
    if ($new !== null) {
        $out .= substr($template, $at, $s['start'] - $at) . $new;
        $at = $s['end'];
    }
}
$out .= substr($template, $at);

// What the template does not have goes at its end, in the old order
$extra = array();
foreach ($old_statements as $s) {
    if ($s['key'] !== null && (isset($used[$s['key']]) || $old_by_key[$s['key']] !== $s)) {
        continue;
    }
    $extra[] = $s;
}
if ($extra) {
    $block = "\n    // Settings from the config.php from before 1.05 that this version's\n"
           . "    // template does not have, as they were written there:\n";
    foreach ($extra as $s) {
        $text = $s['text'];
        // a Smarty older than 3 (Maia 1.0's) would be loaded from there
        if ($s['key'] === '$smarty_path' && ($why = old_smarty(string_value($text))) !== '') {
            $text = "// " . str_replace("\n", "\n    // ", $text) . "\n    // (left out by the upgrade: $why)";
            note("\$smarty_path is left out, commented: $why");
        }
        $block .= "    " . $text . "\n";
    }
    if (preg_match('/\?>\s*$/', $out, $m, PREG_OFFSET_CAPTURE)) {
        $out = substr($out, 0, $m[0][1]) . ltrim($block, "\n") . "\n" . substr($out, $m[0][1]);
    } else {
        $out = rtrim($out) . "\n" . $block;
    }
}

print $out;
note("settings carried over: " . (count($carried) ? implode(' ', $carried) : 'none that differ from this version\'s'));
if ($extra) {
    $keys = array();
    foreach ($extra as $s) {
        $keys[] = $s['key'] !== null ? $s['key'] : strtok(trim($s['text']), "\n");
    }
    note("added at the end, as the template does not have them: " . implode(' ', $keys));
}
exit(0);
