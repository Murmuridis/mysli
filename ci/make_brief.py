#!/usr/bin/env python3
"""Собирает утренний брифинг.

1. Читает ленты новостей из ci/feeds.json (только стандартная библиотека).
2. Просит Claude выбрать по одной главной новости в каждой рубрике,
   пересказать её по-русски и придумать три факта и три совета психолога.
3. Берёт мысль дня из assets/data/quotes.json (для веб-версии;
   приложение показывает свою мысль дня).
4. Пишет briefing/today.json, архив briefing/archive/ГГГГ-ММ-ДД.json
   и список дней briefing/days.json.

Если нет ни GEMINI_API_KEY (бесплатно), ни ANTHROPIC_API_KEY (платно) или API не ответил, брифинг всё равно
собирается: новости — заголовками из лент, факты и советы — из ci/fallback.json.

Погода в брифинг не входит: страница берёт её сама по GPS телефона.

Запуск:  python3 ci/make_brief.py [--date 2026-12-16] [--offline test/fixtures]
"""
from __future__ import annotations

import argparse
import datetime as dt
import email.utils
import hashlib
import html
import json
import os
import re
import sys
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent.parent
SITE_DATA = ROOT / "briefing"            # приложение читает отсюда через raw.githubusercontent.com
HISTORY = ROOT / "briefing" / "history.json"
TZ = ZoneInfo("Europe/Amsterdam")
QUOTES_URL = "https://raw.githubusercontent.com/Murmuridis/mysli/main/assets/data/quotes.json"
MODELS = [m for m in [os.environ.get("BRIEF_MODEL"), "claude-sonnet-5-5", "claude-haiku-5-5"] if m]
UA = "Mozilla/5.0 (brifing; +https://github.com/Murmuridis/brifing)"

WEEKDAYS = ["понедельник", "вторник", "среда", "четверг", "пятница", "суббота", "воскресенье"]
MONTHS = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля",
          "августа", "сентября", "октября", "ноября", "декабря"]


def log(*a):
    print(*a, file=sys.stderr, flush=True)


# ---------------------------------------------------------------- ленты
def fetch(url: str, timeout=25) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "*/*"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def clean(s: str | None, limit=400) -> str:
    if not s:
        return ""
    s = re.sub(r"<[^>]+>", " ", s)
    s = html.unescape(s)
    s = re.sub(r"\s+", " ", s).strip()
    return s[:limit]


def parse_date(s: str | None):
    if not s:
        return None
    s = s.strip()
    try:
        d = email.utils.parsedate_to_datetime(s)
    except Exception:
        try:
            d = dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
        except Exception:
            return None
    if d.tzinfo is None:
        d = d.replace(tzinfo=dt.timezone.utc)
    return d


def local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def parse_feed(data: bytes, source: str):
    root = ET.fromstring(data)
    items = []
    for el in root.iter():
        name = local(el.tag)
        if name not in ("item", "entry"):
            continue
        f = {}
        for ch in el:
            n = local(ch.tag)
            if n == "link":
                f.setdefault("link", (ch.text or "").strip() or ch.get("href", ""))
            elif n in ("title", "description", "summary", "pubDate", "published", "updated", "date"):
                f.setdefault(n, ch.text or "")
            elif n == "encoded" and "description" not in f:
                f["description"] = ch.text or ""
        title = clean(f.get("title"), 200)
        if not title:
            continue
        items.append({
            "title": title,
            "summary": clean(f.get("description") or f.get("summary"), 350),
            "url": f.get("link", "").strip(),
            "source": source,
            "time": parse_date(f.get("pubDate") or f.get("published") or f.get("updated") or f.get("date")),
        })
    return items


def collect_news(cfg: dict, now: dt.datetime, offline: Path | None):
    out = {}
    for cat, c in cfg.items():
        if cat.startswith("_"):
            continue
        items = []
        for i, feed in enumerate(c["feeds"]):
            try:
                if offline:
                    p = offline / f"{cat}_{i}.xml"
                    if not p.exists():
                        continue
                    data = p.read_bytes()
                else:
                    data = fetch(feed["url"])
                got = parse_feed(data, feed["name"])
                log(f"  {cat}: {feed['name']}: {len(got)}")
                items += got[:25]
            except Exception as e:  # лента недоступна — не беда
                log(f"  {cat}: {feed['name']}: ошибка {e}")
        fresh = [x for x in items if x["time"] and now - x["time"] < dt.timedelta(hours=30)]
        pool = fresh if len(fresh) >= 3 else items
        seen, uniq = set(), []
        for x in sorted(pool, key=lambda x: x["time"] or now - dt.timedelta(days=9), reverse=True):
            k = x["title"].lower()[:60]
            if k not in seen:
                seen.add(k)
                uniq.append(x)
        out[cat] = {"title": c["title"], "items": uniq[:30]}
    return out


