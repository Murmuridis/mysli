<?php
// Смена пароля из приложения: POST action=change, old=..., new=...
require dirname(__FILE__) . '/lib.php';
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
function out($code, $msg) { header('HTTP/1.1 ' . $code . ' ' . ($code === 200 ? 'OK' : 'Error')); echo json_encode(array('ok' => $code === 200, 'message' => $msg)); exit; }
if ($_SERVER['REQUEST_METHOD'] !== 'POST') out(405, 'POST only');
if ((isset($_POST['action']) ? $_POST['action'] : '') !== 'change') out(400, 'unknown action');
$d = md_load();
if (!$d) out(500, 'Пароль на сервере не настроен');
if (!md_throttle_ok()) out(429, 'Слишком много попыток. Подождите 10 минут.');
if (!md_verify((isset($_POST['old']) ? (string)$_POST['old'] : ''), $d['hash'])) { md_fail(); out(403, 'Текущий пароль неверный'); }
$new = (isset($_POST['new']) ? (string)$_POST['new'] : '');
if (strlen(utf8_decode($new)) < 8) out(400, 'Новый пароль короче 8 символов');
$d['hash'] = md_new_hash($new);
$d['secret'] = md_rand_hex(32); // старые входы на других устройствах закроются
md_save($d);
md_set_cookie($d);
out(200, 'Пароль изменён. На других устройствах нужно войти заново.');
