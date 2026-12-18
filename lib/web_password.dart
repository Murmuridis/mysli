import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'store.dart';

const kWebUrlDefault = 'https://murmuridis.ru/den/';

/// Меняет пароль веб-страницы МурДень на хостинге. Пароли нигде не сохраняются.
Future<(bool, String)> changeWebPassword(String base, String oldPw, String newPw) async {
  var url = base.trim();
  if (!url.endsWith('/')) url = '$url/';
  if (!url.startsWith('https://')) return (false, 'Адрес должен начинаться с https://');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.postUrl(Uri.parse('${url}api.php'));
    req.headers.contentType =
        ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
    final body = 'action=change&old=${Uri.encodeQueryComponent(oldPw)}'
        '&new=${Uri.encodeQueryComponent(newPw)}';
    req.add(utf8.encode(body));
    final res = await req.close().timeout(const Duration(seconds: 25));
    final text = await res.transform(utf8.decoder).join();
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      return (j['ok'] == true, (j['message'] ?? 'Ответ сервера: ${res.statusCode}').toString());
    } catch (_) {
      return (false, 'Сайт ответил не так, как ожидалось (${res.statusCode}).');
    }
  } on TimeoutException {
    return (false, 'Сайт не отвечает. Повторите позже.');
  } catch (_) {
    return (false, 'Не удалось связаться с сайтом. Проверьте интернет.');
  } finally {
    client.close(force: true);
  }
}

Future<void> showChangeWebPassword(BuildContext context) async {
  final store = Store.instance;
  final url = TextEditingController(text: store.setting('web_url', kWebUrlDefault));
  final oldC = TextEditingController();
  final newC = TextEditingController();
  final againC = TextEditingController();
  String? error;
  bool busy = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      Future<void> go() async {
        if (newC.text.length < 8) {
          setS(() => error = 'Новый пароль — не короче 8 символов');
          return;
        }
        if (newC.text != againC.text) {
          setS(() => error = 'Новые пароли не совпадают');
          return;
        }
        setS(() {
          busy = true;
          error = null;
        });
        final (ok, msg) = await changeWebPassword(url.text, oldC.text, newC.text);
        if (!ctx.mounted) return;
        if (ok) {
          await store.setSetting('web_url', url.text.trim());
          if (!ctx.mounted) return;
          Navigator.pop(ctx);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
          }
        } else {
          setS(() {
            busy = false;
            error = msg;
          });
        }
      }

      return AlertDialog(
        title: const Text('Пароль страницы'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Адрес страницы'),
            ),
            TextField(
              controller: oldC,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Текущий пароль'),
            ),
            TextField(
              controller: newC,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Новый пароль (от 8 символов)'),
            ),
            TextField(
              controller: againC,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Новый пароль ещё раз'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
              onPressed: busy ? null : go,
              child: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Сменить')),
        ],
      );
    }),
  );
}
