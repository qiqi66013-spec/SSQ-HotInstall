// SSQ HotInstall · local WebUI bridge and view primitives, 2026-12-27
// SPDX-License-Identifier: GPL-3.0-only
'use strict';
const $ = (id) => document.getElementById(id);
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const hexEntities = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => hexEntities[c]);
const parts = (s) =>
  String(s || '')
    .split(/\r?\n/)
    .filter(Boolean);
const int = (n) => Math.max(0, parseInt(n, 10) || 0);
const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
const pad = (n) => String(n).padStart(2, '0');
const dateKey = (date) => [date.getFullYear(), pad(date.getMonth() + 1), pad(date.getDate())].join('-');
function stamp(s, year = true) {
  const d = new Date(int(s) * 1000);
  return !int(s) || isNaN(d)
    ? '时间未知'
    : dateKey(d).slice(year ? 0 : 5) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
}
function amount(bytes) {
  let value = int(bytes),
    unit = 0;
  while (value >= 1024 && unit < 4) {
    value /= 1024;
    unit++;
  }
  return Number(value.toFixed(value < 10 ? 2 : 1)) + ' ' + ['B', 'KB', 'MB', 'GB', 'TB'][unit];
}
const size = (kb) => amount(int(kb) * 1024);
const version = (v) => (v ? (/^\d/.test(v) ? 'v' : '') + v : '未知版本');
const unique = (list) => Array.from(new Set(list));
function pairs(text) {
  const result = Object.create(null);
  for (const line of parts(text)) {
    const sep = line.indexOf('=');
    if (sep > 0) result[line.slice(0, sep)] = line.slice(sep + 1);
  }
  return result;
}
function encodeChunk(bytes) {
  let raw = '';
  for (let n = 0; n < bytes.length; n += 4096) raw += String.fromCharCode(...bytes.subarray(n, n + 4096));
  return btoa(raw);
}
const utf64 = (s) => encodeChunk(new TextEncoder().encode(s));
const isId = (s) => typeof s === 'string' && /^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$/.test(s);
const nativeUI = !!(window.ksu && typeof window.ksu.exec === 'function');
const methods = new Set(
  (
    'page log errors error-view selfcheck clear-log error-clear apply add-skip del-skip ' +
    'reload-all reload-status start stop set-auto set-zygote set-auto-update auto-update check-update update-status ' +
    'rescue-now rescue-restore rescue-reset meta-install meta-remount set-lsp-targets uninstall snapshot-create ' +
    'snapshot-delete snapshot-lock snapshot-tag rollback conflict-check compare clear-snapshots clear-all-snapshots ' +
    'export export-snap import-begin import-chunk import-finish'
  ).split(' ')
);
const messages = {
  busy: '已有模块任务在执行，请稍后重试',
  locked: '快照已锁定，请先解锁',
  missing: '目标已经不存在，请刷新',
  start_failed: '守护进程未能启动，请查看运行日志',
  stop_failed: '无法停止守护进程',
  bad_id: '模块 ID 无效',
  bundle_missing: '找不到内置的元模块安装包',
  installed_pending: '已安装，重启后生效',
  already_installed: '已存在其他元模块，未覆盖',
  install_failed: '元模块安装失败，请检查日志',
  no_metamodule: '尚未启用元模块',
  remount_failed: '分区重新挂载失败',
  bad_snapshot: '无效的快照标识',
  missing_module: '未找到模块',
  create_failed: '未生成快照，请检查存储空间和模块状态',
  self: '请在管理器中卸载热安装自身',
  metamodule: '元模块请在管理器内卸载并重启',
  bad_file: '无效的文件名',
  confirm_required: '关键模块需要确认',
  lock_failed: '无法变更锁定状态',
  bad_archive: '归档文件格式错误',
  extract: '无法解压快照归档',
  no_snapshots: '归档中没有可用的快照',
  chunk_too_large: '归档分块过大',
  decode: '分块写入失败',
};
// Only the installed SSQ entry point is called. Values are shell-quoted as separate arguments.
let pipe = Promise.resolve(),
  ticket = 0;
