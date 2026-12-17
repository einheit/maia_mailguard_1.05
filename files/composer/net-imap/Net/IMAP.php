<?php
/*
 * Minimal IMAP login client for Maia Mailguard's "imap" authentication method.
 *
 * Maia's auth_imap() needs only this much from a class called Net_IMAP:
 *
 *     $imap = new Net_IMAP($auth_imap_host, $auth_imap_port);
 *     $imap->login($user, $pass, false, false);   // true or PEAR_Error
 *     $imap->disconnect();
 *
 * Maia installs this file as Net/IMAP.php instead of the PEAR Net_IMAP
 * package: PEAR's 1.1.3 release cannot connect under PHP 8 (PHP 4 style
 * constructors) and 1.1.4 hung in testing when a STARTTLS handshake failed.
 * It comes from the Maia Docker images (web/Net_IMAP.php of
 * tognet/maiamailguard-docker); Maia's copy has PEAR Net_IMAP's defaults
 * for plaintext and for a server on this host, below.
 *
 * Behavior
 *   - Host "ssl://name" (or "tls://name"): TLS from the first byte (IMAPS, 993).
 *   - Host "name": plain connection, upgraded with STARTTLS when the server
 *     offers it (143).
 *   - A server that offers no STARTTLS gets the password unencrypted, as
 *     with PEAR's Net_IMAP, unless $auth_imap_allow_plaintext is false.
 *   - The server certificate and its host name are verified, unless
 *     $auth_imap_tls_verify is false. For a server on this host (localhost,
 *     127.0.0.0/8, ::1) any certificate is accepted, unless
 *     $auth_imap_tls_verify is true: the connection never leaves the host.
 *   - login() returns true, or a PEAR_Error whose message is safe to show on
 *     the login page. The technical reason is written to the PHP error log.
 *
 * Optional settings (globals, set in config.php or config.local.php)
 *   $auth_imap_tls_ca_file      PEM file with the CA (or self-signed cert) to trust
 *   $auth_imap_tls_peer_name    name expected in the certificate, if it differs
 *                               from the host connected to
 *   $auth_imap_tls_verify       false disables certificate checks; true turns
 *                               them on for a server on this host too
 *   $auth_imap_allow_plaintext  false refuses a login without TLS (default true)
 *   $auth_imap_timeout          seconds to wait for the server (default 30)
 */

require_once 'PEAR.php';

class Net_IMAP
{
    const MSG_DENIED      = 'incorrect e-mail address or password';
    const MSG_UNAVAILABLE = 'the mail server could not be reached, please try again later';

    private $fp = null;
    private $caps = array();
    private $tag = 0;
    private $encrypted = false;
    private $error = null;
    private $where = '';
    private $timeout = 30;

    public function __construct($host = 'localhost', $port = 143)
    {
        try {
            $this->connect((string) $host, (int) $port);
        } catch (RuntimeException $e) {
            $this->fail($e->getMessage());
        }
    }

    /**
     * @return true|PEAR_Error
     */
    public function login($user, $pass, $useauthenticate = true, $selectMailbox = true)
    {
        if ($this->error !== null || $this->fp === null) {
            return new PEAR_Error(self::MSG_UNAVAILABLE);
        }

        $user = (string) $user;
        $pass = (string) $pass;
        if ($user === '' || preg_match('/[\r\n\0]/', $user . $pass)) {
            return new PEAR_Error(self::MSG_DENIED);
        }

        try {
            if (!$this->encrypted && !self::setting('auth_imap_allow_plaintext', true)) {
                throw new RuntimeException('connection is not encrypted, refusing to send the password');
            }

            if (in_array('AUTH=PLAIN', $this->caps, true)) {
                $reply = $this->command('AUTHENTICATE PLAIN', base64_encode("\0" . $user . "\0" . $pass));
            } elseif (!in_array('LOGINDISABLED', $this->caps, true)) {
                $reply = $this->command('LOGIN ' . self::quote($user) . ' ' . self::quote($pass));
            } else {
                throw new RuntimeException('server offers neither AUTH=PLAIN nor LOGIN');
            }
        } catch (RuntimeException $e) {
            $this->fail($e->getMessage());
            return new PEAR_Error(self::MSG_UNAVAILABLE);
        }

        if ($reply['status'] === 'OK') {
            return true;
        }
        if ($reply['status'] === 'NO' && !preg_match('/\[(UNAVAILABLE|SERVERBUG|CONTACTADMIN)\]/i', $reply['text'])) {
            return new PEAR_Error(self::MSG_DENIED);
        }

        $this->fail('unexpected reply to login: ' . $reply['status'] . ' ' . $reply['text']);
        return new PEAR_Error(self::MSG_UNAVAILABLE);
    }

