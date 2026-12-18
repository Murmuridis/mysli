<?php
require dirname(__FILE__) . '/lib.php';
$err = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $d = md_load();
    if (!md_throttle_ok()) {
        $err = 'Слишком много попыток. Подождите 10 минут.';
    } elseif ($d && password_verify((isset($_POST['password']) ? (string)$_POST['password'] : ''), $d['hash'])) {
        md_set_cookie($d);
        header('Location: ./');
        exit;
    } else {
        md_fail();
        $err = 'Неверный пароль';
    }
}
if (md_ok_cookie()) {
    header('Content-Type: text/html; charset=utf-8');
    header('Cache-Control: no-cache');
    readfile(dirname(__FILE__) . '/index.html');
    exit;
}
header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
?><!doctype html>
<html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="apple-mobile-web-app-capable" content="yes">
<title>МурДень</title>
<style>
body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#f6ecdc;font-family:-apple-system,system-ui,sans-serif;color:#4a3426}
form{background:#fffaf0;border-radius:20px;padding:28px;width:min(88vw,320px);box-shadow:0 6px 24px #0002;text-align:center}
h1{margin:0 0 4px;font-size:26px}p{margin:0 0 18px;opacity:.7}
input,button{width:100%;box-sizing:border-box;font-size:17px;padding:13px;border-radius:12px;border:1px solid #c9b18f}
button{margin-top:12px;background:#b5651d;color:#fff;border:0}
.e{color:#b00020;margin-top:10px;font-size:14px}
</style></head><body>
<form method="post"><h1>МурДень</h1><p>Бася и Мурочка</p>
<input type="password" name="password" placeholder="Пароль" autofocus autocomplete="current-password">
<button type="submit">Войти</button>
<?php if ($err) echo '<div class="e">' . htmlspecialchars($err) . '</div>'; ?>
</form></body></html>
