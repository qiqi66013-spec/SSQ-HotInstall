// SSQ HotInstall · dashboard, services and diagnostics, 2026-12-27
// SPDX-License-Identifier: GPL-3.0-only
'use strict';
const navItems = [
  ['pulse', '监控', 'SSQ 热安装'],
  ['stack', '快照', '模块快照'],
  ['tune', '热安装配置', '热安装配置'],
  ['gear', '设置', '设置'],
];
const bootLabel = (st) =>
  ({ failed: '上次启动已兜底', waiting: '等待验证', ok: '正常' })[st.boot] || st.boot || '未知';
const rescueLabel = (st) =>
  ({
    waiting: '等待启动完成',
    failed: '上次启动失败',
    rescued: '已触发救砖',
    restored: '已恢复禁用项',
    reset: '计数已重置',
    ok: '正常',
  })[st.rescue_result] ||
  st.rescue_result ||
  '未知';
const metaLabel = (m) =>
  m.enabled === '1' ? '已启用' : m.pending === '1' ? '待重启' : m.installed === '1' ? '未启用' : '未安装';
const bootOk = (st) =>
  st.boot === 'ok' && !int(st.rescue_fail) && !['failed', 'rescued'].includes(st.rescue_result);
const moduleTitle = (id) => data.byId.get(id)?.name || id;
const moduleIcon = (id) =>
  badge(
    'box',
    ['blue', 'violet', 'mint', 'amber', 'rose'][
      Array.from(id).reduce((s, c) => s + c.charCodeAt(0), 0) % 5
    ]
  );
let lastHeader = '';
let positions = [0, 0, 0, 0],
  timerId,
  updateTimer,
  updateStep = 0;
function navigate(idx) {
  if (idx === page) {
    window.scrollTo({
      top: 0,
      behavior:
        prefs.motion && !matchMedia('(prefers-reduced-motion: reduce)').matches ? 'smooth' : 'instant',
    });
    return;
  }
  positions[page] = window.scrollY;
  page = idx;
  applyTheme();
  draw();
  window.scrollTo(0, positions[idx]);
  $('screen').classList.remove('appear');
  void $('screen').offsetHeight;
  $('screen').classList.add('appear');
}
function draw() {
  const header = `<div class="brandRow">
    <small>模块 声声柒　·　UI KongBai白</small>
    <h1>SSQ 热安装<span class="version">${esc(version(data?.status.version || '2.8.3'))}</span></h1>
  </div><div class="tools">${nativeUI ? iconBtn('refresh', '刷新状态', 'sync') : ''}
    <button class="topLink" ${act('about')}>${icon('info', 14)}关于</button></div>`;
  if (header !== lastHeader) {
    $('top').innerHTML = header;
    lastHeader = header;
  }
  if (!$('tabs').childElementCount)
    $('tabs').innerHTML =
      '<i id="lensSelector" aria-hidden="true"></i>' +
      navItems
        .map(([ic, t], i) => `<button ${act('nav', i)}>${icon(ic, 22)}<span>${t}</span></button>`)
        .join('');
  $('tabs').style.setProperty('--index', page);
  document.documentElement.dataset.page = page;
  [...$('tabs').querySelectorAll('button')].forEach((b, i) =>
    b.setAttribute('aria-current', page === i ? 'page' : 'false')
  );
  const prev = $('search'),
    focus = prev && document.activeElement === prev,
    pos = prev?.selectionStart;
  const offline = !nativeUI || failed;
  let main = '';
  if (data || page === 3) main = [overview, library, configuration, settings][page]();
  else if (!offline) main = '<div class="waiting"><span class="spinner"></span>正在读取模块状态…</div>';
  else
    main = group(
      empty(
        nativeUI ? 'warning' : 'info',
        nativeUI ? '未能读取模块状态' : '需要 KernelSU 环境',
        nativeUI ? failed : '请从管理器的模块页面打开 SSQ 热安装。浏览器中可以调整本地外观。'
      ) +
        `<div class="inside">${nativeUI ? btn('refresh', '重新连接', 'sync', 'primary wide') : btn('appearance', '调整外观', 'paint', 'primary wide')}</div>`
    );
  const alert =
    failed && data
      ? `<button class="caution" ${act('refresh')}>读取失败，当前显示上次结果。点此重试</button>`
      : '';
  $('screen').innerHTML = alert + main;
  if (focus && $('search')) {
    $('search').focus({ preventScroll: true });
    $('search').setSelectionRange(pos, pos);
  }
  lenses();
}

