import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native.dart';
import 'screens/journal.dart';
import 'screens/share_card.dart';
import 'store.dart';
import 'theme.dart';

/// Знак приложения: две кавычки «❝», нарисованные кругами с хвостиками.
class QuoteMark extends StatelessWidget {
  final double size;
  final Color? color;
  const QuoteMark({super.key, this.size = 22, this.color});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size * 0.8),
      painter: _QuotePainter(color ?? Theme.of(context).colorScheme.secondary),
    );
  }
}

class _QuotePainter extends CustomPainter {
  final Color color;
  _QuotePainter(this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = color;
    final r = s.width * 0.2;
    for (final cx in [s.width * 0.26, s.width * 0.74]) {
      final c = Offset(cx, s.height - r * 1.15);
      canvas.drawCircle(c, r, p);
      // хвостик кавычки — вверх и вправо
      final path = Path()
        ..moveTo(c.dx - r, c.dy)
        ..quadraticBezierTo(c.dx - r * 1.05, c.dy - r * 2.6, c.dx + r * 0.9,
            c.dy - r * 3.1)
        ..lineTo(c.dx + r * 0.95, c.dy - r * 2.55)
        ..quadraticBezierTo(c.dx - r * 0.1, c.dy - r * 2.1, c.dx + r * 0.2,
            c.dy - r * 0.6)
        ..close();
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_QuotePainter old) => old.color != color;
}

/// Тонкая золотая черта с ромбиком посередине.
class Ornament extends StatelessWidget {
  final double width;
  const Ornament({super.key, this.width = 180});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.secondary;
    Widget line() => Expanded(
          child: Container(height: 1, color: c.withValues(alpha: 0.7)),
        );
    Widget diamond(double d) => Transform.rotate(
          angle: 0.785398,
          child: Container(width: d, height: d, color: c),
        );
    return SizedBox(
      width: width,
      child: Row(children: [
        line(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            diamond(3.5),
            const SizedBox(width: 6),
            diamond(6.5),
            const SizedBox(width: 6),
            diamond(3.5),
          ]),
        ),
        line(),
      ]),
    );
  }
}

double textScale() =>
    double.tryParse(Store.instance.setting('text_scale', '1.0')) ?? 1.0;

/// Красиво набранная цитата: буквица-кавычка, текст, автор.
class QuoteText extends StatelessWidget {
  final Quote quote;
  final double fontSize;
  final bool showSource;
  const QuoteText({
    super.key,
    required this.quote,
    this.fontSize = 23,
    this.showSource = true,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = fontSize * textScale();
    // Если автор уже в начале названия источника («Ларошфуко. Избранные
    // афоризмы» под «Франсуа де Ларошфуко») — повторять его не нужно.
    var source = quote.sourceName;
    if (quote.author.isNotEmpty && source.startsWith(quote.author)) {
      source = source
          .substring(quote.author.length)
          .replaceFirst(RegExp(r'^[\s.,:—–-]+'), '');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(
          quote.text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: quoteFont,
            fontSize: size,
            height: 1.45,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 18),
        if (quote.author.isNotEmpty)
          Text(
            quote.author,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: quoteFont,
              fontStyle: FontStyle.italic,
              fontSize: size * 0.72,
              color: scheme.primary,
            ),
          ),
        if (showSource && source.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            source,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

/// Действия с цитатой: избранное, поделиться, озвучить, размышление.
class QuoteActions extends StatelessWidget {
  final Quote quote;
  final VoidCallback? onChanged;
  final List<Widget> extra;
  const QuoteActions({
    super.key,
    required this.quote,
    this.onChanged,
    this.extra = const [],
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: quote.favorite ? 'Убрать из избранного' : 'В избранное',
          icon: Icon(quote.favorite ? Icons.favorite : Icons.favorite_border,
              color: scheme.primary),
          onPressed: () async {
            await Store.instance.setFavorite(quote.id, !quote.favorite);
            onChanged?.call();
          },
        ),
        IconButton(
          tooltip: 'Поделиться',
          icon: const Icon(Icons.share_outlined),
          onPressed: () => shareQuote(context, quote),
        ),
        SpeakButton(quote: quote),
        IconButton(
          tooltip: 'Размышление',
          icon: const Icon(Icons.edit_note),
          onPressed: () => reflect(context, quote),
        ),
        ...extra,
      ],
    );
  }
}

/// «Поделиться»: текстом или красивой карточкой-картинкой.
Future<void> shareQuote(BuildContext context, Quote quote) async {
  final how = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.notes),
          title: const Text('Текстом'),
          subtitle: const Text('В мессенджер, письмо, заметки'),
          onTap: () => Navigator.pop(c, 'text'),
        ),
        ListTile(
          leading: const Icon(Icons.image_outlined),
          title: const Text('Картинкой'),
          subtitle: const Text('Открытка с цитатой — можно выбрать оформление'),
          onTap: () => Navigator.pop(c, 'image'),
        ),
        ListTile(
          leading: const Icon(Icons.copy_outlined),
          title: const Text('Скопировать'),
          onTap: () => Navigator.pop(c, 'copy'),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (!context.mounted) return;
  if (how == 'text') {
    await Native.share(quote.shareText);
  } else if (how == 'copy') {
    await Clipboard.setData(ClipboardData(text: quote.shareText));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Цитата скопирована')));
    }
  } else if (how == 'image') {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => ShareCardScreen(quote: quote)));
  }
}

