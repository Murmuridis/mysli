'use strict';

const MONTHS = ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'];
const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const store = {
  get(k) { try { return JSON.parse(localStorage.getItem(k)); } catch (e) { return null; } },
  set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) { /* без хранилища тоже работаем */ } },
};

let brief = null;
let days = [];
let weatherText = '';

function localISO(d = new Date()) {
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}
function humanDate(iso) {
  const [y, m, d] = iso.split('-').map(Number);
  return `${d} ${MONTHS[m - 1]}`;
}

/* ------------------------------------------------------------ брифинг */
// Где лежат выпуски: по умолчанию рядом со страницей (GitHub Pages);
// на своём хостинге config.js указывает на GitHub.
const DATA = window.MURDEN_DATA || 'data/';

async function getJSON(url, bust) {
  const r = await fetch(bust ? url + (url.includes('?') ? '&' : '?') + 't=' + Date.now() : url, { cache: 'no-store' });
  if (!r.ok) throw new Error(r.status);
  return r.json();
}

async function loadBrief(bust) {
  const want = new URLSearchParams(location.search).get('d');
  try { days = await getJSON(DATA + 'days.json', bust); } catch (e) { days = []; }
  try {
    brief = await getJSON(want ? `${DATA}archive/${want}.json` : DATA + 'today.json', bust);
  } catch (e) {
    $('news').innerHTML = '<div class="skeleton">Выпуск пока не собран. Первый появится после утреннего запуска.</div>';
    return;
  }
  render();
}

function render() {
  const b = brief;
  const today = localISO();
  const isToday = b.date === today;
  const viewing = new URLSearchParams(location.search).get('d');
  $('weekday').textContent = b.weekday || 'Брифинг';
  $('date').textContent = humanDate(b.date);
  $('greeting').textContent = b.greeting || '';
  document.title = `МурДень · ${humanDate(b.date)}`;
  const stale = $('stale');
  stale.hidden = isToday || !!viewing;
  if (!isToday && !viewing) stale.textContent = 'Свежий выпуск ещё готовится — пока показан предыдущий.';

  $('news').innerHTML = (b.news || []).map((n) => `
    <article class="card news">
      <div class="cat">${esc(n.cat_title)}</div>
      <h3>${esc(n.title)}</h3>
      <p>${esc(n.text)}</p>
      ${n.why ? `<p class="why">${esc(n.why)}</p>` : ''}
      ${n.url ? `<a class="src" href="${esc(n.url)}" target="_blank" rel="noopener">${esc(n.source)} ↗</a>` : `<span class="src">${esc(n.source)}</span>`}
    </article>`).join('') || '<div class="skeleton">Новостей сегодня нет.</div>';

  $('facts').innerHTML = (b.facts || []).map((f, i) => `
    <article class="card fact">
      <span class="who">${esc(f.for === 'Жене' ? 'Мурочке' : f.for)}</span>
      <h3>${esc(f.title)}</h3>
      <p>${esc(f.text)}</p>
      ${f.hook ? `<p class="hook">«${esc(f.hook.replace(/^«|»$/g, ''))}»</p>` : ''}
      <div class="row-end"><button class="link-btn" data-share="${i}">Поделиться</button></div>
    </article>`).join('');

  $('tips').innerHTML = (b.tips || []).map((t, i) => `
    <article class="card tip">
      <div class="n">${i + 1}</div>
      <div>
        <h3>${esc(t.title)}</h3>
        <p>${esc(t.text)}</p>
        ${t.try ? `<p class="try"><b>Сегодня:</b> ${esc(t.try)}</p>` : ''}
      </div>
    </article>`).join('');

  const q = b.quote;
  $('quote').innerHTML = q ? `
    <div class="lbl">Мудрая мысль дня</div>
    <blockquote>${esc(q.text)}</blockquote>
    <div class="by">${q.author ? esc(q.author) : ''}${q.author && q.source ? ' · ' : ''}${q.url ? `<a href="${esc(q.url)}" target="_blank" rel="noopener">${esc(q.source)}</a>` : esc(q.source || '')}</div>` : '';

  const t = b.generated ? new Date(b.generated) : null;
  $('meta').textContent = (t ? `Выпуск собран ${t.toLocaleString('ru-RU', { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' })}` : '')
    + (b.ai ? '' : ' · без ИИ, из запаса');

  const i = days.indexOf(b.date);
  $('prev').disabled = i < 0 || i >= days.length - 1;
  $('next').disabled = i <= 0;
  $('todayBtn').hidden = !viewing;
}

