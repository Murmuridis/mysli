import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'native.dart';

/// Новая версия на GitHub.
class UpdateInfo {
  final String version; // 1.5.0
  final int build; // 8
  final String url;
  final int size;
  const UpdateInfo(this.version, this.build, this.url, this.size);

  String get label => '$version ($build)';
}

/// Обновление прямо из приложения: смотрит последний выпуск на GitHub
/// (тот самый «latest», который собирает CI), скачивает APK и открывает
/// установщик Android. Подпись у всех сборок одна, поэтому новая версия
/// ставится поверх старой и ничего не теряется.
class Updater {
  static const _api =
      'https://api.github.com/repos/Murmuridis/mysli/releases/tags/latest';
  static const _asset = 'mudrye-mysli.apk';

  /// Установленная версия: (имя, номер сборки).
  static Future<(String, int)?> current() async {
    final m = await Native.appVersion();
    if (m == null) return null;
    return ('${m['name'] ?? ''}', (m['code'] as num?)?.toInt() ?? 0);
  }

  /// Последний выпуск или null, если сети нет / не удалось прочитать.
  static Future<UpdateInfo?> latest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(_api));
      req.headers.set('User-Agent', 'MurDen');
      req.headers.set('Accept', 'application/vnd.github+json');
      final resp = await req.close().timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) return null;
      final j = jsonDecode(await resp.transform(utf8.decoder).join())
          as Map<String, dynamic>;
      final m = RegExp(r'(\d+(?:\.\d+)*)\+(\d+)')
          .firstMatch('${j['name'] ?? ''}');
      if (m == null) return null;
      for (final a in (j['assets'] as List? ?? const [])) {
        if (a is Map && a['name'] == _asset) {
          final url = '${a['browser_download_url'] ?? ''}';
          if (!url.startsWith('https://')) return null;
          return UpdateInfo(m.group(1)!, int.parse(m.group(2)!), url,
              (a['size'] as num?)?.toInt() ?? 0);
        }
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Скачивает APK, onProgress — доля от 0 до 1. Возвращает путь или null.
  static Future<String?> download(
      UpdateInfo u, void Function(double) onProgress) async {
    final dir = await Native.updateDir();
    if (dir == null) return null;
    final file = File('$dir/$_asset');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(u.url));
      req.headers.set('User-Agent', 'MurDen');
      final resp = await req.close();
      if (resp.statusCode != 200) return null;
      final total = resp.contentLength > 0 ? resp.contentLength : u.size;
      var got = 0;
      final sink = file.openWrite();
      try {
        await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress((got / total).clamp(0.0, 1.0));
        }
      } finally {
        await sink.close();
      }
      // Файл скачан не целиком — ставить нельзя.
      if (u.size > 0 && got != u.size) {
        await file.delete();
        return null;
      }
      return file.path;
    } catch (_) {
      try {
        await file.delete();
      } catch (_) {}
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
