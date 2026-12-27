// SSQ HotInstall · snapshot browser, calendar, comparison and transfers
// SPDX-License-Identifier: GPL-3.0-only
'use strict';
const filter = { query: '', status: 'all', period: '7', start: '', end: '', bin: -1 };
let buckets = [],
  activeId = '',
  chosen = [],
  cal;
const localDay = (key) => new Date(key + 'T12:00:00');
function shift(date, delta) {
  const value = new Date(date);
  value.setDate(value.getDate() + delta);
  return value;
}
const latest = () =>
  [...data.modules].sort(
    (a, b) => (b.items[0]?.at || 0) - (a.items[0]?.at || 0) || a.name.localeCompare(b.name)
  );
function storageBar() {
  const pct = data.cap ? Math.min(100, Math.round((data.kb / (data.cap * 1024)) * 100)) : 0;
  const top = data.storage
    .filter((m) => m.kb)
    .sort((a, b) => b.kb - a.kb)
    .slice(0, 3);
  const used = top.reduce((n, r) => n + r.kb, 0);
  const colors = ['var(--solid)', '#9889fc', '#42bba1', '#ecaf58'];
  return `<div class="storage"><div class="spread"><b>${size(data.kb)}</b><small>${data.cap ? '上限 ' + data.cap + ' MB' : '上限未设置'}</small></div><div class="meter">
    ${[...top.map((t) => t.kb), data.kb - used].map((v, i) => `<i style="width:${(v * pct) / (data.kb || 1)}%;background:${colors[i]}"></i>`).join('')}</div>
    <div class="spread"><small>${data.count} 份快照</small><small>每个模块保留 ${data.keep} 版</small></div></div>`;
}
function buildBins() {
  const custom = filter.period === 'custom',
    today = new Date();
  const end = custom ? localDay(filter.end) : today;
  const start = custom ? localDay(filter.start) : shift(end, 1 - int(filter.period));
  const total = 1 + Math.round((localDay(dateKey(end)) - localDay(dateKey(start))) / 86400000);
  const span = Math.max(1, Math.ceil(total / 31));
  buckets = [];
  for (let i = 0; i < total; i += span) {
    const from = dateKey(shift(start, i)),
      to = dateKey(shift(start, Math.min(total - 1, i + span - 1)));
    buckets.push({ from, to, n: 0, kb: 0, ids: new Set() });
  }
  for (const m of data.modules)
    for (const item of m.items) {
      if (!item.at) continue;
      const key = dateKey(new Date(item.at * 1000));
      const b = buckets.find((b) => b.from <= key && b.to >= key);
      if (b) {
        b.n++;
        b.kb += item.kb;
        b.ids.add(m.id);
      }
    }
}
let track = 'n';
function chart() {
  buildBins();
  const first = buckets[0],
    last = buckets[buckets.length - 1];
  if (!first) return '';
  const peak = Math.max(1, ...buckets.map((b) => b[track]));
  const duration = segments('period', filter.period, [
    ['7', '7 天'],
    ['14', '14 天'],
    ['30', '30 天'],
    ['custom', '自选'],
  ]);
  const marks = buckets
    .map(
      (b, i) =>
        `<button role="option" aria-label="${b.from}，${b.n} 份，共 ${size(b.kb)}" aria-selected="false" ${act('mark', i)}></button>`
    )
    .join('');
  const points = buckets.map((v, i) => [
    ((i + 0.5) * 336) / buckets.length,
    120 - (v[track] / peak) * 109,
  ]);
  let line = '';
  for (let i = 0; i < points.length; i++) {
    const [x, y] = points[i];
    if (!i) line = 'M' + x + ' ' + y;
    else {
      const [prevX, prevY] = points[i - 1],
        mid = (prevX + x) * 0.5;
      line += ` C${mid} ${prevY} ${mid} ${y} ${x} ${y}`;
    }
  }
  const trace = `<svg viewBox="0 0 336 128" preserveAspectRatio="none" class="trace" aria-hidden="true">
    <defs><linearGradient id="fadeInk" x1="0" y1="0" x2="0" y2="1">
    <stop stop-color="currentColor" stop-opacity=".23"/><stop offset="1" stop-color="currentColor" stop-opacity=".015"/></linearGradient></defs>
    <path stroke="var(--line)" d="M0 11H336 M0 47H336 M0 84H336 M0 120H336"/>
    <path d="${line} L${points[points.length - 1][0]} 120 L${points[0][0]} 120 Z" fill="url(#fadeInk)"/>
    <path fill="none" d="${line}" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" vector-effect="non-scaling-stroke"/>
    ${points.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="${points.length > 16 ? 1.8 : 3.4}" fill="rgb(var(--card))" stroke="currentColor" stroke-width="1.7"/>`).join('')}
    </svg>`;
  return `<div class="period">${duration}</div>
    <article class="surface chart" data-series="${track}">
    <div class="chartTools">${[
      ['n', '快照数量'],
      ['kb', '存储占用'],
    ]
      .map(([k, t]) => `<button ${act('series', k)} aria-pressed="${k === track}">${t}</button>`)
      .join('')}
    <small>峰值 ${buckets.every((b) => b[track] === 0) ? '0' : track === 'n' ? peak + ' 份' : size(peak)}</small></div>
    <div id="bars" role="listbox" aria-orientation="horizontal" aria-label="按创建日期筛选">${trace}${marks}</div>
    <div class="spread axis"><span>${first.from}</span><button ${act('period', 'custom')}>${icon('calendar', 14)}日期区间</button><span>${last.to}</span></div>
    <div id="intervalInfo" aria-live="polite"></div></article>`;
}
function selectBin(index) {
  const chosen = buckets[index];
  filter.bin = chosen ? index : -1;
  const bins = chosen ? [chosen] : buckets;
  const total = bins.reduce((n, b) => n + b.n, 0),
    kb = bins.reduce((n, b) => n + b.kb, 0);
  $('intervalInfo').innerHTML =
    `<strong>${total}</strong> 份 <i></i> ${size(kb)}<span>${chosen ? (chosen.from === chosen.to ? chosen.from.slice(5) : chosen.from.slice(5) + ' 至 ' + chosen.to.slice(5)) : '区间内保留的快照'}</span>`;
  [...$('bars').querySelectorAll('button')].forEach((b, i) =>
    b.setAttribute('aria-selected', i === filter.bin)
  );
  $('bars').classList.toggle('dim', !!chosen);
  renderModules();
}
function library() {
  const html =
    section('模块快照', '归档管理', 'archive') +
    chart() +
    section('模块列表', '存储占用', 'showStorage') +
    `<div class="find"><label>${icon('search', 18)}<input id="search" type="search" aria-label="搜索模块" placeholder="搜索模块名称或 ID" value="${esc(filter.query)}" autocomplete="off"></label></div>
    <div class="filters">${[
      ['all', '全部'],
      ['saved', '有快照'],
      ['locked', '已锁定'],
      ['none', '无快照'],
    ]
      .map(([k, t]) => `<button ${act('filter', k)} aria-pressed="${filter.status === k}">${t}</button>`)
      .join('')}</div>
    <div id="moduleList"></div>` +
    hint('图表按创建日统计仍在列表中的快照。点按或拖动曲线可筛选模块，再点一次取消。');
  queueMicrotask(() => {
    if ($('bars')) selectBin(filter.bin);
  });
  return html;
}
function moduleRows(items) {
  return items
    .map(
      (m) => `<button class="row module" ${act('module', m.id)}>${moduleIcon(m.id)}
    <span class="desc"><b>${esc(m.name)}</b><small>${esc(version(m.ver))} · ${esc(m.id)}</small></span>
    <span class="modStats">${m.items.length ? `<b>${m.items.length} 份</b><small>${size(m.kb)}</small>` : '<small>暂无快照</small>'}</span>${icon('chevron', 16)}</button>`
    )
    .join('');
}
function renderModules() {
  if (!$('moduleList')) return;
  const q = filter.query.trim().toLowerCase(),
    bin = buckets[filter.bin];
  const matches = latest().filter((m) => {
    if (bin && !bin.ids.has(m.id)) return false;
    if (![m.id, m.name].some((x) => x.toLowerCase().includes(q))) return false;
    return {
      all: true,
      saved: m.items.length > 0,
      locked: m.items.some((i) => i.locked),
      none: m.items.length === 0,
    }[filter.status];
  });
  $('moduleList').innerHTML =
    (bin ? btn('unmark', '取消日期筛选', 'close', 'small soft') : '') +
    group(
      moduleRows(matches) ||
        empty('search', data.modules.length ? '没有符合条件的模块' : '还没有可管理的模块')
    );
  lenses();
}
document.addEventListener('input', (e) => {
  if (e.target.id === 'search') {
    filter.query = e.target.value;
    renderModules();
  }
});
let scrub = null,
  ignoreMark = 0;
document.addEventListener('pointerdown', (e) => {
  if (e.target.closest('#bars')) scrub = { x: e.clientX, id: e.pointerId, drag: false };
});
document.addEventListener('pointermove', (e) => {
  if (scrub?.id !== e.pointerId || !$('bars') || (Math.abs(e.clientX - scrub.x) < 5 && !scrub.drag))
    return;
  scrub.drag = true;
  const r = $('bars').getBoundingClientRect();
  const next = clamp(
    Math.floor(((e.clientX - r.left) / r.width) * buckets.length),
    0,
    buckets.length - 1
  );
  if (next !== filter.bin) selectBin(next);
});
for (const name of ['pointerup', 'pointercancel'])
  document.addEventListener(name, () => {
    if (scrub?.drag) ignoreMark = Date.now() + 350;
    scrub = null;
  });
document.addEventListener('keydown', (e) => {
  if (!e.target.closest('#bars button') || !['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key))
    return;
  e.preventDefault();
  const i = Number(e.target.dataset.key);
  const last = buckets.length - 1;
  const next =
    e.key === 'Home' ? 0 : e.key === 'End' ? last : clamp(i + (e.key === 'ArrowLeft' ? -1 : 1), 0, last);
  selectBin(next);
  $('bars').querySelectorAll('button')[next].focus({ preventScroll: true });
});
function calendar() {
  const d = cal.month,
    y = d.getFullYear(),
    m = d.getMonth();
  const first = new Date(y, m, 1),
    total = new Date(y, m + 1, 0).getDate();
  const start = cal.start,
    end = cal.end;
  let dates = '<i></i>'.repeat((first.getDay() + 6) % 7);
  for (let n = 1; n <= total; n++) {
    const key = dateKey(new Date(y, m, n)),
      marked = key === start || key === end;
    dates += `<button ${act('day', key)} aria-label="${key}" aria-pressed="${marked}" class="${start < key && key < end ? 'inRange' : ''}" ${key > dateKey(new Date()) ? 'disabled' : ''}>${n}</button>`;
  }
  return (
    `<div class="chosenRange">${esc(start || '选择开始日期')}　—　${esc(end || '结束日期')}</div>
    <div class="spread month">${iconBtn('prev', '上个月', 'back')}<b>${y} 年 ${m + 1} 月</b>${iconBtn('next', '下个月', 'chevron')}</div>
    <div class="calendar">${[...'一二三四五六日'].map((t) => '<small>' + t + '</small>').join('')}${dates}</div>` +
    hint('依次点选开始与结束日期。再次点选同一天可查看单日。') +
    btn('calendarOK', '查看此区间', 'check', 'primary wide', '', !end)
  );
}
function changePeriod(k) {
  if (k === 'custom') {
    const d = filter.end ? localDay(filter.end) : new Date();
    cal = { month: new Date(d.getFullYear(), d.getMonth(), 1), start: filter.start, end: filter.end };
    sheet('选择日期范围', calendar);
  } else {
    filter.period = k;
    filter.bin = -1;
    draw();
  }
}
const currentModule = () => data.byId.get(activeId);
const findSnapshot = (id) => currentModule()?.items.find((x) => x.id === id);
function moduleDetail() {
  const m = currentModule();
  if (!m) return empty('box', '此模块已不在列表中');
  chosen = chosen.filter((id) => findSnapshot(id));
  const id = m.id,
    cnt = m.items.length;
  return (
    group(
      `<div class="row">${moduleIcon(id)}<span class="desc"><b>${esc(version(m.ver))}</b><small>${esc(id)}</small></span>${m.critical ? pill('关键模块', 'amber') : ''}</div>`
    ) +
    (m.excluded ? hint('该模块已排除自动快照，仍可手动创建。') : '') +
    `<div class="pair">${btn('create', '创建快照', 'plus', 'primary') + btn('compare', '对比 ' + chosen.length + '/2', 'compare', 'soft', '', chosen.length !== 2)}</div>` +
    section('历史快照 · ' + cnt, `<small>${size(m.kb)}</small>`) +
    group(
      m.items
        .map(
          (it) => `<div class="snapLine">
      <button class="selectSnap" role="checkbox" aria-label="选择 ${esc(it.id)} 用于对比" aria-checked="${chosen.includes(it.id)}" ${act('selectSnap', it.id)}><i>${chosen.includes(it.id) ? icon('check', 14) : ''}</i></button>
      <button class="record" ${act('snapshot', it.id)}><span class="desc"><b>${it.locked ? icon('lock', 14) : ''}${esc(it.tag || version(it.version))}</b>
      <small>${stamp(it.at)} · ${size(it.kb)}</small></span>${icon('chevron', 16)}</button></div>`
        )
        .join('') || empty('stack', '还没有快照', '可手动保存当前模块版本')
    ) +
    (cnt ? hint('勾选两份快照进行对比。点按记录可回滚、修改标签、锁定或导出。') : '') +
    group(
      (cnt && id !== 'all'
        ? row('export', '导出本模块快照', '', 'exportModule') +
          row('trash', '清理未锁定快照', '', 'cleanModule', '', 'amber')
        : '') +
        row(
          data.skip.includes(id) ? 'check' : 'stop',
          data.skip.includes(id) ? '移出跳过列表' : '跳过该模块的安装热应用',
          '',
          data.skip.includes(id) ? 'include' : 'exclude',
          '',
          'violet',
          id
        ) +
        row('trash', '热卸载模块', '会删除模块和相关快照', 'uninstall', '', 'rose')
    )
  );
}
function snapshotDetail() {
  const it = findSnapshot(here().snap);
  if (!it) return empty('info', '找不到这个快照');
  return (
    group(
      row('box', version(it.version), stamp(it.at), '', pill(size(it.kb))) +
        row('tag', '标签', it.tag || '未设置', 'tag', '', 'violet') +
        switchRow(
          it.locked ? 'lock' : 'unlock',
          '锁定快照',
          '保留此快照，避免常规清理',
          'lock',
          it.locked,
          'mint'
        )
    ) +
    group(
      row('reload', '回滚至此版本', '先检查属性与文件冲突', 'rollback') +
        row('export', '单独导出', '', 'exportOne', '', 'mint') +
        (!it.locked ? row('trash', '删除快照', '', 'deleteSnap', '', 'rose') : '')
    ) +
    hint('快照 ID · ' + it.id) +
    (it.sum ? `<details><summary>SHA-256</summary><pre>${esc(it.sum)}</pre></details>` : '')
  );
}
function labelSnapshot(edit) {
  const it = edit ? findSnapshot(here().snap) : null;
  ask(
    edit ? '修改标签' : '创建快照',
    edit
      ? '输入新标签，也可留空移除标签。'
      : '即将保存 ' + currentModule().name + ' 的当前版本，可填写标签。',
    edit ? '保存' : '创建',
    () => {
      const tag = $('tagName')
        .value.trim()
        .replace(/[|\r\n]/g, ' ');
      perform('保存快照', async () => {
        if (edit) await accepted('snapshot-tag', activeId, it.id, utf64(tag));
        else {
          const result = pairs(await invoke('snapshot-create', activeId, utf64(tag)));
          if (!result.snapshot) throw new Error('创建失败，请检查日志');
        }
        closeSheet();
        return edit ? '标签已保存' : '快照已创建';
      });
    },
    {
      symbol: 'tag',
      extra: `<input id="tagName" type="text" aria-label="快照标签" maxlength="80" placeholder="例如，更新前备份" value="${esc(it?.tag)}" data-focus>`,
    }
  );
}
function compare() {
  if (chosen.length !== 2) return;
  const snaps = chosen.map(findSnapshot).sort((a, b) => a.at - b.at);
  perform(
    '正在比较两份快照',
    async () => {
      const text = await invoke('compare', activeId, ...snaps.map((it) => it.id));
      const meta = pairs(text),
        lines = parts(text).filter((l) => /^(added|changed|deleted)\t/.test(l));
      const entries = lines
        .map((l) => {
          const [type, file, was, now] = l.split('\t');
          const [msg, color] = {
            added: ['新增', 'mint'],
            changed: ['修改', 'blue'],
            deleted: ['删除', 'rose'],
          }[type];
          return `<div class="row">${pill(msg, color)}<div class="desc"><b>${esc(file)}</b><small>${amount(was)}${now ? ' → ' + amount(now) : ''}</small></div></div>`;
        })
        .join('');
      const detail = snaps
        .map((it, i) =>
          row(
            i ? 'stack' : 'clock',
            it.tag || it.id,
            stamp(it.at) + ' · ' + version(it.version),
            '',
            pill(size(i ? meta.size_b : meta.size_a))
          )
        )
        .join('');
      sheet(
        '对比结果',
        group(detail) +
          section('文件变化 · ' + lines.length) +
          group(entries || empty('double', '两个版本的文件一致'))
      );
    },
    false
  );
}
function rollback() {
  const it = findSnapshot(here().snap),
    m = currentModule();
  perform(
    '正在检查冲突',
    async () => {
      const raw = await invoke('conflict-check', m.id, it.id);
      const conflicts = parts(raw).filter((line) => /^(prop|sysfile)\|/.test(line));
      const issues = int(pairs(raw).conflict);
      const note = issues
        ? `<div class="caution">发现 ${issues} 项重复属性或文件</div><pre>${conflicts
            .map((line) => {
              const [kind, name, id] = line.split('|');
              return (kind === 'prop' ? '属性 ' : '文件 ') + esc(name) + ' · ' + esc(id);
            })
            .join('\n')}</pre>`
        : hint('未发现已记录的属性或文件冲突。');
      ask(
        '确认回滚',
        m.name +
          ' → ' +
          version(it.version) +
          '\n' +
          stamp(it.at) +
          ' · ' +
          (it.tag || it.id) +
          '\n系统将尝试先备份当前版本，再恢复快照并重跑模块脚本。',
        '回滚',
        () => {
          const clean = $('cleanRestore').checked;
          prefs.clean = clean;
          savePrefs();
          closeSheet();
          perform('正在回滚', async () => {
            const rc = pairs(await invoke('rollback', m.id, it.id, 'confirm', clean ? '1' : '0')).rc;
            if (rc !== '0') throw new Error('回滚失败，检查快照完整性和运行日志');
            closeSheet();
            return '已回滚至 ' + version(it.version);
          });
        },
        {
          danger: true,
          symbol: 'reload',
          check: m.critical ? '确认回滚关键模块' : issues ? '已查看冲突，继续回滚' : '',
          extra:
            note +
            `<label class="agree"><input type="checkbox" id="cleanRestore" ${prefs.clean ? 'checked' : ''}>删除当前版本中快照之外的新增文件</label>`,
        }
      );
    },
    false
  );
}
function spaceView() {
  const sorted = [...data.storage].sort((a, b) => b.kb - a.kb);
  return (
    group(storageBar()) +
    section('模块占用') +
    group(
      sorted
        .map((s) =>
          row(
            'storage',
            moduleTitle(s.id),
            s.count + ' 份' + (data.byId.has(s.id) ? '' : ' · 未关联已安装模块'),
            data.byId.has(s.id) ? 'module' : s.id === 'all' ? '' : 'orphan',
            pill(size(s.kb)),
            'blue',
            s.id
          )
        )
        .join('') || empty('stack', '尚无快照')
    )
  );
}
function archiveView() {
  return (
    group(storageBar() + row('storage', '查看各模块占用', '', 'showStorage')) +
    group(
      row('import', '导入归档', '支持 SSQ 导出的 ZIP 和 TAR.GZ', 'import', '', 'mint') +
        row('export', '导出全部快照', '', 'exportAll')
    ) +
    section('释放空间') +
    group(
      row('trash', '清理未锁定快照', '保留锁定的快照', 'cleanLoose', '', 'amber') +
        row('warning', '清空全部快照', '包括所有锁定项，无法撤销', 'erase', '', 'rose')
    )
  );
}
function exportFile(unit, id) {
  perform(
    '正在打包快照',
    async () => {
      const out = pairs(
        await invoke(
          ...(unit === 'snap'
            ? ['export-snap', activeId, id]
            : ['export', unit === 'one' ? activeId : unit === 'byId' ? id : 'all'])
        )
      );
      if (!/^export\/[a-z0-9_.-]+\.(zip|tar\.gz)$/i.test(out.url || ''))
        throw new Error('未生成归档，请确认存在快照');
      const link = `<a class="btn primary wide" download="${esc(out.name)}" href="${esc(out.url)}">${icon('import', 18)}保存归档</a>`;
      sheet(
        '导出完成',
        group(row('archive', out.name, size(out.size_kb))) +
          link +
          hint('若管理器不支持下载，可在以下路径找到文件。仅保留最近 8 份导出。') +
          `<pre>${esc(out.file)}</pre>` +
          btn('copyPath', '复制路径', 'copy', 'soft wide'),
        { file: out.file }
      );
    },
    false
  );
}
$('archiveFile').onchange = (e) => {
  const f = e.target.files[0];
  e.target.value = '';
  if (!f) return;
  if (!f.size) {
    showNotice('文件为空', true);
    return;
  }
  ask(
    '导入快照',
    f.name + ' · ' + amount(f.size) + '\n仅导入你信任的 SSQ 备份。导入不会自动回滚。',
    '导入',
    () => {
      closeSheet();
      perform('准备导入', async () => {
        await accepted('import-begin');
        const step = 49152;
        for (let i = 0; i < f.size; i += step) {
          const bytes = new Uint8Array(await f.slice(i, i + step).arrayBuffer());
          await accepted('import-chunk', encodeChunk(bytes));
          progress('导入中 · ' + Math.floor(((i + bytes.byteLength) * 100) / f.size) + '%');
        }
        const msg = pairs(await invoke('import-finish'));
        if (msg.imported === undefined) throw new Error('无法确认导入结果');
        return '新增 ' + int(msg.imported) + ' 份，跳过 ' + int(msg.skipped) + ' 份';
      });
    },
    { symbol: 'import' }
  );
};
function cleanSnapshots(kind) {
  const all = kind === 'erase',
    mod = kind === 'cleanModule';
  const title = all ? '清空所有快照' : mod ? '清理本模块快照' : '清理未锁定快照';
  const remove = () =>
    perform('正在清理', async () => {
      const result = pairs(
        await invoke(...(all ? ['clear-all-snapshots'] : ['clear-snapshots', mod ? activeId : 'all']))
      );
      if (result.deleted === undefined) throw new Error('未收到清理结果');
      chosen = [];
      closeSheet();
      return '删除 ' + result.deleted + ' 份' + (all ? '' : '，释放 ' + size(result.freed_kb));
    });
  ask(
    title,
    all
      ? '锁定的快照也将删除。建议先导出备份。'
      : '将删除' + (mod ? currentModule().name : '所有模块') + ' 的未锁定快照，此操作无法撤销。',
    all ? '继续' : '清理',
    () => {
      if (!all) return remove();
      closeSheet();
      ask(
        '最后确认',
        '将永久删除 ' + data.count + ' 份快照，已安装的模块文件不受影响。',
        '永久删除',
        remove,
        { danger: true, check: '包括锁定的快照，我了解无法撤销' }
      );
    },
    { danger: true }
  );
}
function libraryEvent(a, k) {
  switch (a) {
    case 'series':
      track = k === 'kb' ? 'kb' : 'n';
      draw();
      break;
    case 'modules':
    case 'lockedList':
    case 'allSnaps':
      filter.query = '';
      filter.status = a === 'modules' ? 'all' : a === 'lockedList' ? 'locked' : 'saved';
      filter.bin = -1;
      navigate(1);
      break;
    case 'period':
      changePeriod(k);
      break;
    case 'mark':
      if (Date.now() > ignoreMark) selectBin(filter.bin === int(k) ? -1 : int(k));
      break;
    case 'unmark':
      selectBin(-1);
      break;
    case 'filter':
      filter.status = k;
      draw();
      break;
    case 'prev':
    case 'next':
      cal.month.setMonth(cal.month.getMonth() + (a === 'prev' ? -1 : 1));
      renderSheet();
      break;
    case 'day':
      if (!cal.start || cal.end) {
        cal.start = k;
        cal.end = '';
      } else [cal.start, cal.end] = [cal.start, k].sort();
      renderSheet();
      break;
    case 'calendarOK':
      Object.assign(filter, { period: 'custom', start: cal.start, end: cal.end, bin: -1 });
      closeSheet();
      draw();
      break;
    case 'module':
      if (data.byId.has(k)) {
        activeId = k;
        chosen = [];
        sheet(moduleTitle(k), moduleDetail, { live: true });
      }
      break;
    case 'create':
      labelSnapshot(false);
      break;
    case 'selectSnap':
      if (chosen.includes(k)) chosen = chosen.filter((x) => x !== k);
      else if (chosen.length < 2) chosen.push(k);
      else return showNotice('最多选择两份，请先取消一份') || true;
      renderSheet();
      break;
    case 'compare':
      compare();
      break;
    case 'snapshot':
      sheet('快照详情', snapshotDetail, { live: true, snap: k });
      break;
    case 'lock': {
      const it = findSnapshot(here().snap);
      saveCommand(
        '更新锁定状态',
        'snapshot-lock',
        [activeId, it.id, it.locked ? '0' : '1'],
        it.locked ? '已解锁' : '已锁定'
      );
      break;
    }
    case 'tag':
      labelSnapshot(true);
      break;
    case 'deleteSnap': {
      const it = findSnapshot(here().snap);
      ask(
        '删除快照',
        '确认删除 ' + (it.tag || it.id) + '？此操作不可恢复。',
        '删除',
        () => {
          perform('删除快照', async () => {
            await accepted('snapshot-delete', activeId, it.id);
            closeSheet();
            closeSheet();
            return '已删除快照';
          });
        },
        { danger: true }
      );
      break;
    }
    case 'rollback':
      rollback();
      break;
    case 'showStorage':
      sheet('存储占用', spaceView, { live: true });
      break;
    case 'archive':
      sheet('归档管理', archiveView, { live: true });
      break;
    case 'orphan':
      sheet(
        k,
        hint('模块不在当前安装列表。仍可导出其快照，也可以清理未锁定的快照。') +
          btn('exportById', '导出快照', 'export', 'soft wide', k) +
          btn('cleanById', '清理未锁定快照', 'trash', 'dangerAlt wide', k)
      );
      break;
    case 'exportById':
      exportFile('byId', k);
      break;
    case 'cleanById':
      ask(
        '清理未锁定快照',
        '将删除 ' + k + ' 的未锁定快照，此操作无法撤销。',
        '清理',
        () => {
          perform('正在清理', async () => {
            const result = pairs(await invoke('clear-snapshots', k));
            if (result.deleted === undefined) throw new Error('未收到清理结果');
            closeSheet();
            closeSheet();
            return '已清理 ' + int(result.deleted) + ' 份快照';
          });
        },
        { danger: true }
      );
      break;
    case 'exportAll':
      exportFile('all');
      break;
    case 'exportModule':
      exportFile('one');
      break;
    case 'exportOne':
      exportFile('snap', here().snap);
      break;
    case 'import':
      $('archiveFile').click();
      break;
    case 'cleanModule':
    case 'cleanLoose':
    case 'erase':
      cleanSnapshots(a);
      break;
    case 'uninstall': {
      const m = currentModule();
      ask(
        '热卸载模块',
        m.name + ' · ' + m.id + '\n将执行卸载脚本，删除模块、待更新内容及其所有快照，锁定项也会删除。',
        '确认卸载',
        () => {
          perform('正在卸载', async () => {
            if (pairs(await invoke('uninstall', m.id, 'confirm')).rc !== '0')
              throw new Error('卸载失败，请查看运行日志');
            closeSheet(true);
            return '已卸载 ' + m.name;
          });
        },
        {
          danger: true,
          extra:
            m.items.length && m.id !== 'all'
              ? btn('exportModule', '先导出本模块快照', 'export', 'soft wide')
              : '',
          check: m.critical ? '我确认卸载关键模块' : '我已了解此操作不可恢复',
        }
      );
      break;
    }
    default:
      return false;
  }
  return true;
}