function go(iso) {
  const url = iso && iso !== days[0] ? `?d=${iso}` : location.pathname;
  history.pushState(null, '', url);
  window.speechSynthesis && speechSynthesis.cancel();
  loadBrief().then(() => window.scrollTo(0, 0));
}
$('prev').onclick = () => { const i = days.indexOf(brief.date); if (i >= 0 && i < days.length - 1) go(days[i + 1]); };
$('next').onclick = () => { const i = days.indexOf(brief.date); if (i > 0) go(days[i - 1]); };
$('todayBtn').onclick = () => go(null);
window.addEventListener('popstate', loadBrief);

document.addEventListener('click', async (e) => {
  const btn = e.target.closest('[data-share]');
  if (!btn || !brief) return;
  const f = brief.facts[+btn.dataset.share];
  const text = `${f.title}\n\n${f.text}`;
  try {
    if (navigator.share) await navigator.share({ title: f.title, text });
    else { await navigator.clipboard.writeText(text); btn.textContent = 'Скопировано'; }
  } catch (err) { /* отменили */ }
});

/* ------------------------------------------------------------ погода */
const WMO = {
  0: ['☀️', 'Ясно'], 1: ['🌤️', 'Почти ясно'], 2: ['⛅', 'Переменная облачность'], 3: ['☁️', 'Пасмурно'],
  45: ['🌫️', 'Туман'], 48: ['🌫️', 'Изморозь и туман'],
  51: ['🌦️', 'Слабая морось'], 53: ['🌦️', 'Морось'], 55: ['🌧️', 'Сильная морось'],
  56: ['🌧️', 'Ледяная морось'], 57: ['🌧️', 'Ледяная морось'],
  61: ['🌦️', 'Небольшой дождь'], 63: ['🌧️', 'Дождь'], 65: ['🌧️', 'Сильный дождь'],
  66: ['🌧️', 'Ледяной дождь'], 67: ['🌧️', 'Сильный ледяной дождь'],
  71: ['🌨️', 'Небольшой снег'], 73: ['🌨️', 'Снег'], 75: ['❄️', 'Сильный снег'], 77: ['🌨️', 'Снежная крупа'],
  80: ['🌦️', 'Ливень'], 81: ['🌧️', 'Ливни'], 82: ['⛈️', 'Сильные ливни'],
  85: ['🌨️', 'Снегопад'], 86: ['❄️', 'Сильный снегопад'],
  95: ['⛈️', 'Гроза'], 96: ['⛈️', 'Гроза с градом'], 99: ['⛈️', 'Сильная гроза с градом'],
};
const wmo = (c, day = 1) => {
  const w = WMO[c] || ['🌡️', ''];
  if (!day) {
    const night = { 0: '🌙', 1: '🌙', 2: '☁️', 51: '🌧️', 53: '🌧️', 61: '🌧️', 80: '🌧️' };
    if (night[c]) return [night[c], w[1]];
  }
  return w;
};
const r0 = (x) => Math.round(x);
const hm = (s) => s ? s.slice(11, 16) : '';

function position() {
  return new Promise((resolve, reject) => {
    if (!navigator.geolocation) return reject(new Error('нет геолокации'));
    navigator.geolocation.getCurrentPosition(
      (p) => resolve({ lat: p.coords.latitude, lon: p.coords.longitude }),
      reject, { enableHighAccuracy: false, timeout: 12000, maximumAge: 30 * 60 * 1000 });
  });
}

