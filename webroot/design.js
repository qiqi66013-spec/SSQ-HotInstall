// SSQ HotInstall · original vector drawings, theme engine and controls
// SPDX-License-Identifier: GPL-3.0-only
'use strict';
const paths = {
  home: 'M3 10 12 3l9 7v9q0 2-2 2h-4v-7H9v7H5q-2 0-2-2z',
  stack: 'M2 8 12 3l10 5-10 5zM2 12l10 5 10-5M2 16l10 5 10-5',
  tune: 'M4 6h8m5 0h3M4 12h3m5 0h8M4 18h8m5 0h3M12 6a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M7 12a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0M12 18a2.5 2.5 0 1 0 5 0 2.5 2.5 0 1 0-5 0',
  gear: 'M10 2h4l.7 2.6 2.2 1.3 2.6-.7 2 3.5-1.9 1.9v2.8l1.9 1.9-2 3.5-2.6-.7-2.2 1.3L14 22h-4l-.7-2.6-2.2-1.3-2.6.7-2-3.5 1.9-1.9v-2.8L2.5 8.7l2-3.5 2.6.7 2.2-1.3zM8.5 12a3.5 3.5 0 1 0 7 0 3.5 3.5 0 1 0-7 0',
  sync: 'M20.5 9a9 9 0 0 0-15.4-3L3 9m0-5v5h5m-4.5 6a9 9 0 0 0 15.4 3l2.1-3m0 5v-5h-5',
  log: 'M8 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V5a2 2 0 0 0-2-2zM8 8h8m-8 4h8m-8 4h5',
  bolt: 'M14 2 4 13h7l-1 9 10-12h-7z',
  reload: 'M3.5 10a8.6 8.6 0 1 1 1 7M3 5v6h6M12 7v5l3 2',
  chevron: 'm9 5 7 7-7 7',
  back: 'm15 5-7 7 7 7',
  close: 'M5 5l14 14M5 19 19 5',
  plus: 'M5 12h14M12 5v14',
  check: 'm4 12 5 5L20 6',
  double: 'm2 12 4 4 9-10m-5 8 3 3 9-10',
  shield: 'M12 2 4 5v6q0 7 8 11 8-4 8-11V5zM8 12l3 3 5-6',
  box: 'M12 2 3 7v10l9 5 9-5V7zM3 7l9 5 9-5m-9 5v10M7.5 4.5l9 5',
  pulse: 'M2 12h5l3-9 4 18 3-9h5',
  power: 'M12 2v10M6 5a9 9 0 1 0 12 0',
  search: 'M3 10a7 7 0 1 0 14 0 7 7 0 1 0-14 0m12 5 6 6',
  warning: 'M10 4 2 18q-1 3 2 3h16q3 0 2-3L14 4q-2-3-4 0ZM12 9v5m0 3v.2',
  info: 'M2 12a10 10 0 1 0 20 0 10 10 0 1 0-20 0M12 11v6m0-10v.2',
  calendar: 'M7 2v5m10-5v5M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2ZM3 10h18m-13 5h2m4 0h2',
  storage:
    'M3 14 6 5q.3-1 2-1h8q1.7 0 2 1l3 9M5 13h14q2 0 2 2v3q0 2-2 2H5q-2 0-2-2v-3q0-2 2-2m2 3.5h.1m3 0h.1',
  archive: 'M3 4h18v5H3zM5 9v11h14V9m-9 4h4',
  import: 'M12 3v12m-5-5 5 5 5-5M4 14v5q0 2 2 2h12q2 0 2-2v-5',
  export: 'M12 15V3m-5 5 5-5 5 5M4 14v5q0 2 2 2h12q2 0 2-2v-5',
  trash: 'M3 6h18M9 6V3h6v3M5 6l1 15h12l1-15M10 10v7m4-7v7',
  lock: 'M6 10h12q2 0 2 2v7q0 2-2 2H6q-2 0-2-2v-7q0-2 2-2M7 10V7a5 5 0 0 1 10 0v3m-5 4v3',
  unlock: 'M6 10h12q2 0 2 2v7q0 2-2 2H6q-2 0-2-2v-7q0-2 2-2M7 10V7a5 5 0 0 1 10-1m-5 8v3',
  tag: 'M3 4v8l9 9 9-9-9-9H4q-1 0-1 1ZM8 8h.2',
  compare: 'M3 8h17l-4-4m5 12H4l4 4',
  sun: 'M7 12a5 5 0 1 0 10 0 5 5 0 1 0-10 0M12 1v2m0 18v2M1 12h2m18 0h2M4 4l1.5 1.5m13 13L20 20M4 20l1.5-1.5m13-13L20 4',
  moon: 'M20.8 14.3A9.5 9.5 0 0 1 9.7 3.2a9 9 0 1 0 11.1 11.1Z',
  auto: 'M2 12a10 10 0 1 0 20 0 10 10 0 1 0-20 0M12 2v20',
  paint: 'M13 3A9 9 0 1 0 9 21q3 0 2-3t3-3h3a5 5 0 0 0 5-5q-1-6-9-7ZM7 12h.2M10 8h.2m5 1h.2',
  photo: 'M5 4h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V6q0-2 2-2M3 17l6-6 4 4 3-3 5 5M15 8h.2',
  glass: 'M12 2q-7 8-7 12a7 7 0 0 0 14 0q0-4-7-12ZM9 14q.4 2.5 3 3',
  copy: 'M9 8h10q2 0 2 2v9q0 2-2 2H9q-2 0-2-2v-9q0-2 2-2M3 15V5q0-2 2-2h10',
  apps: 'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
  stop: 'M2 12a10 10 0 1 0 20 0 10 10 0 1 0-20 0M5 5l14 14',
  clock: 'M2 12a10 10 0 1 0 20 0 10 10 0 1 0-20 0M12 7v5l4 2',
  chip: 'M5 5h14v14H5zM9 9h6v6H9zM9 2v3m6-3v3M9 19v3m6-3v3M2 9h3m-3 6h3m14-6h3m-3 6h3',
  guide: 'M4 5q4-3 8 0 4-3 8 0v15q-4-3-8 0-4-3-8 0ZM12 5v15',
  eye: 'M2 12q10-16 20 0-10 16-20 0ZM9 12a3 3 0 1 0 6 0 3 3 0 1 0-6 0',
  spark: 'M10 4q1 8 8 9-7 1-8 9-1-8-8-9 7-1 8-9ZM19 2v6m-3-3h6',
};
const icon = (id, n = 20) =>
  `<svg aria-hidden="true" class="symbol" width="${n}" height="${n}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="${paths[id]}"/></svg>`;