/// Озвучить цитату (синтезатор речи телефона). Повторное нажатие — стоп.
class SpeakButton extends StatefulWidget {
  final Quote quote;
  final Color? color;
  const SpeakButton({super.key, required this.quote, this.color});

  @override
  State<SpeakButton> createState() => _SpeakButtonState();
}

class _SpeakButtonState extends State<SpeakButton> {
  bool _speaking = false;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    if (_speaking) Native.speakStop();
    super.dispose();
  }

  @override
  void didUpdateWidget(SpeakButton old) {
    super.didUpdateWidget(old);
    if (old.quote.id != widget.quote.id && _speaking) _stop();
  }

  void _stop() {
    _poll?.cancel();
    Native.speakStop();
    if (mounted) setState(() => _speaking = false);
  }

  Future<void> _start() async {
    final q = widget.quote;
    final text = q.author.isEmpty ? q.text : '${q.text}\n${q.author}.';
    setState(() => _speaking = true);
    await Native.speak(text, russian: q.russian);
    var waited = 0;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 400), (t) async {
      waited++;
      final st = await Native.speakState();
      if (!mounted) {
        t.cancel();
        return;
      }
      if (st == 'no_voice') {
        t.cancel();
        setState(() => _speaking = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(q.russian
                ? 'В телефоне нет русского голоса. Установите его: Настройки '
                    '→ Язык → Синтез речи.'
                : 'В телефоне нет английского голоса для озвучки.')));
      } else if (st == 'stopped' && waited > 3) {
        t.cancel();
        setState(() => _speaking = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: _speaking ? 'Остановить' : 'Прочитать вслух',
      icon: Icon(_speaking ? Icons.stop_circle_outlined : Icons.volume_up_outlined,
          color: widget.color),
      onPressed: _speaking ? _stop : _start,
    );
  }
}