async function placeName(lat, lon) {
  try {
    const j = await getJSON(`https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=${lat}&longitude=${lon}&localityLanguage=ru`);
    return j.city || j.locality || j.principalSubdivision || '';
  } catch (e) { return ''; }
}

async function loadWeather() {
  const box = $('weather');
  let pos;
  try {
    pos = await position();
    store.set('pos', pos);
  } catch (e) {
    pos = store.get('pos');
    if (!pos) {
      box.innerHTML = `<div class="w-error">Чтобы показать погоду, разрешите доступ к местоположению.<br><button class="link-btn" id="wRetry">Попробовать ещё раз</button></div>`;
      $('wRetry').onclick = loadWeather;
      return;
    }
  }
  const { lat, lon } = pos;
  const url = 'https://api.open-meteo.com/v1/forecast?' + new URLSearchParams({
    latitude: lat.toFixed(3), longitude: lon.toFixed(3), timezone: 'auto', forecast_days: '2', wind_speed_unit: 'ms',
    current: 'temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_gusts_10m,is_day',
    hourly: 'temperature_2m,precipitation_probability,weather_code,is_day',
    daily: 'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max,wind_gusts_10m_max',
  });
  try {
    const [w, place] = await Promise.all([getJSON(url), placeName(lat, lon)]);
    renderWeather(w, place);
  } catch (e) {
    box.innerHTML = `<div class="w-error">Погода сейчас не загрузилась.<br><button class="link-btn" id="wRetry">Обновить</button></div>`;
    $('wRetry').onclick = loadWeather;
  }
}

function renderWeather(w, place) {
  const c = w.current, d = w.daily;
  const [icon, desc] = wmo(c.weather_code, c.is_day);
  // ближайшие 12 часов, через каждые 2
  const nowIdx = Math.max(0, w.hourly.time.findIndex((t) => t >= c.time.slice(0, 13)));
  const hours = [];
  for (let i = nowIdx + 1; i < w.hourly.time.length && hours.length < 6; i += 2) {
    hours.push({
      h: w.hourly.time[i].slice(11, 13), t: r0(w.hourly.temperature_2m[i]),
      p: w.hourly.precipitation_probability[i], e: wmo(w.hourly.weather_code[i], w.hourly.is_day[i])[0],
    });
  }
  const rainMax = Math.max(d.precipitation_probability_max[0] ?? 0, ...hours.map((x) => x.p ?? 0));
  const advice = [];
  if (rainMax >= 50) advice.push('☂️ возьмите зонт');
  else if (rainMax >= 30) advice.push('☂️ возможен дождь');
  if (c.apparent_temperature <= 0) advice.push('🧤 перчатки и шапка');
  else if (c.apparent_temperature <= 7) advice.push('🧥 тёплая куртка');
  if ((d.wind_gusts_10m_max[0] ?? 0) >= 15) advice.push('💨 сильные порывы ветра');
  if ((d.uv_index_max[0] ?? 0) >= 5) advice.push('🕶️ высокий УФ');
  if (d.temperature_2m_min[0] <= 0 && d.temperature_2m_max[0] >= -2) advice.push('🚗 возможна гололедица');

  $('weather').innerHTML = `
    <div class="w-head">
      <div class="w-icon">${icon}</div>
      <div>
        <div class="w-temp">${r0(c.temperature_2m)}°</div>
        <div class="w-desc"><span class="w-place">${esc(place || 'Здесь')}</span> · ${esc(desc)}</div>
      </div>
    </div>
    <div class="w-row">
      <span>Ощущается <b>${r0(c.apparent_temperature)}°</b></span>
      <span>Днём <b>${r0(d.temperature_2m_max[0])}°</b> / ночью <b>${r0(d.temperature_2m_min[0])}°</b></span>
      <span>Ветер <b>${r0(c.wind_speed_10m)} м/с</b></span>
      <span>Осадки <b>${d.precipitation_probability_max[0] ?? 0}%</b></span>
      <span>🌅 ${hm(d.sunrise[0])} · 🌇 ${hm(d.sunset[0])}</span>
    </div>
    <div class="w-hours">${hours.map((x) => `<div>${x.h}:00<span class="e">${x.e}</span><span class="t">${x.t}°</span><div class="p">${x.p >= 20 ? x.p + '%' : ''}</div></div>`).join('')}</div>
    ${advice.length ? `<div class="w-advice">${advice.join(' · ')}</div>` : ''}`;

  weatherText = `Погода${place ? ' в ' + place : ''}: ${desc.toLowerCase()}, ${r0(c.temperature_2m)} градусов, ощущается как ${r0(c.apparent_temperature)}. `
    + `Днём до ${r0(d.temperature_2m_max[0])}, вероятность осадков ${d.precipitation_probability_max[0] ?? 0} процентов. `
    + (advice.length ? advice.map((a) => a.replace(/^\S+\s/, '')).join(', ') + '.' : '');
}