    public function disconnect()
    {
        if ($this->fp === null) {
            return true;
        }
        if ($this->error === null) {
            try {
                $this->command('LOGOUT');
            } catch (RuntimeException $e) {
                // the server is entitled to hang up first
            }
        }
        @fclose($this->fp);
        $this->fp = null;
        return true;
    }

    // ------------------------------------------------------------------

    private function connect($host, $port)
    {
        $implicitTls = false;
        if (preg_match('#^(ssl|tls)://(.+)$#i', $host, $m)) {
            $implicitTls = true;
            $host = $m[2];
        } elseif (preg_match('#^tcp://(.+)$#i', $host, $m)) {
            $host = $m[1];
        }
        $host = trim($host, '[]');
        if ($host === '') {
            throw new RuntimeException('no IMAP host configured');
        }
        if ($port <= 0) {
            $port = $implicitTls ? 993 : 143;
        }
        $this->where   = $host . ':' . $port;
        $this->timeout = max(1, (int) self::setting('auth_imap_timeout', 30));

        // a server on this host: any certificate, unless told otherwise
        $verify     = (bool) self::setting('auth_imap_tls_verify', !self::isLoopback($host));
        $peerName   = (string) self::setting('auth_imap_tls_peer_name', '');
        $caFile     = (string) self::setting('auth_imap_tls_ca_file', '');
        $tlsMethods = STREAM_CRYPTO_METHOD_TLSv1_2_CLIENT
            | (defined('STREAM_CRYPTO_METHOD_TLSv1_3_CLIENT') ? STREAM_CRYPTO_METHOD_TLSv1_3_CLIENT : 0);

        $ssl = array(
            'verify_peer'       => $verify,
            'verify_peer_name'  => $verify,
            'allow_self_signed' => !$verify,
            'peer_name'         => $peerName !== '' ? $peerName : $host,
            'crypto_method'     => $tlsMethods,
        );
        if ($caFile !== '') {
            if (!is_readable($caFile)) {
                throw new RuntimeException("CA file $caFile is not readable");
            }
            $ssl['cafile'] = $caFile;
        }

        $target = ($implicitTls ? 'ssl://' : 'tcp://')
            . (strpos($host, ':') !== false ? '[' . $host . ']' : $host) . ':' . $port;
        $context = stream_context_create(array('ssl' => $ssl));
        $connectTimeout = min(10, $this->timeout);

        $fp = self::quietly(
            function () use ($target, $connectTimeout, $context, &$errno, &$errstr) {
                return stream_socket_client($target, $errno, $errstr, $connectTimeout, STREAM_CLIENT_CONNECT, $context);
            },
            $warnings
        );
        if (!is_resource($fp)) {
            throw new RuntimeException('cannot connect: ' . trim($errstr . ' ' . $warnings));
        }
        $this->fp = $fp;
        $this->encrypted = $implicitTls;
        stream_set_timeout($this->fp, $this->timeout);

        $greeting = $this->readLine();
        if (stripos($greeting, '* OK') !== 0) {
            throw new RuntimeException('unexpected greeting: ' . $greeting);
        }
        $this->readCapabilities();

        if (!$this->encrypted && in_array('STARTTLS', $this->caps, true)) {
            $reply = $this->command('STARTTLS');
            if ($reply['status'] !== 'OK') {
                throw new RuntimeException('STARTTLS refused: ' . $reply['text']);
            }
            $ok = self::quietly(
                function () use ($fp, $tlsMethods) {
                    return stream_socket_enable_crypto($fp, true, $tlsMethods);
                },
                $warnings
            );
            if ($ok !== true) {
                throw new RuntimeException('TLS handshake failed: ' . $warnings);
            }
            $this->encrypted = true;
            $this->readCapabilities();
        }

        if (!$this->encrypted && !self::setting('auth_imap_allow_plaintext', true)) {
            throw new RuntimeException(
                'server does not offer STARTTLS, and $auth_imap_allow_plaintext is false; use ssl://host on port 993'
            );
        }
    }