const act = (a, k = '') => `data-act="${a}" data-key="${esc(k)}"`;
const badge = (ic, color = 'blue') => `<span class="badge ${color}">${icon(ic, 19)}</span>`;
const btn = (a, t, ic = '', cls = 'soft', k = '', disabled = false) =>
  `<button ${act(a, k)} class="btn ${cls}" ${disabled ? 'disabled' : ''}>${ic ? icon(ic, 18) : ''}${esc(t)}</button>`;
const iconBtn = (a, t, ic, k = '') =>
  `<button ${act(a, k)} class="circle" aria-label="${esc(t)}" title="${esc(t)}">${icon(ic)}</button>`;
const pill = (label, tone = '') => `<span class="pill ${tone}">${esc(label)}</span>`;
const group = (html, name = '') => `<div class="group surface ${name}">${html}</div>`;
const section = (title, content = '', key = '') =>
  `<div class="section"><h2>${esc(title)}</h2>${content ? (key ? `<button class="text" ${act(key)}>${esc(content)}${icon('chevron', 14)}</button>` : content) : ''}</div>`;
const hint = (t) => `<p class="hint">${esc(t)}</p>`;
const empty = (ic, msg, sub = '') =>
  `<div class="empty">${badge(ic)}<div><b>${esc(msg)}</b>${sub ? `<small>${esc(sub)}</small>` : ''}</div></div>`;