function monitorCell(label, value, unit, action, tone = '') {
  return `<button ${act(action)}><small>${esc(label)}</small><b class="${tone}">${esc(value)}<em>${esc(unit)}</em></b></button>`;
}
function overview() {
  const { status: s, meta: m, skip, pending, count, modules, kb, cap } = data;
  const on = s.daemon === '1',
    automatic = s.auto === '1';
  const used = cap ? Math.round((kb * 100) / (1024 * cap)) : 0;
  const sizeText = size(kb).split(' ');
  const health = bootOk(s);
  const locked = data.modules.reduce((n, m) => n + m.items.filter((i) => i.locked).length, 0);
  const waiting = m.pending === '1' || s.rescue_result === 'rescued';
  const entries = pending
    .slice(0, 4)
    .map((id) => queueRow(id))
    .join('');
  return `<div class="caption"><span class="statusDot ${on ? '' : 'off'}"></span>${on ? '守护进程运行中' : '守护进程已停止'}<span class="vsep">·</span>${automatic ? '自动模式' : '手动模式'}</div>
  <article class="surface digest">
    <button class="primaryStat" ${act('modules')}>
      <span class="moduleSign ${on ? '' : 'off'}">${icon('stack', 42)}</span>
      <span><small>已安装模块</small><strong>${modules.length}<em>个</em></strong>
      <span class="usage"><i style="width:${Math.min(100, used)}%"></i></span>
      <small>快照占用 ${cap ? used + '%' : size(kb)}</small></span>
    </button>
    <button class="counter" ${act('queue')}><small>待生效</small><strong>${pending.length}<em>个</em></strong>
    <small class="pendingStatus ${pending.length ? '' : 'clear'}"><i></i>${pending.length ? (automatic && on ? '等待处理' : '等待手动应用') : '当前无待处理项'}</small>
    <small>${skip.length ? '跳过列表 ' + skip.length + ' 项' : '未设跳过项'}</small></button>
  </article>
  <div class="surface stats">
    ${monitorCell('快照总数', count, '份', 'allSnaps')}
    ${monitorCell('存储占用', sizeText[0], sizeText[1], 'showStorage')}
    ${monitorCell('已锁定', locked, '份', 'lockedList')}
    ${monitorCell('跳过列表', skip.length, '项', 'skip')}
    ${monitorCell('服务检查', int(s.verify), '项', 'logs')}
    ${monitorCell('启动保护', bootLabel(s), '', 'rescue', health ? 'good' : 'warn')}
    ${monitorCell('元模块', metaLabel(m), '', 'meta', m.enabled === '1' ? 'good' : '')}
    ${monitorCell('LSPosed', m.lsp_enabled === '1' ? '已安装' : '未检测', '', 'targets')}
  </div>
  ${waiting ? `<button class="caution" ${act('guide')}>${icon('info', 17)}${s.rescue_result === 'rescued' ? '救砖已触发，请重启设备' : '元模块需重启一次，查看说明'}</button>` : ''}
  ${section('热安装', '运行日志', 'logs')}
  ${group(`<div class="controlPad"><div class="actions">${btn('apply', '立即应用', '', 'primary') + btn('reload', '全部重新生效', '', 'white')}</div>
    <div class="micro"><span>${s.last_changed ? '最近变更　' + esc(s.last_changed) : '自动重启 Zygote'}</span>
      <button class="text" ${act('nav', 2)}>${s.last_changed ? '配置' : s.zygote === '1' ? '已开启' : '已关闭'}${icon('chevron', 13)}</button></div></div>`)}
  ${section('待生效模块', '跳过列表', 'skip')}
  ${group(entries ? entries + (pending.length > 4 ? btn('queue', '查看全部 ' + pending.length + ' 项', 'chevron', 'soft wide') : '') : empty('double', '暂无待生效模块', ''))}
  ${section('运行与保护', '环境自检', 'self')}
  ${group(row('', '守护进程', on ? '正在监听安装与卸载' : '前往配置启动服务', 'nav', pill(on ? '运行中' : '已停止', on ? 'mint' : 'plain'), 'blue', 2) + row('', '救砖与恢复', '连续启动失败 ' + int(s.rescue_fail) + ' 次', 'rescue', pill(rescueLabel(s), health ? 'mint' : 'amber')) + row('', '何时需要重启？', '', 'guide'))}`;
}
function queueRow(id, skip = false) {
  return `<div class="row"><div class="desc"><b>${esc(moduleTitle(id))}</b><small>${esc(data.byId.get(id)?.ver ? '当前 ' + version(data.byId.get(id).ver) + ' · ' + id : id)}</small></div>${btn(skip ? 'include' : 'exclude', skip ? '移出' : '跳过', '', 'small ' + (skip ? 'soft' : 'subtle'), id)}</div>`;
}
function queue(skip) {
  sheet(
    skip ? '跳过列表' : '待生效模块',
    () => {
      const list = skip ? data.skip : data.pending;
      return (
        hint(
          skip
            ? '跳过热应用的模块仍可在下次正常开机时生效。移出列表后，自动模式可能会立即处理。'
            : '这里只列出可热应用的候选模块。元模块和跳过项已排除。'
        ) +
        group(
          list.length
            ? list.map((id) => queueRow(id, skip)).join('')
            : empty('double', skip ? '没有跳过的模块' : '当前队列为空')
        ) +
        (skip
          ? btn('addSkip', '添加模块 ID', 'plus', 'soft wide')
          : btn('skip', '查看跳过列表', 'stop', 'soft wide'))
      );
    },
    { live: true }
  );
}