    private function readCapabilities()
    {
        $reply = $this->command('CAPABILITY');
        if ($reply['status'] !== 'OK') {
            throw new RuntimeException('CAPABILITY failed: ' . $reply['text']);
        }
        $this->caps = array();
        foreach ($reply['untagged'] as $line) {
            if (preg_match('/^\* CAPABILITY (.*)$/i', $line, $m)) {
                $this->caps = preg_split('/\s+/', strtoupper(trim($m[1])));
            }
        }
    }

    /**
     * Sends one command and reads up to its tagged completion line.
     * $continuation is sent once if the server asks for more with "+".
     */
    private function command($command, $continuation = null)
    {
        $tag = 'M' . (++$this->tag);
        $this->writeLine($tag . ' ' . $command);

        $untagged = array();
        for ($i = 0; $i < 200; $i++) {
            $line = $this->readLine();
            if (strpos($line, $tag . ' ') === 0) {
                $rest = substr($line, strlen($tag) + 1);
                $parts = explode(' ', $rest, 2);
                return array(
                    'status'   => strtoupper($parts[0]),
                    'text'     => isset($parts[1]) ? $parts[1] : '',
                    'untagged' => $untagged,
                );
            }
            if ($line !== '' && $line[0] === '+') {
                if ($continuation === null) {
                    throw new RuntimeException('unexpected continuation request');
                }
                $this->writeLine($continuation);
                $continuation = null;
                continue;
            }
            if (stripos($line, '* BYE') === 0) {
                throw new RuntimeException('server closed the session: ' . $line);
            }
            $untagged[] = $line;
        }
        throw new RuntimeException('too many response lines');
    }

    private function writeLine($line)
    {
        $data = $line . "\r\n";
        $written = @fwrite($this->fp, $data);
        if ($written !== strlen($data)) {
            throw new RuntimeException('write failed');
        }
    }

    private function readLine()
    {
        $line = @fgets($this->fp, 16384);
        if ($line === false) {
            $meta = stream_get_meta_data($this->fp);
            throw new RuntimeException(
                !empty($meta['timed_out'])
                    ? 'no response within ' . $this->timeout . ' seconds'
                    : 'connection closed by server'
            );
        }
        return rtrim($line, "\r\n");
    }

    private function fail($reason)
    {
        $reason = trim(preg_replace('/\s+/', ' ', (string) $reason));
        $this->error = $reason;
        error_log('Maia IMAP authentication (' . ($this->where !== '' ? $this->where : 'unconfigured') . '): ' . $reason);
        if ($this->fp !== null) {
            @fclose($this->fp);
            $this->fp = null;
        }
    }

    /** Whether $host is this host: localhost, 127.0.0.0/8 or ::1. */
    private static function isLoopback($host)
    {
        $host = strtolower(trim($host, '[]'));
        return $host === 'localhost' || $host === '::1'
            || substr($host, -10) === '.localhost'
            || preg_match('/^127\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$/', $host) === 1;
    }

    /** IMAP quoted string. */
    private static function quote($value)
    {
        return '"' . addcslashes($value, "\\\"") . '"';
    }

    private static function setting($name, $default)
    {
        return isset($GLOBALS[$name]) ? $GLOBALS[$name] : $default;
    }

    /** Runs $fn with PHP warnings collected into $warnings instead of emitted. */
    private static function quietly($fn, &$warnings)
    {
        $collected = array();
        set_error_handler(function ($severity, $message) use (&$collected) {
            $collected[] = $message;
            return true;
        });
        try {
            return $fn();
        } finally {
            restore_error_handler();
            $warnings = implode('; ', $collected);
        }
    }
}