function row(ic, title, sub = '', a = '', end = '', color = 'blue', key = '') {
  const tag = a ? 'button' : 'div';
  return `<${tag} class="row" ${a ? act(a, key) : ''}>${ic ? badge(ic, color) : ''}<span class="desc"><b>${esc(title)}</b>${sub ? `<small>${esc(sub)}</small>` : ''}</span>${end}${a && !end.includes('toggle') ? icon('chevron', 16) : ''}</${tag}>`;
}
const toggle = (on) => `<span class="toggle ${on ? 'on' : ''}"></span>`;
function switchRow(ic, title, sub, a, on, tone = 'blue', key = '') {
  return row(ic, title, sub, a, toggle(on), tone, key).replace(
    '<button ',
    `<button role="switch" aria-checked="${!!on}" `
  );
}
const segments = (a, v, opts) =>
  `<div class="segments">${opts.map(([k, t, i]) => `<button ${act(a, k)} aria-pressed="${String(k) === String(v)}">${i ? icon(i, 16) : ''}${esc(t)}</button>`).join('')}</div>`;
const logo = `<svg class="brand" aria-hidden="true" viewBox="0 0 44 44"><path fill="#fff" d="M23 5 8 25h12l-1 8 15-19H22z"/><path fill="#fff" opacity=".68" d="m36 22-13 16 3-9h-2l6-7z"/></svg>`;
const defaults = {
  mode: 'system',
  shape: 'studio',
  accent: '#2d5bff',
  dynamic: false,
  material: 'liquid',
  blur: 7,
  strength: 36,
  sheen: 65,
  dispersion: 22,
  tint: 58,
  nav: 68,
  veil: 32,
  imageBlur: 0,
  zoom: 100,
  posX: 50,
  posY: 50,
  button: 100,
  ink: 100,
  modal: 84,
  modalInk: 100,
  modalButton: 100,
  modalBlur: 22,
  motion: true,
  bg: '',
  buttonColor: '',
  switchColor: '',
  homeColor: '',
  snapColor: '',
  configColor: '',
  prefsColor: '',
  refresh: '0',
  zreload: false,
  clean: true,
  landscape: '',
  floatText: 0,
  floatButton: 30,
  floatCard: 22,
  floatSheet: 36,
};

const storageKey = 'ssq.studio.v1';
const scheme = matchMedia('(prefers-color-scheme: dark)');
const photoSlots = ['wall', 'home', 'snap', 'config', 'prefs'];
const photos = {},
  samples = {};
const setting = (k) => {
  try {
    return localStorage.getItem(storageKey + k);
  } catch {
    return null;
  }
};
const colorOk = (v) => /^#[a-f\d]{6}$/i.test(v);
function readPreferences() {
  let old;
  try {
    old = JSON.parse(setting('') || '{}');
  } catch {}
  const result = { ...defaults };
  for (const k of Object.keys(defaults))
    if (old && typeof old[k] === typeof defaults[k]) result[k] = old[k];
  if (!colorOk(result.accent)) result.accent = defaults.accent;
  for (const slot of photoSlots) {
    const v = setting('.' + slot);
    if (v && /^data:image\/jpeg;base64,[\da-zA-Z+/=]+$/.test(v)) photos[slot] = v;
  }
  try {
    Object.assign(samples, JSON.parse(setting('.samples') || '{}'));
  } catch {}
  if (!photos.wall || result.landscape !== 'photo') result.landscape = '';
  if (!['studio', 'round', 'air', 'bold'].includes(result.shape)) result.shape = 'studio';
  if (!['mist', 'flat', 'liquid'].includes(result.material)) result.material = defaults.material;
  return result;
}
let prefs = readPreferences(),
  imageSlot = 'wall';
