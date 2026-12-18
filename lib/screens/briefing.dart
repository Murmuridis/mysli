import 'dart:async';

import 'package:flutter/material.dart';

import '../briefing.dart';
import '../daily.dart';
import '../native.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';

/// Утренний брифинг: погода, три новости, три факта для разговора,
/// три совета психолога и мысль дня из этого же приложения.
class BriefingScreen extends StatefulWidget {
  const BriefingScreen({super.key});

  @override
  State<BriefingScreen> createState() => _BriefingScreenState();
}

enum _WState { loading, needPermission, error, ready }

class _BriefingScreenState extends State<BriefingScreen>
    with WidgetsBindingObserver {
  Brief? _brief;
  bool _loading = true;
  String? _date; // null — свежий выпуск
  List<String> _days = const [];

  Weather? _weather;
  _WState _w = _WState.loading;

  Quote? _quote;
  bool _speaking = false;
  Timer? _speakTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAll().then((_) => _maybeAutoplay());
    _askNotificationsOnce();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Открыли из уведомления (кнопка «Слушать» или нажатие при включённом
    // автоматическом чтении) — освежить выпуск и сразу читать вслух.
    if (state == AppLifecycleState.resumed) {
      _loadAll().then((_) => _maybeAutoplay());
    }
  }

  Future<void> _maybeAutoplay() async {
    if (!await Native.consumeAutoplay() || !mounted || _speaking) return;
    if (_brief != null) await _toggleSpeak();
  }

  /// Утреннее напоминание включено по умолчанию: один раз попросить
  /// разрешение на уведомления.
  Future<void> _askNotificationsOnce() async {
    final st = Store.instance;
    if (!BriefReminder.enabled || st.setting('brief_perm_asked') == '1') return;
    await st.setSetting('brief_perm_asked', '1');
    await Native.requestNotificationPermission();
    await BriefReminder.sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _speakTimer?.cancel();
    if (_speaking) Native.speakStop();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadBrief(), _loadWeather(), _loadQuote()]);
  }

  Future<void> _loadBrief() async {
    setState(() => _loading = true);
    final results = await Future.wait([Briefing.load(_date), Briefing.days()]);
    if (!mounted) return;
    setState(() {
      _brief = results[0] as Brief?;
      final d = results[1] as List<String>;
      if (d.isNotEmpty) _days = d;
      _loading = false;
    });
  }

  Future<void> _loadWeather({bool ask = false}) async {
    setState(() => _w = _WState.loading);
    try {
      final w = await Briefing.weather(ask: ask);
      if (w != null) {
        final tip = w.advice.isEmpty ? '' : ', ${w.advice.first}';
        Native.saveMorning('${w.icon} ${w.temp}° ${w.desc.toLowerCase()}$tip');
      }
      if (!mounted) return;
      setState(() {
        _weather = w;
        _w = w == null ? _WState.needPermission : _WState.ready;
      });
    } catch (_) {
      if (mounted) setState(() => _w = _WState.error);
    }
  }

  Future<void> _loadQuote() async {
    final pool = await Store.instance.dailyPool();
    final q = Daily.forDay(Daily.order(pool), DateTime.now());
    if (mounted) setState(() => _quote = q);
  }

  void _go(String? date) {
    setState(() => _date = (date != null && _days.isNotEmpty && date == _days.first) ? null : date);
    _loadBrief();
  }

  // ---------------------------------------------------------------- озвучка

  String _spokenText(Brief b) {
    final parts = <String>[
      [b.weekday, _human(b.date)].where((s) => s.isNotEmpty).join(', '),
      _greeting(b),
      if (_weather != null && _date == null) _weather!.spoken,
      'Главные новости.',
      for (final n in b.news) '${n.cat}. ${n.title}. ${n.text}',
      'Факты для разговора.',
      for (final f in b.facts) '${f.forWhom == 'Жене' ? 'Мурочке' : f.forWhom}. ${f.title}. ${f.text}',
      'Советы психолога.',
      for (var i = 0; i < b.tips.length; i++)
        '${i + 1}. ${b.tips[i].title}. ${b.tips[i].text} Сегодня: ${b.tips[i].todo}',
      if (_quote != null) 'Мысль дня. ${_quote!.text} ${_quote!.author}',
    ];
    return parts.join('\n\n');
  }

  Future<void> _toggleSpeak() async {
    final b = _brief;
    if (b == null) return;
    if (_speaking) {
      await Native.speakStop();
      _speakTimer?.cancel();
      setState(() => _speaking = false);
      return;
    }
    await Native.speak(_spokenText(b), russian: true);
    setState(() => _speaking = true);
    _speakTimer?.cancel();
    _speakTimer = Timer.periodic(const Duration(milliseconds: 800), (t) async {
      final s = await Native.speakState();
      if (!mounted) {
        t.cancel();
        return;
      }
      if (s == 'no_voice' && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Нет русского голоса: установите его в настройках '
                'синтеза речи Android')));
      }
      if (s != 'speaking') {
        t.cancel();
        setState(() => _speaking = false);
      }
    });
  }

  // ---------------------------------------------------------------- вид

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = _brief;
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
        children: [
          _header(b, scheme),
          const SizedBox(height: 12),
          if (_date == null) _weatherCard(scheme),
          if (_loading && b == null)
            const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()))
          else if (b == null)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: EmptyHint(
                  icon: Icons.cloud_off_outlined,
                  text: 'Выпуск не загрузился. Проверьте интернет и потяните '
                      'экран вниз, чтобы обновить.'),
            )
          else ...[
            _section('3', 'главные новости', scheme),
            for (final n in b.news) _NewsTile(n),
            _section('3', 'факта для разговора', scheme),
            for (final f in b.facts) _factCard(f, scheme),
            _section('3', 'совета психолога', scheme),
            for (var i = 0; i < b.tips.length; i++) _tipCard(i, b.tips[i], scheme),
          ],
          if (_quote != null) _quoteCard(_quote!, scheme),
          if (b != null) _footer(b, scheme),
        ],
      ),
    );
  }

  static const _months = [
    'января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля',
    'августа', 'сентября', 'октября', 'ноября', 'декабря'
  ];
  static String _human(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? '' : '${d.day} ${_months[d.month - 1]}';
  }

  /// Приветствие всегда для двоих: «Бася и Мурочка, …».
  static String _greeting(Brief b) {
    final g = b.greeting.trim();
    if (g.isEmpty) return 'Хорошего дня, Бася и Мурочка!';
    if (g.contains('Мурочка')) return g;
    final rest = g.replaceFirst(RegExp(r'^Бася[,!]?\s*'), '');
    if (rest.isEmpty) return 'Бася и Мурочка, доброе утро!';
    return 'Бася и Мурочка, ${rest[0].toLowerCase()}${rest.substring(1)}';
  }

  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Widget _header(Brief? b, ColorScheme scheme) {
    final i = b == null ? -1 : _days.indexOf(b.date);
    final canPrev = i >= 0 && i < _days.length - 1;
    final canNext = i > 0;
    final today = _iso(DateTime.now());
    final stale = b != null && _date == null && b.date != today;
    return Column(children: [
      Row(children: [
        IconButton(
          tooltip: 'Предыдущий выпуск',
          onPressed: canPrev ? () => _go(_days[i + 1]) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Column(children: [
            Text(
                (b?.weekday.isNotEmpty == true ? b!.weekday : 'Брифинг')
                    .toUpperCase(),
                style: TextStyle(
                    letterSpacing: 2,
                    fontSize: 12.5,
                    color: scheme.primary,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(b == null ? 'МурДень' : _human(b.date),
                style: const TextStyle(
                    fontFamily: quoteFont,
                    fontSize: 30,
                    fontWeight: FontWeight.w700)),
          ]),
        ),
        IconButton(
          tooltip: 'Следующий выпуск',
          onPressed: canNext ? () => _go(_days[i - 1]) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ]),
      if (b != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
          child: Text(_greeting(b),
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontStyle: FontStyle.italic,
                  fontSize: 16,
                  color: scheme.onSurfaceVariant)),
        ),
      if (stale)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Свежий выпуск ещё готовится — показан предыдущий',
              style: TextStyle(fontSize: 13, color: scheme.secondary)),
        ),
      if (b?.offline == true)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Нет связи — показан сохранённый выпуск',
              style: TextStyle(fontSize: 13, color: scheme.secondary)),
        ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
        FilledButton.tonalIcon(
          onPressed: b == null ? null : _toggleSpeak,
          icon: Icon(_speaking ? Icons.stop : Icons.volume_up_outlined),
          label: Text(_speaking ? 'Остановить' : 'Слушать брифинг'),
        ),
        if (_date != null)
          TextButton.icon(
            onPressed: () => _go(null),
            icon: const Icon(Icons.today_outlined),
            label: const Text('К сегодняшнему'),
          ),
      ]),
    ]);
  }

  Widget _card(Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 10), child: child),
      );

  Widget _section(String n, String title, ColorScheme scheme) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
        child: Row(children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: scheme.secondary.withValues(alpha: 0.18),
            child: Text(n,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.secondary)),
          ),
          const SizedBox(width: 8),
          Text(title.toUpperCase(),
              style: TextStyle(
                  fontSize: 12.5,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant)),
        ]),
      );

  Widget _label(String t, ColorScheme scheme) => Text(t.toUpperCase(),
      style: TextStyle(
          fontSize: 11.5,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w700,
          color: scheme.primary));

  TextStyle get _title => const TextStyle(
      fontFamily: quoteFont, fontSize: 19, fontWeight: FontWeight.w700, height: 1.25);
  TextStyle get _body => const TextStyle(fontSize: 15.5, height: 1.4);

  Widget _weatherCard(ColorScheme scheme) {
    final muted = TextStyle(fontSize: 14, color: scheme.onSurfaceVariant);
    switch (_w) {
      case _WState.loading:
        return _card(Row(children: [
          const SizedBox(
              width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Text('Погода…', style: muted),
        ]));
      case _WState.needPermission:
        return _card(Row(children: [
          const Text('🌤️', style: TextStyle(fontSize: 30)),
          const SizedBox(width: 12),
          Expanded(
              child: Text('Чтобы показать погоду, нужно примерное '
                  'местоположение (район, без точного GPS).', style: muted)),
          TextButton(
              onPressed: () => _loadWeather(ask: true),
              child: const Text('Разрешить')),
        ]));
      case _WState.error:
        return _card(Row(children: [
          Expanded(child: Text('Погода сейчас не загрузилась.', style: muted)),
          TextButton(onPressed: _loadWeather, child: const Text('Обновить')),
        ]));
      case _WState.ready:
        final w = _weather!;
        final b = TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurface);
        return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(w.icon, style: const TextStyle(fontSize: 44)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${w.temp}°',
                    style: const TextStyle(
                        fontFamily: quoteFont, fontSize: 40, fontWeight: FontWeight.w700, height: 1)),
                const SizedBox(height: 4),
                Text.rich(TextSpan(children: [
                  if (w.place.isNotEmpty) TextSpan(text: '${w.place} · ', style: b),
                  TextSpan(text: w.desc),
                ]), style: muted),
              ]),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 14, runSpacing: 4, children: [
            Text.rich(TextSpan(children: [const TextSpan(text: 'Ощущается '), TextSpan(text: '${w.feels}°', style: b)]), style: muted),
            Text.rich(TextSpan(children: [const TextSpan(text: 'Днём '), TextSpan(text: '${w.max}°', style: b), const TextSpan(text: ' / ночью '), TextSpan(text: '${w.min}°', style: b)]), style: muted),
            Text.rich(TextSpan(children: [const TextSpan(text: 'Ветер '), TextSpan(text: '${w.wind} м/с', style: b)]), style: muted),
            Text.rich(TextSpan(children: [const TextSpan(text: 'Осадки '), TextSpan(text: '${w.rain}%', style: b)]), style: muted),
            if (w.sunrise.isNotEmpty) Text('🌅 ${w.sunrise} · 🌇 ${w.sunset}', style: muted),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            for (final h in w.hours)
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(children: [
                    Text('${h.hour.toString().padLeft(2, '0')}:00',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                    Text(wmo(h.code, h.isDay).$1, style: const TextStyle(fontSize: 18)),
                    Text('${h.temp}°', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    Text(h.rain >= 20 ? '${h.rain}%' : '',
                        style: TextStyle(fontSize: 11, color: scheme.primary)),
                  ]),
                ),
              ),
          ]),
          if (w.advice.isNotEmpty) ...[
            const Divider(height: 22),
            Text(w.advice.join(' · '), style: const TextStyle(fontSize: 14.5)),
          ],
        ]));
    }
  }

  Widget _factCard(Fact f, ColorScheme scheme) => _card(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: scheme.secondary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text((f.forWhom == 'Жене' ? 'Мурочке' : f.forWhom).toUpperCase(),
                style: TextStyle(
                    fontSize: 11.5,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w700,
                    color: scheme.secondary)),
          ),
          const SizedBox(height: 6),
          Text(f.title, style: _title),
          const SizedBox(height: 6),
          Text(f.text, style: _body),
          if (f.hook.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: scheme.secondary, width: 3))),
              child: Text('«${f.hook.replaceAll(RegExp(r'^«|»$'), '')}»',
                  style: TextStyle(
                      fontStyle: FontStyle.italic,
                      fontSize: 15,
                      color: scheme.onSurfaceVariant)),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => Native.share('${f.title}\n\n${f.text}'),
              icon: const Icon(Icons.share_outlined, size: 18),
              label: const Text('Поделиться'),
            ),
          ),
        ],
      ));

  Widget _tipCard(int i, Tip t, ColorScheme scheme) => _card(Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: Text('${i + 1}',
                style: TextStyle(
                    fontFamily: quoteFont,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: scheme.secondary)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title, style: _title),
              const SizedBox(height: 6),
              Text(t.text, style: _body),
              if (t.todo.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8, bottom: 4),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(
                        text: 'Сегодня: ',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: scheme.primary)),
                    TextSpan(text: t.todo),
                  ]), style: const TextStyle(fontSize: 14.5)),
                ),
            ]),
          ),
        ],
      ));

  Widget _quoteCard(Quote q, ColorScheme scheme) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Card(
          child: Container(
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: scheme.secondary.withValues(alpha: 0.55), width: 1),
            ),
            child: Column(children: [
              _label('Мудрая мысль дня', scheme),
              const SizedBox(height: 14),
              QuoteText(quote: q, fontSize: 20),
              const SizedBox(height: 6),
              QuoteActions(quote: q, onChanged: _loadQuote),
            ]),
          ),
        ),
      );

  Widget _footer(Brief b, ColorScheme scheme) {
    final g = b.generated?.toLocal();
    final when = g == null
        ? ''
        : 'Выпуск собран ${g.day} ${_months[g.month - 1]} в '
            '${g.hour.toString().padLeft(2, '0')}:${g.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Text(
        [when, if (!b.ai) 'без ИИ, из запаса'].where((s) => s.isNotEmpty).join(' · '),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// Новость одной строкой: заголовок, под ним источник. По нажатию
/// раскрывается пересказ и ссылка на источник.
class _NewsTile extends StatefulWidget {
  final NewsItem n;
  const _NewsTile(this.n);

  @override
  State<_NewsTile> createState() => _NewsTileState();
}

class _NewsTileState extends State<_NewsTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = widget.n;
    final muted = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(n.title,
                              maxLines: _open ? 3 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  height: 1.3)),
                          const SizedBox(height: 2),
                          Text(n.source, style: muted),
                        ]),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.expand_more,
                        color: _open ? scheme.primary : scheme.onSurfaceVariant),
                  ),
                ]),
              ),
              if (_open) ...[
                const Divider(height: 18),
                if (n.text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(n.text,
                        style: const TextStyle(fontSize: 15.5, height: 1.4)),
                  ),
                if (n.why.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 6),
                    child: Text(n.why,
                        style: TextStyle(
                            fontSize: 14, color: scheme.onSurfaceVariant)),
                  ),
                if (n.url.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => Native.openUrl(n.url),
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: Text('Читать у источника: ${n.source}'),
                    ),
                  ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