/* ------------------------------------------------------------ вслух */
function speechText() {
  const b = brief;
  const parts = [`${b.weekday}, ${humanDate(b.date)}.`, b.greeting || '', weatherText, 'Главные новости.'];
  (b.news || []).forEach((n) => parts.push(`${n.cat_title}. ${n.title}. ${n.text}`));
  parts.push('Факты для разговора.');
  (b.facts || []).forEach((f) => parts.push(`${f.for}. ${f.title}. ${f.text}`));
  parts.push('Советы психолога.');
  (b.tips || []).forEach((t, i) => parts.push(`${i + 1}. ${t.title}. ${t.text} Сегодня: ${t.try}`));
  if (b.quote) parts.push(`Мысль дня. ${b.quote.text} ${b.quote.author || ''}`);
  return parts.filter(Boolean);
}

$('refresh').onclick = async () => {
  const btn = $('refresh');
  if (btn.classList.contains('spin')) return;
  btn.classList.add('spin');
  const was = brief && brief.date;
  try { await Promise.all([loadBrief(true), loadWeather()]); } catch (e) {}
  btn.classList.remove('spin');
  const st = $('stale');
  if (brief && brief.date === was && brief.date !== localISO()) {
    st.hidden = false;
    st.textContent = 'Свежего выпуска пока нет: его собирает GitHub, иногда это занимает до пары часов. Попробуйте позже.';
  }
};
$('speak').onclick = () => {
  const btn = $('speak');
  if (!('speechSynthesis' in window) || !brief) return;
  if (speechSynthesis.speaking) { speechSynthesis.cancel(); btn.classList.remove('on'); return; }
  const voices = speechSynthesis.getVoices();
  const voice = voices.find((v) => v.lang && v.lang.toLowerCase().startsWith('ru'));
  const chunks = speechText();
  btn.classList.add('on');
  chunks.forEach((t, i) => {
    const u = new SpeechSynthesisUtterance(t);
    u.lang = 'ru-RU';
    if (voice) u.voice = voice;
    u.rate = 1.02;
    if (i === chunks.length - 1) u.onend = () => btn.classList.remove('on');
    speechSynthesis.speak(u);
  });
};
if ('speechSynthesis' in window) speechSynthesis.getVoices();
else $('speak').hidden = true;

/* ------------------------------------------------------------ старт */
loadBrief();
loadWeather();
if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(() => {});
document.addEventListener('visibilitychange', () => {
  // открыли утром вкладку, оставленную вчера, — подтянуть свежий выпуск
  if (document.visibilityState === 'visible' && brief && brief.date !== localISO() && !new URLSearchParams(location.search).get('d')) {
    loadBrief(); loadWeather();
  }
});