function savePrefs() {
  try {
    localStorage.setItem(storageKey, JSON.stringify(prefs));
    localStorage.setItem(storageKey + '.samples', JSON.stringify(samples));
  } catch {
    showNotice('WebView 存储空间不足，当前设置仅在本次打开时生效', true);
  }
}
function hsl(hex) {
  const [r, g, b] = hex
    .slice(1)
    .match(/../g)
    .map((c) => parseInt(c, 16) / 255);
  const hi = Math.max(r, g, b),
    lo = Math.min(r, g, b),
    d = hi - lo,
    l = (hi + lo) / 2;
  const h = d === 0 ? 0 : hi === r ? (g - b) / d : hi === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [Math.round((h * 60 + 360) % 360), d ? (100 * d) / (1 - Math.abs(2 * l - 1)) : 0, l * 100];
}
// Build a small tonal palette from saturated midtones, discounting near-white/black pixels.
function findSeed(source) {
  const c = document.createElement('canvas');
  c.width = c.height = 52;
  const ctx = c.getContext('2d');
  ctx.drawImage(source, 0, 0, 52, 52);
  const pix = ctx.getImageData(0, 0, 52, 52).data,
    bins = Array.from({ length: 24 }, () => [0, 0, 0, 0]);
  for (let i = 0; i < pix.length; i += 4) {
    const rgb = [pix[i], pix[i + 1], pix[i + 2]];
    const [h, s, l] = hsl('#' + rgb.map((n) => n.toString(16).padStart(2, '0')).join(''));
    if (l < 6 || l > 95) continue;
    const bucket = bins[Math.round(h / 15) % 24],
      weight = (s + 4) ** 1.5 * (1 - Math.abs(l - 50) / 52);
    bucket[0] += weight;
    rgb.forEach((v, j) => (bucket[j + 1] += weight * v));
  }
  const best = bins.sort((a, b) => b[0] - a[0])[0];
  return best[0]
    ? '#' +
        best
          .slice(1)
          .map((x) =>
            Math.round(x / best[0])
              .toString(16)
              .padStart(2, '0')
          )
          .join('')
    : defaults.accent;
}
const darkNow = () => prefs.mode === 'night' || (prefs.mode === 'system' && scheme.matches);
function applyTheme() {
  const root = document.documentElement,
    dark = darkNow(),
    p = prefs;
  const set = (prop, val) => root.style.setProperty('--' + prop, val);
  root.dataset.night = dark ? '1' : '0';
  root.dataset.shape = p.shape;
  root.dataset.material = p.material;
  root.dataset.motion = p.motion ? 'on' : 'off';
  const local = p.landscape === 'photo' && photos.wall;
  const tintSource = local && samples.wall;
  const source = p.dynamic && colorOk(tintSource) ? tintSource : p.accent;
  let [h, s] = hsl(source);
  if (s < 6) h = 217;
  const hue = clamp(Math.round(s), 37, 86);
  const hs = (hue, sat, lit) =>
    'hsl(' + Math.round(hue) + ',' + Math.round(sat) + '%,' + Math.round(lit) + '%)';
  const scale = (color, bright = false) => {
    const [a, b, c] = hsl(color),
      high = a > 36 && a < 187;
    return hs(
      a,
      clamp(b, 26, 86),
      bright ? clamp(c, 67, 78) : clamp(c, 31, high ? 32 : a < 30 || a > 310 ? 45 : 53)
    );
  };
  set('h', h);
  set('accent', source === defaults.accent ? (dark ? '#729bff' : '#2854eb') : scale(source, dark));
  set('solid', source === defaults.accent ? source : scale(source));
  const highLuma = h > 35 && h < 190;
  set('hero1', hs(h + 5, hue, highLuma ? (dark ? 24 : 31) : dark ? 42 : 52));
  set('hero2', hs(h - 17, Math.max(hue, 78), highLuma ? (dark ? 35 : 44) : dark ? 55 : 64));
  set('btn', colorOk(p.buttonColor) ? scale(p.buttonColor) : 'var(--solid)');
  set('switch', colorOk(p.switchColor) ? scale(p.switchColor) : 'var(--solid)');
  set(
    'canvas',
    colorOk(p.bg)
      ? p.bg
      : p.dynamic && local
        ? hs(h, dark ? 19 : 30, dark ? 8 : 96)
        : dark
          ? '#0f1115'
          : '#f2f3f7'
  );
  // Make both the wallpaper veil and the lens use the selected page colour.
  const canvasColor = getComputedStyle(root).backgroundColor;
  const rgb = canvasColor.match(/^rgb\(([^)]+)\)$/);
  if (rgb) set('base', rgb[1]);
  document.querySelector('meta[name="theme-color"]').content = canvasColor;
  set('wallImage', local ? 'url("' + photos.wall + '")' : 'none');
  set('wallShade', p.veil / 100);
  set('zoom', p.zoom / 100);
  set('photoBlur', p.imageBlur + 'px');
  set('pos', p.posX + '% ' + p.posY + '%');
  root.classList.toggle('paper', !!local);
  set('shine', p.sheen / 100);
  const role = $('effectStatus');
  if (role)
    role.textContent = p.material === 'liquid' ? '液态玻璃' : p.material === 'mist' ? '柔光玻璃' : '标准';
  for (const k of ['floatText', 'floatButton', 'floatCard', 'floatSheet']) set(k, p[k] / 100);
  const opacity = p.material === 'flat' && !local ? 1 : p.tint / 100;
  set('alpha', opacity);
  set('navAlpha', p.material === 'flat' ? 1 : p.nav / 100);
  set('blur', p.material === 'flat' ? 'none' : 'blur(' + p.blur + 'px) saturate(135%)');
  set('modalBlur', p.material === 'flat' ? 'none' : 'blur(' + p.modalBlur + 'px) saturate(125%)');
  for (const k of ['ink', 'button', 'modal', 'modalInk', 'modalButton']) set(k, p[k] / 100);
  const slot = photoSlots[page + 1];
  set('groupImage', photos[slot] ? 'url("' + photos[slot] + '")' : 'none');
  const fill = p[slot + 'Color'];
  set(
    'fill',
    colorOk(fill)
      ? fill
          .slice(1)
          .match(/../g)
          .map((n) => parseInt(n, 16))
          .join(',')
      : 'var(--card)'
  );
  root.classList.toggle('groupWall', !!photos[slot]);
  lenses();
}
function range(k, title, min, max, unit = '%') {
  return `<label class="scale"><span>${esc(title)}</span><output>${prefs[k]}${unit}</output><input aria-label="${esc(title)}" type="range" min="${min}" max="${max}" value="${prefs[k]}" data-pick="${k}" data-unit="${unit}"></label>`;
}
function paint(k, title) {
  const candidate =
    prefs[k] ||
    (k === 'bg'
      ? darkNow()
        ? '#101324'
        : '#f3f6fb'
      : k.endsWith('Color') && !['switchColor', 'buttonColor'].includes(k)
        ? darkNow()
          ? '#222635'
          : '#ffffff'
        : prefs.accent);
  return `<label class="paint"><span>${esc(title)}</span><input data-pick="${k}" type="color" aria-label="${esc(title)}" value="${esc(candidate)}"></label>`;
}
const photoRow = (slot, label) =>
  `<div class="picrow"><b>${esc(label)}</b>${photos[slot] ? iconBtn('discard', '移除图片', 'trash', slot) : ''}${btn('photo', photos[slot] ? '更换' : '选择图片', 'photo', 'soft small', slot)}</div>`;