# ---------------------------------------------------------------- мысль дня
def day_number(d: dt.date) -> int:
    return (d - dt.date(2000, 1, 1)).days


def pick_quote(day: dt.date, offline: Path | None):
    try:
        local_db = ROOT / "assets" / "data" / "quotes.json"
        raw = local_db.read_bytes() if local_db.exists() else fetch(QUOTES_URL, 40)
        db = json.loads(raw)
    except Exception as e:
        log("Цитаты недоступны:", e)
        return None
    srcs = {s["k"]: s for s in db.get("sources", [])}
    pool = [q for q in db["quotes"]
            if re.search("[а-яА-Я]", q["t"]) and 30 <= len(q["t"]) <= 320 and "\n" not in q["t"].strip()]
    pool.sort(key=lambda q: hashlib.sha1(q["t"].encode()).hexdigest())
    if not pool:
        return None
    q = pool[day_number(day) % len(pool)]
    s = srcs.get(q.get("s"), {})
    return {"text": q["t"].strip(), "author": q.get("a") or "", "source": s.get("n", ""), "url": s.get("u", "")}


# ---------------------------------------------------------------- Claude
PROMPT = """Ты — редактор утреннего брифинга для Майка. Он живёт в Нидерландах (Северный Брабант), \
работает менеджером по продажам в Vanderlande (багажные системы и досмотр в аэропортах), \
говорит по-русски, учит нидерландский. Его зовут «Бася», жену — Женя, дома — «Мурочка». Брифинг они читают вдвоём утром за кофе: обращайся сразу к обоим, «Бася и Мурочка», на «вы» во множественном числе («вам», «попробуйте вместе»), а не только к нему.

Сегодня {date_human}, {weekday}.

НОВОСТИ. Ниже свежие материалы из лент, по рубрикам. В каждой рубрике выбери ОДНУ самую важную \
новость дня (значимую для многих людей, а не курьёз) и перескажи её по-русски нейтрально, \
без оценок, только по тексту материала, ничего не добавляя от себя. Для рубрики «avia» выбирай \
то, что интересно человеку из отрасли аэропортов и обработки багажа, если такое есть.
{news_block}

ФАКТЫ. Придумай три интересных, проверенных, общеизвестных в науке факта для лёгкого разговора: \
один для разговора с Мурочкой (тёплый, удивительный: природа, еда, путешествия, история, вино, Франция, \
Бельгия), один для коллег (авиация, аэропорты, техника, бизнес, нидерландская культура), \
один для всех — связанный с сегодняшней датой или сезоном. Никакой политики, никаких сомнительных \
цифр: если не уверен в числе — не называй его.

СОВЕТЫ ПСИХОЛОГА. Три практических совета с опорой на доказательную психологию (КПТ, \
осознанность, исследования отношений, управление стрессом и вниманием): один про работу, \
один про отношения в паре, один про себя. Каждый — с конкретным маленьким действием на сегодня, которое можно сделать вдвоём или в одиночку. Пиши для двоих («вы», «вместе»), без мужского или женского рода в обращении.

Не повторяй темы последних дней:
{recent}

Ответь ТОЛЬКО JSON без пояснений, по схеме:
{{
 "greeting": "одна короткая тёплая фраза на утро, начни точно с «Бася и Мурочка,», до 90 знаков",
 "news": [{{"id": "nl-3", "title": "заголовок по-русски", "text": "2–3 предложения", "why": "чем это важно, одно предложение"}}],
 "facts": [{{"for": "Мурочке" | "Коллегам" | "Всем", "title": "...", "text": "2–3 предложения", "hook": "фраза, чтобы начать разговор"}}],
 "tips": [{{"title": "...", "text": "2 предложения", "try": "что сделать сегодня"}}]
}}
Внутри строк JSON не используй прямые двойные кавычки (только «ёлочки») и переводы строк.
В "news" ровно по одной новости на рубрику, в порядке nl, ru, avia (пропусти рубрику, если в ней нет материалов)."""


def news_block(news: dict) -> str:
    lines = []
    for cat, c in news.items():
        lines.append(f"\n[{cat}] {c['title']}")
        if not c["items"]:
            lines.append("  (материалов нет)")
        for i, x in enumerate(c["items"]):
            lines.append(f"  {cat}-{i} | {x['source']} | {x['title']} — {x['summary']}")
    return "\n".join(lines)