/// Выбор размера виджета и добавление его на рабочий стол.
/// Возвращает true, если телефон принял запрос.
Future<bool> chooseWidget(BuildContext context) async {
  final supported = await Native.widgetSupported();
  if (!context.mounted) return false;
  final size = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) {
      final scheme = Theme.of(c).colorScheme;
      Widget option(String id, String title, String sub, double w, double h,
              int lines) =>
          Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.pop(c, id),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  SizedBox(
                    width: 92,
                    height: 72,
                    child: Center(child: _WidgetPreview(w: w, h: h, lines: lines)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(sub,
                            style: TextStyle(
                                fontSize: 13, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  const Icon(Icons.add),
                ]),
              ),
            ),
          );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Размер виджета',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'После добавления размер можно менять: долгое нажатие на '
                'виджет и потянуть за края.',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              option('small', 'Маленький · 2×2',
                  'Квадратик с цитатой — для коротких мыслей', 46, 46, 3),
              option('medium', 'Средний · 4×2',
                  'Полоса во всю ширину экрана', 88, 44, 3),
              option('large', 'Большой · 4×4',
                  'Крупный текст, дата и автор', 72, 72, 6),
              const SizedBox(height: 8),
              const Text('Утро для двоих',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Text('Приветствие, погода и новости дня.',
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              option('tea_small', '«Тёплый чай» · 2×2',
                  'Квадрат: приветствие, погода, главная новость', 46, 46, 4),
              option('tea_wide', '«Тёплый чай» · 4×2',
                  'Две новости, на всю ширину', 88, 44, 4),
              option('paper_small', '«Газета» · 2×2',
                  'Квадрат в виде газетной шапки', 46, 46, 4),
              option('paper_wide', '«Газета» · 4×2',
                  'Две новости, строгое оформление', 88, 44, 4),
            ],
          ),
        ),
      );
    },
  );
  if (size == null || !context.mounted) return false;
  final ok = supported && await Native.pinWidget(size);
  if (!ok && context.mounted) {
    final morning = size.contains('_');
    final name = switch (size) {
      'small' => 'маленький',
      'large' => 'большой',
      'tea_small' => '«Тёплый чай» 2×2',
      'tea_wide' => '«Тёплый чай» 4×2',
      'paper_small' => '«Газета» 2×2',
      'paper_wide' => '«Газета» 4×2',
      _ => 'средний',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text('Добавьте вручную: долгое нажатие на рабочий стол → '
            'Виджеты → «МурДень» → «${morning ? 'Утро для двоих' : 'Мысль дня'} · $name».')));
  }
  return ok;
}

/// Схематичный рисунок виджета для окна выбора.
class _WidgetPreview extends StatelessWidget {
  final double w, h;
  final int lines;
  const _WidgetPreview({required this.w, required this.h, required this.lines});

  @override
  Widget build(BuildContext context) {
    const text = Color(0xFFF1E9D8), gold = Color(0xFFD4A85A);
    return Container(
      width: w,
      height: h,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1C2541), Color(0xFF0B132B)]),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < lines; i++)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 1.6),
              height: 2.6,
              width: (w - 14) * (i == lines - 1 ? 0.55 : 0.9),
              color: text.withValues(alpha: 0.75),
            ),
          const SizedBox(height: 3),
          Container(height: 2.2, width: (w - 14) * 0.35, color: gold),
        ],
      ),
    );
  }
}

/// Пункт нижнего меню.
class NavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const NavItem(this.icon, this.selectedIcon, this.label);
}

/// Компактное нижнее меню: 50 точек вместо стандартных 80.
/// Выбранный пункт — цветом и подложкой под значком.
class CompactNavBar extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  final List<NavItem> items;
  const CompactNavBar(
      {super.key,
      required this.selected,
      required this.onSelect,
      required this.items});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bg = theme.navigationBarTheme.backgroundColor ?? scheme.surface;
    return Material(
      color: bg,
      child: SafeArea(
        top: false,
        child: MediaQuery(
          // Подписи не увеличиваем вместе с системным шрифтом.
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: SizedBox(
            height: 50,
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: InkResponse(
                    onTap: () => onSelect(i),
                    radius: 34,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 44,
                          height: 24,
                          decoration: BoxDecoration(
                            color: i == selected
                                ? scheme.primary.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            i == selected ? items[i].selectedIcon : items[i].icon,
                            size: 20,
                            color: i == selected
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].label,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: uiFont,
                            fontSize: 10.5,
                            fontWeight:
                                i == selected ? FontWeight.w700 : FontWeight.w500,
                            color: i == selected
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Пустой экран с подсказкой.
class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyHint({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: c),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: c)),
        ]),
      ),
    );
  }
}