function configuration() {
  const { status: s, meta: m } = data;
  const on = s.daemon === '1',
    auto = s.auto === '1';
  return (
    section('热安装配置', '生效说明', 'guide') +
    group(
      `<div class="subpanel"><div class="spread"><b>运行模式</b><small>${on ? '守护进程运行中' : '守护进程已停止'}</small></div>
    ${segments('runMode', auto ? 'auto' : 'manual', [
      ['auto', '自动模式'],
      ['manual', '手动模式'],
    ])}
    ${hint(auto ? '守护进程运行时，自动处理新安装的模块。跳过项将在下次开机时生效。' : '在监控页点按「立即应用」处理新安装的模块。')}</div>` +
        switchRow('', '守护进程', '监听模块安装和卸载', 'daemon', on) +
        row('', '跳过列表', '排除不适合热应用的模块', 'skip', pill(data.skip.length + ' 项'))
    ) +
    group(
      switchRow(
        '',
        '自动重启 Zygote',
        '安装注入类模块后，可能中断运行中的应用。',
        'zygote',
        s.zygote === '1'
      ) +
        switchRow(
          '',
          '全部重载时重启 Zygote',
          '只影响「全部重新生效」，操作前也可以调整。',
          'zreload',
          prefs.zreload
        )
    ) +
    group(
      row(
        '',
        '热重载元模块',
        m.name || 'meta-overlayfs',
        'meta',
        pill(metaLabel(m), m.enabled === '1' ? 'mint' : 'plain')
      )
    ) +
    group(
      row(
        '',
        'LSPosed 目标应用',
        m.lsp_enabled === '1' ? '已检测到框架 ' + (m.lsp_version || '') : '未检测到框架',
        'targets',
        pill((m.targets || '').split(',').filter(Boolean).length + ' 项')
      )
    ) +
    section('启动保护') +
    group(
      row(
        '',
        '救砖与恢复',
        '连续开机失败 ' + int(s.rescue_fail) + ' 次',
        'rescue',
        pill(rescueLabel(s), bootOk(s) ? 'mint' : 'amber')
      ) + row('', '环境自检', '查看挂载状态和服务检查时间', 'self')
    )
  );
}
function settings() {
  return (
    section('设置') +
    appearance() +
    group(
      row(
        '',
        '前台自动刷新',
        '打开弹窗或执行任务时暂停',
        'interval',
        pill(prefs.refresh === '0' ? '关闭' : prefs.refresh + ' 秒')
      )
    ) +
    (data
      ? section('版本更新') +
        group(
          row(
            'import',
            '检查更新',
            updateLabel(data.update) || '当前版本 ' + version(data.status.version),
            'updates'
          ) +
            switchRow(
              'sync',
              '自动更新官方版本',
              '打开 WebUI 时检查并安装新版',
              'updateAuto',
              data.status.autoupdate === '1',
              'violet'
            )
        ) +
        hint('安装官方更新会替换当前定制界面。') +
        section('诊断') +
        group(
          row('log', '运行与错误日志', '最近 120 行、错误记录和清理', 'logs') +
            row('pulse', '环境自检', '检查运行依赖与挂载环境', 'self', '', 'mint')
        )
      : '') +
    section('帮助') +
    group(
      row('guide', '生效与重启说明', '', 'guide', '', 'amber') +
        row('info', '关于 SSQ 热安装', '', 'about', pill(version(data?.status.version || '2.8.3')))
    ) +
    '<div class="foot">WebUI · KongBai白<br>UI 灵感来自酷安@鱼楠<br>SSQ 热安装 · GPL-3.0-only</div>'
  );
}
function guide() {
  sheet('生效与重启说明', () =>
    [
      [
        'bolt',
        '通常无需重启',
        '普通 system.prop、sepolicy.rule 和可在运行中执行的模块脚本，会在应用后尝试生效。已缓存配置的应用需要重开。',
        'mint',
      ],
      [
        'apps',
        '重开目标应用',
        'LSPosed 的应用级作用域通常要重开相应进程。仅配置你愿意被强停并重开的包名。',
        'blue',
      ],
      [
        'chip',
        '可能需要重启 Zygote',
        'Zygisk 或系统级注入涉及已启动的进程。重启 Zygote 会中断应用界面，部分模块仍要求整机重启。',
        'violet',
      ],
      [
        'stack',
        '分区挂载有条件',
        data?.meta.enabled === '1'
          ? '已启用元模块。可尝试热挂载 system、vendor 等文件。使用旧文件的进程仍可能需要重启。'
          : '当前未确认元模块已启用。含 system、vendor 等分区文件的变更通常需要重启。首次安装元模块后也要重启一次。',
        'amber',
      ],
      [
        'power',
        '需要整机重启',
        '开机早期的 preinit、initrc、内核相关变更、元模块更换及救砖禁用通常需要完整重启。请同时遵循模块作者的说明。',
        'rose',
      ],
    ]
      .map(([ic, t, d, c]) => group(row(ic, t, d, '', '', c)))
      .join('')
  );
}
function metaView() {
  const m = data.meta,
    active = m.enabled === '1',
    present = m.installed === '1';
  return (
    group(
      row(
        'stack',
        m.name || 'meta-overlayfs',
        m.version ? version(m.version) : '热重载元模块',
        '',
        pill(metaLabel(m)),
        'violet'
      )
    ) +
    hint(
      active
        ? '重新挂载会同步已启用模块的分区文件。仍在使用旧文件的应用可能要重开。'
        : present
          ? '已安装。请确认模块已启用并重启设备，以便接管分区挂载。'
          : '内置元模块可让部分 system 和 vendor 文件在运行时挂载。安装后需要重启一次。'
    ) +
    btn(
      active ? 'mount' : 'install',
      active
        ? '重新挂载分区'
        : present
          ? '等待重启'
          : m.bundle === '1'
            ? '安装内置元模块'
            : '未找到内置安装包',
      'stack',
      'primary wide',
      '',
      !active && (present || m.bundle !== '1')
    )
  );
}
function rescueView() {
  const s = data.status;
  return (
    group(
      row('shield', '开机状态', '', '', pill(bootLabel(s)), 'mint') +
        row('pulse', '最近保护结果', '', '', pill(rescueLabel(s))) +
        row('reload', '连续失败', '', '', pill(int(s.rescue_fail) + ' 次'), 'amber')
    ) +
    hint('默认连续 3 次开机未完成时，保护机制将禁用白名单外的模块。实际阈值以本机配置为准。') +
    group(
      row('reload', '恢复救砖禁用的模块', '仅恢复救砖记录内的模块', 'restore') +
        row('sync', '重置失败计数', '', 'resetCount', '', 'violet')
    ) +
    btn('rescueNow', '立即救砖', 'warning', 'dangerAlt wide')
  );
}
function saveCommand(title, cmd, args = [], msg = '设置已保存', pop = false) {
  perform(title, async () => {
    await accepted(cmd, ...args);
    if (pop) closeSheet();
    return msg;
  });
}
function applyBatch() {
  const z = data.status.zygote === '1';
  ask(
    '立即应用',
    '将按当前配置处理待生效项和已标记的卸载项。跳过列表中的安装项不会热应用。' +
      (z ? ' 若涉及注入，系统可能重启 Zygote，请保存工作。' : ''),
    '立即应用',
    () => {
      closeSheet();
      perform('正在应用模块', async () => {
        const result = pairs(await invoke('apply'));
        if (result.rc !== '0') throw new Error('有任务未完成，请查看运行日志');
        return '处理完成，详细结果见运行日志';
      });
    }
  );
}
function reloadAll() {
  ask(
    '全部重新生效',
    '对已启用的模块重新加载配置并执行脚本。正在使用的应用可能被中断。',
    '开始重载',
    () => {
      const restart = $('withZ').checked;
      closeSheet();
      perform('正在准备重载', async () => {
        await accepted('reload-all', ...(restart ? ['zygote'] : []));
        for (let n = 0; n < 300; n++) {
          await wait(900);
          const s = pairs(await invoke('reload-status'));
          if (s.state === 'done') return s.message || '已完成全部重载';
          if (s.state === 'error') throw new Error(s.message || '重载失败，请查看日志');
          progress('重载 ' + int(s.done) + ' / ' + int(s.total) + ' ' + (s.current || ''));
        }
        throw new Error('重载仍未完成，请稍后查看运行日志');
      });
    },
    {
      symbol: 'sync',
      extra: `<label class="agree"><input type="checkbox" id="withZ" ${prefs.zreload ? 'checked' : ''}>同时重启 Zygote，会关闭所有应用界面</label>`,
    }
  );
}
function updateLabel(text) {
  const [state, ...args] = String(text || '').split(' '),
    v = args.join(' ');
  return (
    {
      idle: '',
      checking: '正在检查更新…',
      downloading: '正在下载 ' + version(v),
      available: '发现新版本 ' + version(v),
      latest: '已是最新版本 ' + version(v),
      ok: '已更新至 ' + version(v) + '，请重新打开 WebUI',
      error: '更新失败 · ' + v,
    }[state] || ''
  );
}
function checkVersion(auto) {
  if (updateTimer) return;
  updateStep = 0;
  perform(
    '正在发起检查',
    async () => {
      await accepted(auto ? 'auto-update' : 'check-update');
      data.update = 'checking';
      draw();
      showNotice('正在检查更新');
      updateTimer = setTimeout(pollVersion, 900);
    },
    false
  );
}
async function pollVersion() {
  if (working || loading) {
    updateTimer = setTimeout(pollVersion, 1000);
    return;
  }
  try {
    const msg = await invoke('update-status');
    if (++updateStep > 180 || (msg === 'idle' && updateStep > 10)) throw new Error('更新状态读取超时');
    if (msg !== 'idle') data.update = msg;
    if (page === 3) draw();
    if (/^(checking|downloading|idle)\b/.test(msg)) {
      updateTimer = setTimeout(pollVersion, 1000);
      return;
    }
    updateTimer = null;
    showNotice(updateLabel(msg) || '更新状态未知', msg.startsWith('error'));
    if (msg.startsWith('ok ')) refresh();
  } catch (e) {
    updateTimer = null;
    data.update = 'error ' + e.message;
    showNotice(e.message, true);
    draw();
  }
}
function resetTimer() {
  clearInterval(timerId);
  if (nativeUI && ['5', '15', '30', '60'].includes(prefs.refresh)) {
    timerId = setInterval(
      () => {
        if (
          !document.hidden &&
          !here() &&
          !working &&
          !scrub &&
          !$('tabs').classList.contains('gripping') &&
          !document.querySelector('#screen input:focus, #screen :active')
        )
          refresh();
      },
      Number(prefs.refresh) * 1000
    );
  }
}
function copyText(text) {
  async function copy() {
    try {
      await navigator.clipboard.writeText(text);
    } catch {
      const node = document.createElement('textarea');
      node.value = text;
      node.className = 'copyField';
      (here() ? $('panel') : document.body).append(node);
      node.select();
      const ok = document.execCommand('copy');
      node.remove();
      if (!ok) throw new Error('请长按文本复制');
    }
  }
  copy()
    .then(() => showNotice('已复制'))
    .catch(() => showNotice('请长按文本复制', true));
}
function plainView(title, text) {
  sheet(
    title,
    `<pre>${esc(text || '暂无记录')}</pre>` + btn('copyText', '复制内容', 'copy', 'soft wide'),
    { text }
  );
}
function logsView() {
  const view = here(),
    err = view.tab === 'errors';
  const lines = parts(err ? view.errors : view.log).reverse();
  const html = err
    ? lines
        .map((x) => x.split('|'))
        .filter((x) => x[0] === 'error')
        .reverse()
        .map(([, f, t, n]) =>
          row('warning', f, stamp(t) + '  ·  ' + amount(n), 'errorFile', '', 'rose', f)
        )
        .join('')
    : lines
        .map((line) => {
          const m = line.match(/^\[?((?:\d{4}-)?\d\d-\d\d\s+\d\d:\d\d:\d\d)\]?\s*(.*)$/);
          return `<div class="logline">${m ? '<time>' + esc(m[1]) + '</time>' : ''}<div>${esc(m ? m[2] : line)}</div></div>`;
        })
        .join('');
  return (
    segments('logTab', view.tab, [
      ['log', '运行日志'],
      ['errors', '错误记录'],
    ]) +
    `<div class="logTools">${btn('readLogs', '刷新', 'sync', 'soft small') + (!err ? btn('copyLog', '复制', 'copy', 'soft small', '', !lines.length) : '') + btn('clearLog', '清空', 'trash', 'dangerAlt small', '', !lines.length)}</div>` +
    group(html || empty('log', err ? '暂无错误记录' : '暂无运行日志'), 'logList')
  );
}
function readLogs(open = false) {
  perform(
    '读取日志',
    async () => {
      const log = await invoke('log'),
        errors = await invoke('errors');
      if (open) sheet('运行与错误日志', logsView, { tab: 'log', log, errors });
      else {
        Object.assign(here(), { log, errors });
        renderSheet();
      }
    },
    false
  );
}