def ask_gemini(prompt: str):
    """Бесплатный вариант: Google Gemini API (ключ GEMINI_API_KEY из Google AI Studio)."""
    key = os.environ.get("GEMINI_API_KEY")
    if not key:
        return None
    base = "https://generativelanguage.googleapis.com/v1beta"
    hdr = {"x-goog-api-key": key, "content-type": "application/json"}
    models = [m for m in [os.environ.get("GEMINI_MODEL")] if m]
    try:  # какие модели доступны сейчас: названия у Google меняются
        req = urllib.request.Request(f"{base}/models?pageSize=200", headers=hdr)
        with urllib.request.urlopen(req, timeout=30) as r:
            found = json.loads(r.read()).get("models", [])
        names = [m["name"].split("/", 1)[1] for m in found
                 if "generateContent" in m.get("supportedGenerationMethods", [])
                 and "flash" in m["name"]
                 and not any(x in m["name"] for x in ("image", "tts", "live", "audio", "embedding", "thinking", "robotics", "computer"))]
        # сначала устойчивые версии, потом превью; «lite» — в конец
        names.sort(key=lambda n: ("lite" in n, any(x in n for x in ("preview", "exp")), n))
        models += [n for n in names if n not in models][:4]
    except Exception as e:
        log(f"Gemini: список моделей не получен: {e}")
        models += ["gemini-flash-latest", "gemini-flash-lite-latest"]
    dead = set()  # модели, которых нет (404), повторно не пробуем
    for model, attempt in [(m, n) for m in models for n in range(2)]:
        if model in dead:
            continue
        body = json.dumps({
            "contents": [{"parts": [{"text": prompt}]}],
            "generationConfig": {"responseMimeType": "application/json",
                                 "maxOutputTokens": 8000, "temperature": 0.7},
        }).encode()
        req = urllib.request.Request(f"{base}/models/{model}:generateContent", data=body, headers=hdr)
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                resp = json.loads(r.read())
            parts = resp["candidates"][0]["content"]["parts"]
            text = "".join(p.get("text", "") for p in parts if not p.get("thought"))
            j = json.loads(text[text.index("{"): text.rindex("}") + 1])
            log(f"Gemini ({model}) ответил")
            return j
        except urllib.error.HTTPError as e:
            log(f"Gemini {model}: HTTP {e.code} {e.read()[:200]!r}")
            if e.code in (400, 403, 404):
                dead.add(model)
        except Exception as e:
            log(f"Gemini {model} (попытка {attempt + 1}): {e}")
    return None


def ask_ai(prompt: str):
    """Сначала бесплатный Gemini, если задан его ключ; иначе Claude."""
    return ask_gemini(prompt) or ask_claude(prompt)