function invoke(method, ...args) {
  if (!nativeUI) return Promise.reject(new Error('需要从 KernelSU 模块页进入 WebUI'));
  if (!methods.has(method) || args.some((x) => /\x00|[\r\n]/.test(String(x))))
    return Promise.reject(new Error('参数格式不正确'));
  const line = [
    'sh /data/adb/modules/hot_install_helper/webui.sh',
    method,
    ...args.map((x) => "'" + String(x).replace(/'/g, "'\\''") + "'"),
  ].join(' ');
  function start() {
    return new Promise((resolve, reject) => {
      const key = 'ssqReply' + Date.now() + 'x' + ++ticket;
      const clean = () => {
        clearTimeout(timer);
        delete window[key];
      };
      const timer = setTimeout(() => {
        clean();
        reject(new Error('请求超时，操作可能仍在进行。请刷新后确认结果'));
      }, 120000);
      window[key] = (code, stdout, stderr) => {
        clean();
        const output = String(stdout || '').trim();
        const log = ['log', 'error-view', 'selfcheck'].includes(method);
        const err = !log && /^error=([^\n]+)$/m.exec(output);
        if (err || (!log && output === 'busy') || (Number(code) && !(method === 'log' && !output))) {
          const key = err ? err[1] : output;
          reject(
            new Error(messages[key] || String(stderr || key || '操作失败，请查看运行日志').slice(0, 170))
          );
        } else resolve(output);
      };
      try {
        window.ksu.exec(line, key);
      } catch (e) {
        clean();
        reject(e);
      }
    });
  }
  const result = pipe.then(start);
  pipe = result.catch(() => {});
  return result;
}
async function accepted(...params) {
  const text = await invoke(...params);
  if (text !== 'ok') throw new Error(text || '操作未完成，请重试');
}
function decodePage(text) {
  const sections = Object.create(null);
  let k;
  for (const line of parts(text)) {
    if (/^@@[A-Z]+$/.test(line)) {
      k = line.slice(2);
      sections[k] = [];
    } else if (k) sections[k].push(line);
  }
  if (!sections.END || !sections.STATUS || !sections.OVERVIEW || !sections.STORAGE)
    throw new Error('模块返回的信息不完整，请核对安装版本');
  const status = pairs(sections.STATUS.join('\n')),
    meta = pairs((sections.META || []).join('\n'));
  if (!['1', '0'].includes(status.daemon)) throw new Error('无法读取守护进程状态');
  const byId = new Map();
  let count = 0,
    kb = 0,
    cap = 0,
    keep = 0;
  const storage = [];
  for (const line of sections.OVERVIEW) {
    const [kind, id, ...v] = line.split('|');
    if (!isId(id)) continue;
    if (kind === 'module')
      byId.set(id, {
        id,
        name: v[0] || id,
        ver: v[1],
        critical: v[4] === '1',
        excluded: v[5] === '1',
        items: [],
        kb: int(v[3]),
      });
    if (kind === 'snap' && byId.has(id) && isId(v[0]))
      byId.get(id).items.push({
        id: v[0],
        version: v[1],
        at: int(v[2]),
        kb: int(v[3]),
        locked: v[4] === '1',
        tag: v[5] || '',
        sum: v[6] || '',
      });
  }
  for (const line of sections.STORAGE) {
    const [type, a, b, c] = line.split('|');
    if (type === 'module' && isId(a)) {
      count += int(b);
      storage.push({ id: a, count: int(b), kb: int(c) });
    }
    if (type === 'total') kb = int(a);
    if (type === 'limits') {
      keep = int(a);
      cap = int(b);
    }
  }
  const modules = [...byId.values()];
  for (const m of modules) m.items.sort((a, b) => b.at - a.at);
  const skip = (sections.SKIP || []).filter(isId);
  const pending = [];
  for (const line of sections.PENDING || []) {
    const [id, skipped] = line.split('|');
    if (!isId(id)) continue;
    if (skipped === '1') skip.push(id);
    else if (!skip.includes(id)) pending.push(id);
  }
  return {
    status,
    meta,
    byId,
    modules,
    storage,
    skip: unique(skip),
    pending,
    count,
    kb,
    cap,
    keep,
    update: (sections.UPDATE || []).join(' '),
  };
}
let data,
  loading = false,
  working = false,
  page = 0,
  failed = '',
  autoChecked = false;
let notices, returnFocus;
const stack = [];
const here = () => stack[stack.length - 1];
function showNotice(msg, bad = false) {
  clearTimeout(notices);
  const el = $('notice');
  el.className = bad ? 'alert' : '';
  el.textContent = msg;
  $('announcer').classList.add('visible');
  notices = setTimeout(() => $('announcer').classList.remove('visible'), bad ? 4800 : 2700);
}
function progress(msg) {
  const el = $('progress');
  el.hidden = !msg;
  el.innerHTML = msg ? '<span class="spinner"></span><b>' + esc(msg) + '</b>' : '';
}
async function perform(label, job, reload = true) {
  if (working || loading) {
    showNotice('正在读取数据，请稍后再试');
    return;
  }
  working = true;
  progress(label);
  try {
    const msg = await job();
    if (reload) await refresh(false, true);
    if (msg && (!reload || !failed)) showNotice(msg);
  } catch (e) {
    showNotice(e.message || String(e), true);
  } finally {
    working = false;
    progress('');
  }
}
async function refresh(tell = false, internal = false) {
  if (!nativeUI || loading || (working && !internal)) return;
  loading = true;
  document.body.classList.add('syncing');
  try {
    const next = decodePage(await invoke('page'));
    data = next;
    failed = '';
    draw();
    if (here() && here().live) renderSheet();
    if (tell) showNotice('状态已刷新');
    if (data.status.autoupdate === '1' && !autoChecked) {
      autoChecked = true;
      const whenIdle = () => {
        if (!autoChecked || data.status.autoupdate !== '1' || updateTimer) return;
        if (loading || working || document.hidden) setTimeout(whenIdle, 1200);
        else checkVersion(true);
      };
      setTimeout(whenIdle, 450);
    }
    if (data.status.autoupdate !== '1') autoChecked = false;
  } catch (e) {
    failed = e.message || String(e);
    draw();
    if (data || tell) showNotice('刷新失败 · ' + failed, true);
  } finally {
    loading = false;
    document.body.classList.remove('syncing');
  }
}
// One native dialog holds a stack of drill-down views. Back restores the previous scroll position.
function sheet(title, content, options = {}) {
  if (here()) here().scroll = $('sheet').scrollTop;
  else returnFocus = document.activeElement;
  stack.push({ title, content, scroll: 0, ...options });
  if (!$('modal').hasAttribute('open')) {
    if ($('modal').showModal) $('modal').showModal();
    else $('modal').setAttribute('open', '');
    document.documentElement.classList.add('overlay');
    $('modal').append($('announcer'), $('progress'));
  }
  renderSheet(true);
}
function renderSheet(move = false) {
  const view = here();
  if (!view) return;
  const back = stack.length > 1;
  const y = move ? view.scroll : $('sheet').scrollTop;
  $('sheetBar').innerHTML =
    (back ? iconBtn('back', '返回', 'back') : '') +
    '<h2 id="sheetTitle">' +
    esc(view.title) +
    '</h2>' +
    iconBtn('close', '关闭窗口', 'close');
  $('sheet').innerHTML = typeof view.content === 'function' ? view.content() : view.content;
  $('sheet').scrollTop = y;
  if (move) {
    const focus = $('sheet').querySelector('[data-focus]') || $('sheetBar').querySelector('button');
    if (focus) focus.focus({ preventScroll: true });
  }
  if (view.after) view.after();
  lenses();
}
function closeSheet(all = false) {
  if (!here()) return;
  do {
    const v = stack.pop();
    if (v.exit) v.exit();
  } while (all && stack.length);
  if (here()) {
    renderSheet(true);
    return;
  }
  document.body.append($('announcer'), $('progress'));
  if ($('modal').close) $('modal').close();
  else $('modal').removeAttribute('open');
  $('sheet').replaceChildren();
  document.documentElement.classList.remove('overlay');
  if (returnFocus && returnFocus.isConnected) returnFocus.focus({ preventScroll: true });
}
function ask(title, message, ok, yes, options = {}) {
  const { danger, extra = '', check = '', symbol = danger ? 'warning' : 'bolt' } = options;
  sheet(
    title,
    '<div class="ask">' +
      badge(symbol, danger ? 'red' : 'blue') +
      '<div>' +
      esc(message) +
      '</div></div>' +
      extra +
      (check
        ? '<label class="agree"><input type="checkbox" id="agreed">' + esc(check) + '</label>'
        : '') +
      '<div class="choices">' +
      btn('back', '取消', '', 'soft') +
      btn('accept', ok, '', danger ? 'danger' : 'primary', '', !!check) +
      '</div>',
    { yes }
  );
}
function dispatch(action, key, element) {
  const view = here();
  if (action === 'accept' && view && view.yes) {
    if ($('agreed') && !$('agreed').checked) return;
    return view.yes();
  }
  if (action === 'back') return closeSheet();
  if (action === 'close') return closeSheet(true);
  if (action === 'nav') return navigate(Number(key));
  if (action === 'refresh') return refresh(true);
  if (libraryEvent(action, key, element)) return;
  if (themeEvent(action, key, element)) return;
  appEvent(action, key, element);
}
document.addEventListener('click', (e) => {
  if (working) return;
  const b = e.target.closest('[data-act]');
  if (b && !b.disabled) dispatch(b.dataset.act, b.dataset.key || '', b);
});
$('modal').addEventListener('click', (e) => {
  if (e.target === $('modal') && !working) closeSheet();
});
$('modal').addEventListener('cancel', (e) => {
  e.preventDefault();
  if (!working) closeSheet();
});
document.addEventListener('change', (e) => {
  if (e.target.id === 'agreed')
    $('sheet').querySelector('[data-act="accept"]').disabled = !e.target.checked;
});