function appearance() {
  const p = prefs,
    liquid = p.material === 'liquid',
    wallpaper = p.landscape === 'photo' && !!photos.wall;
  const modeText =
    p.mode === 'system' ? '跟随系统 · 当前' + (darkNow() ? '深色' : '浅色') : darkNow() ? '深色' : '浅色';
  return (
    group(
      `<div class="subpanel"><div class="spread"><b>深色</b><small>${modeText}</small></div>
    ${segments('mode', p.mode, [
      ['system', '跟随系统'],
      ['day', '浅色'],
      ['night', '深色'],
    ])}</div>
    <div class="subpanel"><b>界面风格</b>
    ${segments('shape', p.shape, [
      ['studio', '原版'],
      ['round', 'Miuix'],
      ['air', 'COUI'],
      ['bold', 'Material'],
    ])}</div>` +
        switchRow('', '柔光玻璃', '底栏和弹窗使用磨砂效果', 'mistMode', p.material === 'mist') +
        switchRow('', '液态玻璃', '卡片、底栏与弹窗使用边缘折射和高光', 'liquidMode', liquid) +
        switchRow(
          '',
          '动态取色',
          wallpaper ? '根据当前图片生成界面配色' : '选择自定义背景后自动取色',
          'dynamic',
          p.dynamic
        ),
      'preferences'
    ) +
    group(
      switchRow('', '自定义背景', '', 'wallToggle', wallpaper) +
        `<div class="inset"><div class="backgroundPreview ${wallpaper ? '' : 'blank'}"><small>${wallpaper ? '本地图片 · ' + (p.dynamic ? '动态取色' : '自选配色') : '未选择图片'}</small>
      <div class="sample"><b>示例卡片</b><small>调整下方滑块，预览背景和文字的对比度</small></div></div>
    <div class="pickRow">${btn('photo', '相册选图', '', 'primary', 'wall') + btn('folder', '浏览文件', '', 'white', 'wall') + btn('discard', '移除图片', '', 'white', 'wall', !photos.wall)}</div></div>` +
        (wallpaper
          ? range('veil', '背景遮罩浓度', 0, 100) +
            range('imageBlur', '背景模糊度', 0, 30, 'px') +
            range('zoom', '缩放', 100, 200) +
            range('posX', '水平位置', 0, 100) +
            range('posY', '垂直位置', 0, 100)
          : hint(
              photos.wall
                ? '已关闭背景。重新打开开关可恢复上次的图片。'
                : '自选图片仅保存在当前 WebView 中。'
            )),
      'preferences'
    ) +
    (liquid || p.material === 'mist' || wallpaper
      ? group(
          `<div class="spread subTitle"><b>显示效果</b><small id="effectStatus">${liquid ? '液态玻璃' : p.material === 'mist' ? '柔光玻璃' : '标准'}</small></div>` +
            (liquid
              ? range('strength', '边缘折射', 0, 75, 'px') +
                range('sheen', '轮廓高光', 0, 100) +
                range('dispersion', '边缘色散', 0, 65)
              : '') +
            range('tint', '卡片不透明度', 12, 100) +
            (p.material !== 'flat'
              ? range('blur', '玻璃模糊度', 0, 28, 'px') + range('nav', '底栏不透明度', 15, 100)
              : '') +
            (liquid ? hint('按住底栏滑动切换页面。使用自选图片时，卡片边缘会折射背景。') : ''),
          'sliders'
        )
      : '') +
    group(
      paint('accent', '自选主题色') +
        switchRow('', '界面动效', '切页、按压和高光跟随', 'motion', p.motion) +
        row('', '更多外观设置', '分区图片、文字、弹窗和阴影', 'details') +
        row('', '恢复默认外观', '', 'resetTheme'),
      'preferences'
    )
  );
}
function appearanceDetails() {
  return (
    section('界面') +
    group(
      paint('bg', '页面底色') +
        paint('buttonColor', '主要按钮') +
        paint('switchColor', '开关颜色') +
        range('ink', '正文不透明度', 55, 100) +
        range('button', '按钮不透明度', 40, 100)
    ) +
    section('弹窗') +
    group(
      range('modal', '弹窗不透明度', 40, 100) +
        range('modalBlur', '弹窗模糊', 0, 38, 'px') +
        range('modalInk', '弹窗文字', 55, 100) +
        range('modalButton', '弹窗按钮', 40, 100)
    ) +
    section('阴影强度') +
    group(
      range('floatCard', '卡片', 0, 100) +
        range('floatButton', '按钮与开关', 0, 100) +
        range('floatText', '文字', 0, 100) +
        range('floatSheet', '弹窗', 0, 100)
    ) +
    section('分区卡片') +
    photoSlots
      .slice(1)
      .map((s, i) =>
        group(
          paint(s + 'Color', ['监控', '快照', '配置', '设置'][i] + '卡片底色') + photoRow(s, '背景图片')
        )
      )
      .join('') +
    hint('选择底色时请注意文字对比度。') +
    btn('resetFine', '清除自选颜色', 'reload', 'soft wide')
  );
}
function restyle(rerender = true) {
  savePrefs();
  applyTheme();
  if (rerender) {
    const y = window.scrollY;
    draw();
    window.scrollTo(0, y);
    if (here()) renderSheet();
  }
}
function changePhoto(slot, image, seed) {
  if (!photoSlots.includes(slot)) return;
  try {
    const k = storageKey + '.' + slot;
    if (image) {
      localStorage.setItem(k, image);
      photos[slot] = image;
      samples[slot] = seed;
    } else {
      localStorage.removeItem(k);
      delete photos[slot];
      delete samples[slot];
    }
    if (slot === 'wall') prefs.landscape = image ? 'photo' : '';
    restyle();
  } catch {
    showNotice('图片未保存，请释放 WebView 存储空间', true);
  }
}
$('imageFile').onchange = async (e) => {
  const file = e.target.files[0];
  e.target.value = '';
  if (!file) return;
  const slot = imageSlot;
  if (!file.type.startsWith('image/') || file.type === 'image/svg+xml') {
    showNotice('请选用 PNG、JPEG、WebP 或 AVIF 图片', true);
    return;
  }
  const url = URL.createObjectURL(file);
  try {
    const img = new Image();
    img.src = url;
    await img.decode();
    const cv = document.createElement('canvas'),
      ratio = Math.min(1, (slot === 'wall' ? 1536 : 970) / Math.max(img.width, img.height));
    cv.width = Math.max(1, Math.round(img.width * ratio));
    cv.height = Math.max(1, Math.round(img.height * ratio));
    cv.getContext('2d').drawImage(img, 0, 0, cv.width, cv.height);
    changePhoto(slot, cv.toDataURL('image/jpeg', 0.82), findSeed(cv));
  } catch {
    showNotice('图片无法读取，请换一张 JPG 或 PNG', true);
  } finally {
    URL.revokeObjectURL(url);
  }
};
document.addEventListener('input', (e) => {
  const n = e.target,
    k = n.dataset.pick;
  if (!k || !(k in defaults)) return;
  if (n.type === 'range') {
    prefs[k] = Number(n.value);
    n.previousElementSibling.textContent = n.value + n.dataset.unit;
  }
  if (n.type === 'color') {
    prefs[k] = n.value;
    if (k === 'accent') prefs.dynamic = false;
  }
  restyle(false);
});
document.addEventListener('change', (e) => {
  if (e.target.dataset.pick && e.target.type === 'color') restyle();
});
function themeEvent(a, k) {
  if (['shape', 'mode'].includes(a)) {
    prefs[a] = k;
    restyle();
    return true;
  }
  if (a === 'mistMode' || a === 'liquidMode') {
    const next = a === 'mistMode' ? 'mist' : 'liquid';
    prefs.material = prefs.material === next ? 'flat' : next;
    restyle();
    return true;
  }
  if (a === 'wallToggle') {
    if (!photos.wall) {
      imageSlot = 'wall';
      $('imageFile').setAttribute('accept', 'image/*');
      $('imageFile').click();
    } else {
      prefs.landscape = prefs.landscape === 'photo' ? '' : 'photo';
      restyle();
    }
    return true;
  }
  if (['dynamic', 'motion'].includes(a)) {
    prefs[a] = !prefs[a];
    restyle();
    return true;
  }
  if (a === 'photo' || a === 'folder') {
    imageSlot = k;
    const input = $('imageFile');
    if (a === 'folder') input.removeAttribute('accept');
    else input.setAttribute('accept', 'image/*');
    input.click();
    return true;
  }
  if (a === 'discard') {
    changePhoto(k);
    return true;
  }
  if (a === 'appearance') {
    sheet('外观与主题', appearance);
    return true;
  }
  if (a === 'details') {
    sheet('精细调整', appearanceDetails);
    return true;
  }
  if (a === 'resetFine') {
    for (const k of Object.keys(defaults)) if (k === 'bg' || k.endsWith('Color')) prefs[k] = '';
    restyle();
    return true;
  }
  if (a === 'resetTheme') {
    ask('恢复默认外观', '将清除本地背景图片和配色设置。模块配置与快照不受影响。', '恢复默认', () => {
      prefs = { ...defaults, refresh: prefs.refresh, zreload: prefs.zreload, clean: prefs.clean };
      for (const slot of photoSlots) {
        delete photos[slot];
        delete samples[slot];
        try {
          localStorage.removeItem(storageKey + '.' + slot);
        } catch {}
      }
      closeSheet();
      restyle();
    });
    return true;
  }
  return false;
}
const onScheme = () => {
  if (prefs.mode === 'system') {
    applyTheme();
    draw();
  }
};
if (scheme.addEventListener) scheme.addEventListener('change', onScheme);
else scheme.addListener(onScheme);
