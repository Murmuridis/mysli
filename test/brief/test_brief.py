"""Проверка генератора без интернета: python3 test/test_brief.py"""
import json, shutil, sys, tempfile
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "ci"))
import make_brief as mb
import datetime as dt

FIX = Path(__file__).parent
tmp = Path(tempfile.mkdtemp())
mb.SITE_DATA = tmp / "site"
mb.HISTORY = tmp / "site" / "history.json"
day = dt.date(2026, 12, 16)

# 1) без ключа — запасной вариант
mb.ask_claude = lambda p: None
b, h = mb.build(day, FIX)
assert [n["cat"] for n in b["news"]] == ["nl", "ru", "avia"], b["news"]
assert b["news"][2]["url"] == "https://example.org/a1"
assert len(b["facts"]) == 3 and len(b["tips"]) == 3 and not b["ai"]
assert b["quote"] and b["quote"]["text"], b["quote"]
mb.save(b, h)
print("запасной вариант: ok;", b["quote"]["author"] or b["quote"]["source"], "—", b["quote"]["text"][:60])

# 2) ответ Claude: чужой id отбрасывается, ссылки только из лент
captured = {}
def fake(p):
    captured["p"] = p
    return {"greeting": "Хорошего утра!",
            "news": [{"id": "nl-1", "title": "Шторм", "text": "Т", "why": "В"},
                     {"id": "ru-9", "title": "Выдумка", "text": "x", "why": ""},
                     {"id": "avia-0", "title": "Роботы", "text": "Т", "why": "В"}],
            "facts": [{"for": "Жене", "title": f"Ф{i}", "text": "т", "hook": "х"} for i in range(3)],
            "tips": [{"title": f"С{i}", "text": "т", "try": "д"} for i in range(3)]}
mb.ask_claude = fake
b, h = mb.build(day, FIX)
assert b["ai"] and b["greeting"] == "Бася и Мурочка, хорошего утра!"
cats = [n["cat"] for n in b["news"]]
assert cats == ["nl", "ru", "avia"], cats          # ru добран заголовком из ленты
assert b["news"][0]["url"] == "https://example.org/1"
assert b["news"][1]["title"] == "Заголовок один"
assert "Шторм" not in captured["p"] and "nl-1 | NOS" in captured["p"]
assert "Ф0" not in captured["p"]  # история пока пустая в этом прогоне
mb.save(b, h)
assert json.loads((tmp / "site" / "days.json").read_text()) == ["2026-12-16"]
print("ответ Claude: ok")
shutil.rmtree(tmp)
print("все проверки пройдены")
