<?php
// Общий код входа МурДень. Пароль хранится только как хеш в файле вне сайта.
function md_conf() {
    static $c = null;
    if ($c === null) $c = require __DIR__ . '/conf.php';
    return $c;
}
function md_load() {
    $f = md_conf()['auth'];
    $d = is_file($f) ? json_decode(file_get_contents($f), true) : null;
    return is_array($d) ? $d : null;
}
function md_save($d) {
    $f = md_conf()['auth'];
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
    setcookie('murden', md_token($d), [
        'expires' => time() + 400 * 86400, 'path' => '/',
        'secure' => $https, 'httponly' => true, 'samesite' => 'Lax',
    ]);
}
// Не больше 8 неверных попыток за 10 минут.
function md_throttle_ok() {
    $f = md_conf()['auth'] . '.fails';
    $a = is_file($f) ? json_decode(file_get_contents($f), true) : [];
    $a = array_values(array_filter(is_array($a) ? $a : [], fn($t) => $t > time() - 600));
    return count($a) < 8;
}
function md_fail() {
    $f = md_conf()['auth'] . '.fails';
    $a = is_file($f) ? json_decode(file_get_contents($f), true) : [];
    $a = array_values(array_filter(is_array($a) ? $a : [], fn($t) => $t > time() - 600));
    $a[] = time();
    file_put_contents($f, json_encode($a), LOCK_EX);
    sleep(1);
}
