import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'native.dart';
import 'store.dart';

/// Утренний брифинг: выпуск собирает GitHub Actions (ci/make_brief.py)
/// и кладёт в папку briefing/ этого репозитория, откуда приложение его
/// читает. Погоду приложение берёт само: Open-Meteo по местоположению.
class Briefing {
  static const _base =
      'https://raw.githubusercontent.com/Murmuridis/mysli/main/briefing';

  static Future<Object?> _getJson(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final body = await res.transform(utf8.decoder).join();
      return jsonDecode(body);
    } finally {
      client.close(force: true);
    }
  }

  /// Выпуск на сегодня (date == null) или за день из архива.
  /// Без сети — последний сохранённый.
  static Future<Brief?> load([String? date]) async {
    // Метка времени в адресе — чтобы кэш GitHub не отдавал вчерашний выпуск.
    final t = DateTime.now().millisecondsSinceEpoch ~/ 300000;
    final url = date == null
        ? '$_base/today.json?t=$t'
        : '$_base/archive/$date.json';
    try {
      final j = await _getJson(url) as Map<String, dynamic>;
      if (date == null) {
        await Store.instance.setSetting('brief_cache', jsonEncode(j));
      }
      return Brief(j);
    } catch (_) {
      if (date != null) return null;
      final cached = Store.instance.setting('brief_cache');
      if (cached.isEmpty) return null;
      try {
        return Brief(jsonDecode(cached) as Map<String, dynamic>, offline: true);
      } catch (_) {
        return null;
      }
    }
  }

  /// Даты выпусков, от новых к старым.
  static Future<List<String>> days() async {
    try {
      final t = DateTime.now().millisecondsSinceEpoch ~/ 300000;
      final j = await _getJson('$_base/days.json?t=$t') as List;
      return j.cast<String>();
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------- погода

  static Future<Weather?> weather({bool ask = false}) async {
    final loc = await Native.location(ask: ask);
    double? lat, lon;
    var place = '';
    if (loc != null) {
      lat = (loc['lat'] as num?)?.toDouble();
      lon = (loc['lon'] as num?)?.toDouble();
      place = (loc['place'] as String?) ?? '';
      if (lat != null && lon != null) {
        await Store.instance
            .setSetting('brief_pos', jsonEncode([lat, lon, place]));
      }
    }
    if (lat == null || lon == null) {
      // Последнее известное место — лучше, чем ничего.
      try {
        final p = jsonDecode(Store.instance.setting('brief_pos')) as List;
        lat = (p[0] as num).toDouble();
        lon = (p[1] as num).toDouble();
        place = p[2] as String;
      } catch (_) {
        lat = null;
      }
    }
    final la = lat, lo = lon;
    if (la == null || lo == null) return null;
    final q = {
      'latitude': la.toStringAsFixed(3),
      'longitude': lo.toStringAsFixed(3),
      'timezone': 'auto',
      'forecast_days': '2',
      'wind_speed_unit': 'ms',
      'current':
          'temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day',
      'hourly': 'temperature_2m,precipitation_probability,weather_code,is_day',
      'daily':
          'temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max,wind_gusts_10m_max',
    };
    final url = Uri.https('api.open-meteo.com', '/v1/forecast', q).toString();
    try {
      final j = await _getJson(url) as Map<String, dynamic>;
      return Weather.fromJson(j, place);
    } catch (_) {
      throw const WeatherError('Погода сейчас не загрузилась');
    }
  }
}

class WeatherError implements Exception {
  final String message;
  const WeatherError(this.message);
}

// ---------------------------------------------------------------- модель

String _s(Object? v) => v == null ? '' : '$v';

class NewsItem {
  final String cat, title, text, why, source, url;
  NewsItem(Map<String, dynamic> j)
      : cat = _s(j['cat_title']),
        title = _s(j['title']),
        text = _s(j['text']),
        why = _s(j['why']),
        source = _s(j['source']),
        url = _s(j['url']);
}

class Fact {
  final String forWhom, title, text, hook;
  Fact(Map<String, dynamic> j)
      : forWhom = _s(j['for']),
        title = _s(j['title']),
        text = _s(j['text']),
        hook = _s(j['hook']);
}

class Tip {
  final String title, text, todo;
  Tip(Map<String, dynamic> j)
      : title = _s(j['title']),
        text = _s(j['text']),
        todo = _s(j['try']);
}

class Brief {
  final String date, weekday, greeting;
  final DateTime? generated;
  final bool ai, offline;
  final List<NewsItem> news;
  final List<Fact> facts;
  final List<Tip> tips;

  Brief(Map<String, dynamic> j, {this.offline = false})
      : date = _s(j['date']),
        weekday = _s(j['weekday']),
        greeting = _s(j['greeting']),
        generated = DateTime.tryParse(_s(j['generated'])),
        ai = j['ai'] == true,
        news = [for (final x in (j['news'] as List? ?? [])) NewsItem(x as Map<String, dynamic>)],
        facts = [for (final x in (j['facts'] as List? ?? [])) Fact(x as Map<String, dynamic>)],
        tips = [for (final x in (j['tips'] as List? ?? [])) Tip(x as Map<String, dynamic>)];

  DateTime? get day => DateTime.tryParse(date);
}

class HourCell {
  final int hour, temp, rain, code;
  final bool isDay;
  HourCell(this.hour, this.temp, this.rain, this.code, this.isDay);
}

class Weather {
  final String place, desc, icon;
  final int temp, feels, max, min, rain, wind;
  final String sunrise, sunset;
  final List<HourCell> hours;
  final List<String> advice;

  Weather({
    required this.place,
    required this.desc,
    required this.icon,
    required this.temp,
    required this.feels,
    required this.max,
    required this.min,
    required this.rain,
    required this.wind,
    required this.sunrise,
    required this.sunset,
    required this.hours,
    required this.advice,
  });

  static int _r(Object? v) => (v as num? ?? 0).round();

  factory Weather.fromJson(Map<String, dynamic> j, String place) {
    final c = j['current'] as Map<String, dynamic>;
    final d = j['daily'] as Map<String, dynamic>;
    final h = j['hourly'] as Map<String, dynamic>;
    final times = (h['time'] as List).cast<String>();
    final now = (c['time'] as String).substring(0, 13);
    var i0 = times.indexWhere((t) => t.compareTo(now) >= 0);
    if (i0 < 0) i0 = 0;
    final hours = <HourCell>[];
    for (var i = i0 + 1; i < times.length && hours.length < 6; i += 2) {
      hours.add(HourCell(
        int.parse(times[i].substring(11, 13)),
        _r((h['temperature_2m'] as List)[i]),
        _r((h['precipitation_probability'] as List)[i]),
        _r((h['weather_code'] as List)[i]),
        _r((h['is_day'] as List)[i]) == 1,
      ));
    }
    double first(String k) => ((d[k] as List).first as num? ?? 0).toDouble();
    final rainDay = first('precipitation_probability_max').round();
    final rainMax = [rainDay, ...hours.map((x) => x.rain)].reduce((a, b) => a > b ? a : b);
    final feels = (c['apparent_temperature'] as num).toDouble();
    final advice = <String>[
      if (rainMax >= 50) '☂️ возьмите зонт' else if (rainMax >= 30) '☂️ возможен дождь',
      if (feels <= 0) '🧤 перчатки и шапка' else if (feels <= 7) '🧥 тёплая куртка',
      if (first('wind_gusts_10m_max') >= 15) '💨 сильные порывы ветра',
      if (first('uv_index_max') >= 5) '🕶️ высокий УФ',
      if (first('temperature_2m_min') <= 0 && first('temperature_2m_max') >= -2)
        '🚗 возможна гололедица',
    ];
    final code = _r(c['weather_code']);
    final w = wmo(code, _r(c['is_day']) == 1);
    String hm(String k) {
      final s = (d[k] as List).first as String? ?? '';
      return s.length >= 16 ? s.substring(11, 16) : '';
    }

    return Weather(
      place: place,
      desc: w.$2,
      icon: w.$1,
      temp: _r(c['temperature_2m']),
      feels: feels.round(),
      max: first('temperature_2m_max').round(),
      min: first('temperature_2m_min').round(),
      rain: rainDay,
      wind: _r(c['wind_speed_10m']),
      sunrise: hm('sunrise'),
      sunset: hm('sunset'),
      hours: hours,
      advice: advice,
    );
  }

  String get spoken =>
      'Погода${place.isNotEmpty ? ' в $place' : ''}: ${desc.toLowerCase()}, '
      '$temp°, ощущается как $feels°. Днём до $max°, вероятность осадков $rain%. '
      '${advice.map((a) => a.substring(a.indexOf(' ') + 1)).join(', ')}';
}

const _wmo = <int, (String, String)>{
  0: ('☀️', 'Ясно'), 1: ('🌤️', 'Почти ясно'), 2: ('⛅', 'Переменная облачность'),
  3: ('☁️', 'Пасмурно'), 45: ('🌫️', 'Туман'), 48: ('🌫️', 'Изморозь и туман'),
  51: ('🌦️', 'Слабая морось'), 53: ('🌦️', 'Морось'), 55: ('🌧️', 'Сильная морось'),
  56: ('🌧️', 'Ледяная морось'), 57: ('🌧️', 'Ледяная морось'),
  61: ('🌦️', 'Небольшой дождь'), 63: ('🌧️', 'Дождь'), 65: ('🌧️', 'Сильный дождь'),
  66: ('🌧️', 'Ледяной дождь'), 67: ('🌧️', 'Сильный ледяной дождь'),
  71: ('🌨️', 'Небольшой снег'), 73: ('🌨️', 'Снег'), 75: ('❄️', 'Сильный снег'),
  77: ('🌨️', 'Снежная крупа'), 80: ('🌦️', 'Ливень'), 81: ('🌧️', 'Ливни'),
  82: ('⛈️', 'Сильные ливни'), 85: ('🌨️', 'Снегопад'), 86: ('❄️', 'Сильный снегопад'),
  95: ('⛈️', 'Гроза'), 96: ('⛈️', 'Гроза с градом'), 99: ('⛈️', 'Сильная гроза с градом'),
};
const _night = <int, String>{0: '🌙', 1: '🌙', 2: '☁️', 51: '🌧️', 53: '🌧️', 61: '🌧️', 80: '🌧️'};

(String, String) wmo(int code, bool isDay) {
  final w = _wmo[code] ?? ('🌡️', '');
  if (!isDay && _night.containsKey(code)) return (_night[code]!, w.$2);
  return w;
}
