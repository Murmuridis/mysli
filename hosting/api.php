<?php
// Смена пароля из приложения: POST action=change, old=..., new=...
require __DIR__ . '/lib.php';
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
function out($code, $msg) { http_response_code($code); echo json_encode(['ok' => $code === 200, 'message' => $msg]); exit; }
if ($_SERVER['REQUEST_METHOD'] !== 'POST') out(405, 'POST only');
if (($_POST['action'] ?? '') !== 'change') out(400, 'unknown action');
$d = md_load();
if (!$d) out(500, 'Пароль на сервере не настроен');
if (!md_throttle_ok()) out(429, 'Слишком много попыток. Подождите 10 минут.');
if (!password_verify((string)($_POST['old'] ?? ''), $d['hash'])) { md_fail(); out(403, 'Текущий пароль неверный'); }
$new = (string)($_POST['new'] ?? '');
if (mb_strlen($new) < 8) out(400, 'Новый пароль короче 8 символов');
$d['hash'] = password_hash($new, PASSWORD_DEFAULT);
$d['secret'] = bin2hex(random_bytes(32)); // старые входы на других устройствах закроются
md_save($d);
md_set_cookie($d);
out(200, 'Пароль изменён. На других устройствах нужно войти заново.');
