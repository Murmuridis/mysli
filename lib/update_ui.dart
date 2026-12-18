import 'package:flutter/material.dart';

import 'native.dart';
import 'store.dart';
import 'updater.dart';

/// Окна обновления. manual — человек сам нажал «Проверить обновления»:
/// тогда о каждом исходе сообщаем. Автопроверка молчит, если нового нет.
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));

  if (manual) say('Проверяю…');
  final cur = await Updater.current();
  final info = await Updater.latest();
  if (!context.mounted) return;
  if (manual) messenger.hideCurrentSnackBar();

  if (info == null || cur == null) {
    if (manual) say('Не удалось проверить. Проверьте интернет и повторите.');
    return;
  }
  if (info.build <= cur.$2) {
    if (manual) say('У вас последняя версия: ${cur.$1} (${cur.$2}).');
    return;
  }

  final mb = info.size > 0 ? ' Файл ${(info.size / 1048576).toStringAsFixed(0)} МБ.' : '';
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Есть новая версия'),
      content: Text('Доступна ${info.label}, сейчас у вас ${cur.$1} (${cur.$2}).$mb '
          'Записи и закладки сохранятся.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false), child: const Text('Позже')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: const Text('Обновить')),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  await _install(context, info);
}

Future<void> _install(BuildContext context, UpdateInfo info) async {
  final progress = ValueNotifier<double>(0);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Скачиваю обновление'),
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v > 0 ? v : null),
            const SizedBox(height: 10),
            Text('${(v * 100).round()} %'),
          ]),
        ),
      ),
    ),
  );
  final path = await Updater.download(info, (v) => progress.value = v);
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop(); // окно прогресса
  final messenger = ScaffoldMessenger.of(context);
  if (path == null) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Не удалось скачать обновление. Попробуйте ещё раз.')));
    return;
  }
  switch (await Native.installApk(path)) {
    case 'permission':
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Нужно разрешение'),
          content: const Text('Android просит разрешить установку из этого '
              'приложения. Включите переключатель в открывшихся настройках, '
              'вернитесь и нажмите «Проверить обновления» ещё раз.'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Понятно')),
          ],
        ),
      );
    case 'error':
      messenger.showSnackBar(const SnackBar(
          content: Text('Не удалось открыть установщик. Скачать вручную: '
              'github.com/Murmuridis/mysli/releases')));
    default:
      break; // установщик открыт, дальше Android спросит «Обновить?»
  }
}

/// Раз в сутки при запуске тихо проверить, нет ли новой версии.
Future<void> autoCheckForUpdate(BuildContext context) async {
  final now = DateTime.now();
  final today = '${now.year}-${now.month}-${now.day}';
  if (Store.instance.setting('upd_checked') == today) return;
  await Store.instance.setSetting('upd_checked', today);
  if (!context.mounted) return;
  await checkForUpdate(context);
}