function appEvent(a, k) {
  const s = data?.status;
  switch (a) {
    case 'skip':
      queue(true);
      break;
    case 'queue':
      queue(false);
      break;
    case 'exclude':
      saveCommand('加入跳过列表', 'add-skip', [k], '跳过列表 ' + k);
      break;
    case 'include':
      saveCommand('更新跳过列表', 'del-skip', [k], '已移出跳过列表');
      break;
    case 'addSkip':
      ask(
        '添加跳过项',
        '填写模块 ID，加入后将跳过该模块的安装热应用。',
        '加入列表',
        () => {
          const id = $('skipId').value.trim();
          if (!isId(id)) return showNotice('请输入有效的模块 ID', true);
          saveCommand('更新跳过列表', 'add-skip', [id], '已加入跳过列表', true);
        },
        {
          extra:
            '<input type="text" id="skipId" placeholder="模块 ID" autocapitalize="off" spellcheck="false" data-focus>',
        }
      );
      break;
    case 'runMode':
      if ((s.auto === '1') !== (k === 'auto'))
        saveCommand('保存运行模式', 'set-auto', [k === 'auto' ? 1 : 0]);
      break;
    case 'daemon':
      if (s.daemon === '1')
        ask(
          '停止守护进程',
          '新安装的模块将不再自动处理，可在此处重新启动。',
          '停止',
          () => saveCommand('停止守护进程', 'stop', [], '守护进程已停止', true),
          { danger: true }
        );
      else saveCommand('启动守护进程', 'start', [], '守护进程已启动');
      break;
    case 'zygote':
    case 'updateAuto': {
      const z = a === 'zygote',
        cmd = z ? 'set-zygote' : 'set-auto-update';
      if ((z ? s.zygote : s.autoupdate) === '1') saveCommand('保存设置', cmd, [0]);
      else
        ask(
          z ? '自动重启 Zygote' : '自动更新官方版本',
          z
            ? '安装注入类模块后，可能自动关闭并重启所有应用界面。未保存的工作会丢失。'
            : '将立即检查更新，并在每次打开时检查。发现新版会自动安装，官方文件会替换定制界面。',
          '确认开启',
          () => saveCommand('保存设置', cmd, [1], '已开启', true),
          { symbol: 'info' }
        );
      break;
    }
    case 'zreload':
      prefs.zreload = !prefs.zreload;
      savePrefs();
      draw();
      break;
    case 'apply':
      applyBatch();
      break;
    case 'reload':
      reloadAll();
      break;
    case 'guide':
      guide();
      break;
    case 'meta':
      sheet('热重载元模块', metaView, { live: true });
      break;
    case 'mount':
      ask('重新挂载分区', '将同步启用模块的挂载内容，并调用元模块重新挂载。', '重新挂载', () =>
        saveCommand('重新挂载分区', 'meta-remount', [], '分区已重新挂载', true)
      );
      break;
    case 'install':
      ask('安装内置元模块', '首次安装 meta-overlayfs 后需要重启一次，让它接管分区挂载。', '安装', () => {
        closeSheet();
        perform('正在安装元模块', async () => {
          const r = await invoke('meta-install');
          if (r === 'installed_pending') return '安装完成，请重启设备以启用元模块';
          if (r !== 'ok') throw new Error('元模块安装失败，请查看日志');
          return '元模块已就绪';
        });
      });
      break;
    case 'targets':
      ask(
        'LSPosed 目标应用',
        '处理相关模块时会尝试强停并重开这些应用。每行一个包名，也可以用空格或逗号分隔。留空清除。',
        '保存',
        () => {
          const list = unique(
            $('packages')
              .value.split(/[\s,，;；]+/)
              .filter(Boolean)
          );
          if (list.some((x) => !/^[\w.]+$/.test(x)))
            return showNotice('包名仅能包含字母、数字、点和下划线', true);
          saveCommand(
            '保存目标应用',
            'set-lsp-targets',
            [utf64(list.join(','))],
            '已保存 ' + list.length + ' 个目标应用',
            true
          );
        },
        {
          symbol: 'apps',
          extra: `<textarea id="packages" aria-label="目标包名" rows="6" maxlength="12000" placeholder="com.example.app" autocapitalize="off" spellcheck="false">${esc((data.meta.targets || '').split(',').join('\n'))}</textarea>`,
        }
      );
      break;
    case 'rescue':
      sheet('救砖与恢复', rescueView, { live: true });
      break;
    case 'restore':
    case 'resetCount':
    case 'rescueNow': {
      const [title, desc, cmd] = {
        restore: [
          '恢复已禁用模块',
          '仅恢复救砖时记录的模块，请先排除导致启动失败的问题。',
          'rescue-restore',
        ],
        resetCount: ['重置失败计数', '将连续开机失败次数重置为零。', 'rescue-reset'],
        rescueNow: [
          '立即救砖',
          '将禁用白名单之外的所有模块并记录本次禁用。需要重启后生效。',
          'rescue-now',
        ],
      }[a];
      ask(
        title,
        desc,
        '确认执行',
        () =>
          saveCommand(
            '正在处理',
            cmd,
            [],
            a === 'rescueNow' ? '已触发救砖，请重启设备' : '操作已完成',
            true
          ),
        { danger: true, check: a === 'rescueNow' ? '我了解此操作将禁用多个模块' : '' }
      );
      break;
    }
    case 'updates':
      if (data.update.startsWith('available '))
        ask('安装官方更新', updateLabel(data.update) + '。安装会覆盖本地定制界面。', '更新', () => {
          closeSheet();
          checkVersion(true);
        });
      else if (updateTimer) showNotice(updateLabel(data.update) || '正在检查');
      else checkVersion(false);
      break;
    case 'logs':
      readLogs(true);
      break;
    case 'readLogs':
      readLogs();
      break;
    case 'copyLog':
      copyText(here().log);
      break;
    case 'logTab':
      here().tab = k;
      renderSheet();
      $('sheet').scrollTop = 0;
      break;
    case 'errorFile':
      perform(
        '读取错误记录',
        async () => {
          plainView(k, await invoke('error-view', k));
        },
        false
      );
      break;
    case 'clearLog': {
      const view = here(),
        err = view.tab === 'errors';
      ask(
        err ? '清空错误记录' : '清空运行日志',
        '记录删除后无法恢复。',
        '清空',
        () => {
          perform(
            '正在清理',
            async () => {
              await accepted(err ? 'error-clear' : 'clear-log');
              view[view.tab] = '';
              closeSheet();
              return '记录已清空';
            },
            false
          );
        },
        { danger: true }
      );
      break;
    }
    case 'copyText':
      copyText(here().text);
      break;
    case 'copyPath':
      copyText(here().file);
      break;
    case 'self':
      perform(
        '正在自检',
        async () => {
          plainView('环境自检', await invoke('selfcheck'));
        },
        false
      );
      break;
    case 'interval':
      sheet(
        '前台自动刷新',
        () =>
          group(
            ['0', '5', '15', '30', '60']
              .map((v) =>
                row(
                  'clock',
                  v === '0' ? '关闭' : v + ' 秒',
                  '',
                  'setInterval',
                  v === prefs.refresh ? icon('check') : '',
                  'blue',
                  v
                )
              )
              .join('')
          ) + hint('只在前台浏览时定时读取。打开弹窗或执行任务时暂停。')
      );
      break;
    case 'setInterval':
      prefs.refresh = k;
      savePrefs();
      resetTimer();
      closeSheet();
      draw();
      break;
    case 'about':
      sheet(
        '关于 SSQ 热安装',
        `<div class="about">${logo}<h2>SSQ 热安装</h2><small>${esc(version(data?.status.version || '2.8.3'))} · 液态玻璃版</small></div>` +
          group(
            row('box', '原模块作者', '声声柒') +
              row('paint', 'WebUI 设计与实现', 'KongBai白') +
              row('spark', 'UI 灵感', '酷安@鱼楠') +
              row('log', '开源许可', 'GPL-3.0-only · 包内附 LICENSE')
          ) +
          hint(
            '2026 年 12 月 27 日基于 SSQ-HotInstall v2.8.3 重新设计 WebUI。保留原项目的模块脚本和更新渠道。本软件不提供担保。'
          ) +
          hint(
            '折射着色器改编自 AndroidLiquidGlass，原作 © 2025 Kyant，相关部分保留 Apache-2.0 许可。来源与修改说明见 README。'
          ) +
          '<a class="btn soft wide" href="https://github.com/qiqi66013-spec/SSQ-HotInstall" target="_blank" rel="noreferrer noopener">原项目主页</a>'
      );
      break;
  }
}
document.addEventListener('visibilitychange', () => {
  if (!document.hidden && !here()) refresh();
});
applyTheme();
draw();
refresh();
resetTimer();