def ask_claude(prompt: str):
    key = os.environ.get("ANTHROPIC_API_KEY")
    if not key:
        log("Нет ключа ИИ (GEMINI_API_KEY / ANTHROPIC_API_KEY) — беру запасной вариант")
        return None
    for model, attempt in [(m, n) for m in MODELS for n in range(3)]:
        body = json.dumps({
            "model": model, "max_tokens": 4000,
            "messages": [{"role": "user", "content": prompt}],
        }).encode()
        req = urllib.request.Request("https://api.anthropic.com/v1/messages", data=body, headers={
            "x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                resp = json.loads(r.read())
            text = "".join(b.get("text", "") for b in resp.get("content", []))
            j = json.loads(text[text.index("{"): text.rindex("}") + 1])
            log(f"Claude ({model}) ответил")
            return j
        except urllib.error.HTTPError as e:
            log(f"Claude {model}: HTTP {e.code} {e.read()[:300]!r}")
        except Exception as e:
            log(f"Claude {model} (попытка {attempt + 1}): {e}")
    return None


# ---------------------------------------------------------------- сборка
def rotate(lst, day: dt.date, n=3, salt=0):
    start = (day_number(day) * n + salt) % len(lst)
    return [lst[(start + i) % len(lst)] for i in range(n)]


def build(day: dt.date, offline: Path | None):
    now = dt.datetime.now(dt.timezone.utc)
    cfg = json.loads((ROOT / "ci" / "feeds.json").read_text())
    log("Ленты:")
    news = collect_news(cfg, now, offline)
    history = json.loads(HISTORY.read_text()) if HISTORY.exists() else []
    recent = "\n".join(f"- {h['date']}: факты — {', '.join(h.get('facts', []))}; советы — {', '.join(h.get('tips', []))}"
                       for h in history[-21:]) or "- (пока ничего)"

    prompt = PROMPT.format(
        date_human=f"{day.day} {MONTHS[day.month - 1]} {day.year}",
        weekday=WEEKDAYS[day.weekday()], news_block=news_block(news), recent=recent)
    ai = ask_ai(prompt)

    brief = {
        "date": day.isoformat(),
        "weekday": WEEKDAYS[day.weekday()],
        "generated": now.astimezone(TZ).isoformat(timespec="minutes"),
        "ai": bool(ai),
        "greeting": "",
        "news": [], "facts": [], "tips": [],
        "quote": pick_quote(day, offline),
    }

    if ai:
        g = clean(ai.get("greeting"), 140)
        if g and "Мурочка" not in g:
            g = re.sub(r"^Бася[,!]?\s*", "", g)
            g = "Бася и Мурочка, " + g[0].lower() + g[1:]
        brief["greeting"] = g
        for n in ai.get("news", [])[:3]:
            cat, _, idx = str(n.get("id", "")).partition("-")
            try:
                src = news[cat]["items"][int(idx)]
            except Exception:
                continue  # ссылку не выдумываем: без найденного материала новость не берём
            brief["news"].append({
                "cat": cat, "cat_title": news[cat]["title"],
                "title": clean(n.get("title"), 200), "text": clean(n.get("text"), 700),
                "why": clean(n.get("why"), 300), "source": src["source"], "url": src["url"]})
        brief["facts"] = [{k: clean(f.get(k), 600) for k in ("for", "title", "text", "hook")}
                          for f in ai.get("facts", [])[:3]]
        brief["tips"] = [{k: clean(t.get(k), 600) for k in ("title", "text", "try")}
                         for t in ai.get("tips", [])[:3]]

    # всё, чего не хватило, — из запаса
    fb = json.loads((ROOT / "ci" / "fallback.json").read_text())
    have = {n["cat"] for n in brief["news"]}
    for cat, c in news.items():
        if cat not in have and c["items"] and len(brief["news"]) < 3:
            x = c["items"][0]
            brief["news"].append({"cat": cat, "cat_title": c["title"], "title": x["title"],
                                  "text": x["summary"], "why": "", "source": x["source"], "url": x["url"]})
    order = {"nl": 0, "ru": 1, "avia": 2}
    brief["news"].sort(key=lambda n: order.get(n["cat"], 9))
    if len(brief["facts"]) < 3:
        brief["facts"] = rotate(fb["facts"], day)
    if len(brief["tips"]) < 3:
        brief["tips"] = rotate(fb["tips"], day, salt=1)
    if not brief["greeting"]:
        brief["greeting"] = "Хорошего дня, Бася и Мурочка!"

    history = [h for h in history if h["date"] != day.isoformat()]
    history.append({"date": day.isoformat(),
                    "facts": [f["title"] for f in brief["facts"]],
                    "tips": [t["title"] for t in brief["tips"]],
                    "news": [n["title"] for n in brief["news"]]})
    return brief, history[-60:]


def save(brief, history):
    (SITE_DATA / "archive").mkdir(parents=True, exist_ok=True)
    HISTORY.parent.mkdir(parents=True, exist_ok=True)
    dump = lambda p, o: p.write_text(json.dumps(o, ensure_ascii=False, indent=1) + "\n")
    dump(SITE_DATA / "today.json", brief)
    dump(SITE_DATA / "archive" / f"{brief['date']}.json", brief)
    days = sorted((p.stem for p in (SITE_DATA / "archive").glob("*.json")), reverse=True)
    dump(SITE_DATA / "days.json", days)
    dump(HISTORY, history)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--date")
    ap.add_argument("--offline", type=Path, help="папка с тестовыми лентами вместо интернета")
    ap.add_argument("--force", action="store_true", help="собрать заново, даже если выпуск уже есть")
    a = ap.parse_args()
    day = dt.date.fromisoformat(a.date) if a.date else dt.datetime.now(TZ).date()
    done = SITE_DATA / "archive" / f"{day}.json"
    if done.exists() and not a.force and json.loads(done.read_text()).get("ai"):
        log(f"Выпуск на {day} уже собран — пропускаю (--force, чтобы пересобрать)")
        return
    brief, history = build(day, a.offline)
    save(brief, history)
    log(f"Готово: {day}, новостей {len(brief['news'])}, ИИ: {brief['ai']}")


if __name__ == "__main__":
    main()
