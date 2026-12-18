<?php
// Общий код входа МурДень. Пароль хранится только как хеш в файле вне сайта.
function md_conf() {
    static $c = null;
    if ($c === null) $c = require dirname(__FILE__) . '/conf.php';
    return $c;
}
function md_load() {
    $cc = md_conf();
    $f = $cc['auth'];
    $d = is_file($f) ? json_decode(file_get_contents($f), true) : null;
    return is_array($d) ? $d : null;
}
function md_save($d) {
    $cc = md_conf();
    $f = $cc['auth'];
    $tmp = $f . '.tmp';
    file_put_contents($tmp, json_encode($d), LOCK_EX);
    chmod($tmp, 0600);
    rename($tmp, $f);
}
function md_token($d) { return hash_hmac('sha256', 'murden-v1', $d['secret']); }
function md_ok_cookie() {
    $d = md_load();
    return $d && isset($_COOKIE['murden']) && hash_equals(md_token($d), (string)$_COOKIE['murden']);
}
function md_set_cookie($d) {
    $https = !empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off';
    $exp = time() + 400 * 86400;
    header('Set-Cookie: murden=' . md_token($d) . '; Expires=' . gmdate('D, d M Y H:i:s', $exp)
        . ' GMT; Max-Age=' . (400 * 86400) . '; Path=/; HttpOnly; SameSite=Lax' . ($https ? '; Secure' : ''), false);
}
// Не больше 8 неверных попыток за 10 минут.
function md_recent($t) { return $t > time() - 600; }
function md_throttle_ok() {
    $cc = md_conf();
    $f = $cc['auth'] . '.fails';
    $a = is_file($f) ? json_decode(file_get_contents($f), true) : array();
    $a = array_values(array_filter(is_array($a) ? $a : array(), 'md_recent'));
    return count($a) < 8;
}
function md_fail() {
    $cc = md_conf();
    $f = $cc['auth'] . '.fails';
    $a = is_file($f) ? json_decode(file_get_contents($f), true) : array();
    $a = array_values(array_filter(is_array($a) ? $a : array(), 'md_recent'));
    $a[] = time();
    file_put_contents($f, json_encode($a), LOCK_EX);
    sleep(1);
}

if (!function_exists('hash_equals')) {
    function hash_equals($a, $b) {
        if (strlen($a) !== strlen($b)) return false;
        $r = 0;
        for ($i = 0; $i < strlen($a); $i++) $r |= ord($a[$i]) ^ ord($b[$i]);
        return $r === 0;
    }
}
function md_rand_hex($n) {
    if (function_exists('random_bytes')) return bin2hex(random_bytes($n));
    if (function_exists('openssl_random_pseudo_bytes')) return bin2hex(openssl_random_pseudo_bytes($n));
    return hash('sha256', uniqid(mt_rand(), true) . microtime());
}
