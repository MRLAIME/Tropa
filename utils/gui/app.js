/* Tropa web UI — core: token, API, boot, router, actions, modals, toasts, log. */
(function () {
  'use strict';

  var TOKEN_META = document.querySelector('meta[name="tropa-token"]');
  var TOKEN = TOKEN_META ? TOKEN_META.getAttribute('content') || '' : '';

  function $(sel, root) { return (root || document).querySelector(sel); }
  function $$(sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }

  var T = {
    L: null,
    boot: null,
    state: null,
    page: 'dashboard',
    busy: null,
    refreshing: false,
    connected: true,
    stopping: false,
    logs: [],
    diag: null,
    diagFilter: 'all',
    selectedStrategy: null,
    aiSelected: null,
    fakeSelected: '',
    gameDraft: null,
    gameDirty: false,
    timers: [],
    lastToastDisconnected: false
  };

  // ---------------------------------------------------------------------
  // Utilities (also exposed to pages via T.U)
  // ---------------------------------------------------------------------

  function esc(value) {
    if (value === null || value === undefined) return '';
    return String(value)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function fmt(template) {
    var args = Array.prototype.slice.call(arguments, 1);
    if (template === null || template === undefined) return '';
    return String(template).replace(/\{(\d+)\}/g, function (m, i) {
      var idx = parseInt(i, 10);
      return idx < args.length && args[idx] !== undefined && args[idx] !== null ? String(args[idx]) : m;
    });
  }

  function icon(name, cls) {
    return '<svg class="icon' + (cls ? ' ' + cls : '') + '" aria-hidden="true"><use href="#' + name + '"></use></svg>';
  }

  function on(root, sel, evt, fn) {
    var el = root.querySelector(sel);
    if (el) el.addEventListener(evt, fn);
  }

  function pillClass(kind) {
    switch (kind) {
      case 'ok': return 'pill-ok';
      case 'warn': return 'pill-warn';
      case 'error': return 'pill-error';
      case 'info': return 'pill-info';
      case 'rec': return 'pill-rec';
      default: return 'pill-muted';
    }
  }

  function pill(kind, text) {
    return '<span class="pill ' + pillClass(kind) + '">' + esc(text) + '</span>';
  }

  function kv(key, valueHtml, opts) {
    opts = opts || {};
    if (opts.col) {
      return '<div class="kv-col"><span class="kv-key">' + esc(key) + '</span><div class="kv-val' + (opts.mono ? ' mono' : '') + '">' + valueHtml + '</div></div>';
    }
    return '<div class="kv-row"><span class="kv-key">' + esc(key) + '</span><div class="kv-val' + (opts.mono ? ' mono' : '') + '">' + valueHtml + '</div></div>';
  }

  function modeLabel(mode) {
    var L = T.L;
    switch (mode) {
      case 'all': return L.game.modeAll;
      case 'tcp': return L.game.modeTcp;
      case 'udp': return L.game.modeUdp;
      default: return L.game.modeDisabled;
    }
  }

  function levelDefaultTitle(level) {
    var L = T.L;
    if (level === 'ok') return L.common.successTitle;
    if (level === 'warn') return L.common.warn;
    if (level === 'error') return L.common.errorTitle;
    return L.common.infoTitle;
  }

  function setText(el, text) {
    if (el) el.textContent = text === null || text === undefined ? '' : String(text);
  }

  var U = {
    token: TOKEN,
    esc: esc,
    fmt: fmt,
    icon: icon,
    on: on,
    pill: pill,
    pillClass: pillClass,
    kv: kv,
    modeLabel: modeLabel,
    levelDefaultTitle: levelDefaultTitle,
    $(sel, root) { return $(sel, root); },
    $$(sel, root) { return $$(sel, root); }
  };
  T.U = U;

  // ---------------------------------------------------------------------
  // API
  // ---------------------------------------------------------------------

  async function api(path, options) {
    options = options || {};
    var method = options.method || 'GET';
    var timeout = options.timeout || 15000;
    var ctrl = new AbortController();
    var timer = setTimeout(function () { ctrl.abort(); }, timeout);
    try {
      var headers = { 'X-Tropa-Token': TOKEN };
      var init = {
        method: method,
        headers: headers,
        cache: 'no-store',
        credentials: 'same-origin',
        signal: ctrl.signal
      };
      if (options.body !== undefined) {
        headers['Content-Type'] = 'application/json';
        init.body = JSON.stringify(options.body);
      }
      var res = await fetch(path, init);
      var text = await res.text();
      var data = null;
      if (text) {
        try { data = JSON.parse(text); } catch (e) { data = null; }
      }
      if (!res.ok) {
        var err = new Error((data && data.message) || ('HTTP ' + res.status));
        err.status = res.status;
        err.data = data;
        throw err;
      }
      return data;
    } catch (e) {
      if (e && e.name === 'AbortError') {
        var te = new Error('timeout');
        te.timeout = true;
        throw te;
      }
      throw e;
    } finally {
      clearTimeout(timer);
    }
  }
  T.api = api;

  // ---------------------------------------------------------------------
  // Toasts
  // ---------------------------------------------------------------------

  var TOAST_ICONS = { ok: 'i-check', warn: 'i-alert', error: 'i-error', info: 'i-info' };

  function toast(level, title, text, ttl) {
    var host = $('#toasts');
    if (!host) return;
    if (!level) level = 'info';
    var el = document.createElement('div');
    el.className = 'toast toast-' + level;
    el.setAttribute('role', level === 'error' ? 'alert' : 'status');

    var glyph = document.createElement('div');
    glyph.className = 'toast-glyph';
    glyph.innerHTML = icon(TOAST_ICONS[level] || 'i-info');
    el.appendChild(glyph);

    var body = document.createElement('div');
    body.className = 'toast-body';
    if (title) {
      var t = document.createElement('div');
      t.className = 'toast-title';
      t.textContent = title;
      body.appendChild(t);
    }
    if (text) {
      var x = document.createElement('div');
      x.className = 'toast-text';
      x.textContent = text;
      body.appendChild(x);
    }
    el.appendChild(body);

    var close = document.createElement('button');
    close.type = 'button';
    close.className = 'toast-close';
    close.setAttribute('aria-label', T.L ? T.L.common.close : 'Close');
    close.innerHTML = icon('i-x');
    close.addEventListener('click', function () { remove(); });
    el.appendChild(close);

    host.appendChild(el);

    var life = ttl || (level === 'error' ? 9000 : level === 'warn' ? 7500 : 5200);
    var timer = setTimeout(remove, life);
    function remove() {
      clearTimeout(timer);
      if (!el.parentNode) return;
      el.classList.add('leaving');
      setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 220);
    }
  }
  T.toast = toast;

  // ---------------------------------------------------------------------
  // Log buffer
  // ---------------------------------------------------------------------

  function pad2(n) { return n < 10 ? '0' + n : String(n); }

  function logTime(d) {
    return pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds());
  }

  function addLog(level, text) {
    if (text === null || text === undefined) return;
    var s = String(text).replace(/\s+$/, '');
    if (!s) return;
    T.logs.push({ t: new Date(), level: level || 'muted', text: s });
    if (T.logs.length > 600) T.logs.splice(0, T.logs.length - 600);
  }
  T.addLog = addLog;

  async function copyText(text) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(text);
        return true;
      }
    } catch (e) { /* fall through */ }
    try {
      var ta = document.createElement('textarea');
      ta.value = text;
      ta.setAttribute('readonly', 'readonly');
      ta.className = 'clip-helper';
      document.body.appendChild(ta);
      ta.select();
      var ok = document.execCommand('copy');
      document.body.removeChild(ta);
      return !!ok;
    } catch (e) {
      return false;
    }
  }
  T.copyText = copyText;

  // ---------------------------------------------------------------------
  // Modals
  // ---------------------------------------------------------------------

  var confirmResolver = null;

  function showConfirm(opts) {
    var dlg = $('#confirmDialog');
    if (!dlg) return Promise.resolve(false);
    if (typeof dlg.showModal !== 'function') {
      return Promise.resolve(window.confirm((opts.title || '') + '\n\n' + (opts.text || '')));
    }
    if (dlg.open) {
      try { dlg.close('cancel'); } catch (e) { /* ignore */ }
    }
    return new Promise(function (resolve) {
      confirmResolver = resolve;
      var tone = opts.tone || 'info';
      var glyph = $('#confirmGlyph');
      glyph.className = 'modal-glyph' + (tone !== 'info' ? ' ' + tone : '');
      glyph.innerHTML = icon(opts.glyph || (tone === 'danger' || tone === 'warn' ? 'i-alert' : 'i-info'));
      setText($('#confirmTitle'), opts.title || '');
      setText($('#confirmText'), opts.text || '');
      var okBtn = $('#confirmOk');
      var cancelBtn = $('#confirmCancel');
      okBtn.textContent = opts.okLabel || T.L.common.confirm;
      cancelBtn.textContent = opts.cancelLabel || T.L.common.cancel;
      okBtn.className = 'btn ' + (tone === 'danger' ? 'btn-danger' : tone === 'warn' ? 'btn-copper' : 'btn-primary');
      cancelBtn.hidden = !opts.showCancel && opts.cancelLabel === null;
      try { dlg.showModal(); } catch (e) { /* ignore */ }
      (opts.focusCancel ? cancelBtn : okBtn).focus();
    });
  }
  T.showConfirm = showConfirm;

  function showOutput(title, text, body) {
    var dlg = $('#outputDialog');
    if (!dlg) return;
    setText($('#outputTitle'), title || T.L.web.outputTitle);
    setText($('#outputText'), text || '');
    var pre = $('#outputPre');
    pre.textContent = body || T.L.web.noOutput;
    pre.scrollTop = 0;
    if (typeof dlg.showModal === 'function') {
      if (!dlg.open) dlg.showModal();
    } else {
      window.alert((title || '') + '\n\n' + (body || T.L.web.noOutput));
    }
  }
  T.showOutput = showOutput;

  // ---------------------------------------------------------------------
  // Busy state, page render, navigation
  // ---------------------------------------------------------------------

  var ROUTES = [
    { section: 'sectionOverview' },
    { id: 'dashboard', key: 'dashboard', icon: 'i-dashboard' },
    { section: 'sectionSettings' },
    { id: 'service', key: 'service', icon: 'i-service' },
    { id: 'game', key: 'game', icon: 'i-game' },
    { id: 'ipset', key: 'ipset', icon: 'i-ipset' },
    { id: 'autoupdate', key: 'autoupdate', icon: 'i-update' },
    { id: 'ai', key: 'ai', icon: 'i-ai' },
    { section: 'sectionTools' },
    { id: 'diagnostics', key: 'diagnostics', icon: 'i-diag' },
    { id: 'fakes', key: 'fakes', icon: 'i-fakes' },
    { id: 'tests', key: 'tests', icon: 'i-tests' },
    { id: 'log', key: 'log', icon: 'i-log' },
    { id: 'about', key: 'about', icon: 'i-about' }
  ];

  function buildNav() {
    var nav = $('#nav');
    if (!nav || !T.L) return;
    var html = '';
    ROUTES.forEach(function (r) {
      if (r.section) {
        html += '<div class="nav-section">' + esc(T.L.nav[r.section]) + '</div>';
      } else {
        html += '<a class="nav-item" href="#/' + r.id + '" data-nav="' + r.id + '">' +
          icon(r.icon) + '<span>' + esc(T.L.nav[r.key]) + '</span></a>';
      }
    });
    nav.innerHTML = html;
  }

  function currentRoute() {
    var h = (location.hash || '').replace(/^#\/?/, '').split('?')[0].toLowerCase();
    if (!h) return 'dashboard';
    var found = ROUTES.some(function (r) { return r.id === h; });
    return found ? h : 'dashboard';
  }

  function updateNavActive() {
    $$('#nav .nav-item').forEach(function (a) {
      var active = a.getAttribute('data-nav') === T.page;
      a.classList.toggle('active', active);
      if (active) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
    });
    var meta = ROUTES.filter(function (r) { return r.id === T.page; })[0];
    if (meta && T.L) {
      setText($('#crumbPage'), T.L.nav[meta.key]);
      document.title = T.L.app.title + ' — ' + T.L.nav[meta.key];
    }
  }

  function closeNav() {
    var app = $('#app');
    if (app) app.classList.remove('nav-open');
    var scrim = $('#scrim');
    if (scrim) scrim.hidden = true;
  }
  T.closeNav = closeNav;

  function renderPage() {
    var root = $('#page');
    var pages = window.TropaPages || {};
    var page = pages[T.page] || pages.dashboard;
    if (!root || !page) return;
    var prevLog = root.querySelector('#logView');
    var logScroll = prevLog ? prevLog.scrollTop : 0;
    if (page.enter) page.enter();
    var html = '';
    try {
      html = page.render();
    } catch (e) {
      html = '<div class="panel"><div class="panel-title">' + esc(T.L.common.errorTitle) + '</div><div class="panel-text">' +
        esc(e && e.message ? e.message : String(e)) + '</div></div>';
      if (window.console && console.error) console.error(e);
    }
    root.innerHTML = html;
    root.style.animation = 'none';
    void root.offsetWidth;
    root.style.animation = '';
    if (page.mount) {
      try { page.mount(root); } catch (e) {
        if (window.console && console.error) console.error(e);
      }
    }
    var newLog = root.querySelector('#logView');
    if (newLog && logScroll) newLog.scrollTop = logScroll;
    updateNavActive();
    updateBusyUi();
  }
  T.renderPage = renderPage;

  function updateBusyUi() {
    var app = $('#app');
    var chip = $('#busyChip');
    var label = $('#busyLabel');
    if (app) app.classList.toggle('is-busy', !!T.busy);
    if (chip) chip.hidden = !T.busy;
    if (label) label.textContent = T.busy ? (T.L && T.L.app.busy ? fmt(T.L.app.busy, T.busy.label) : T.busy.label) : '';
  }

  function navigate(id) {
    closeNav();
    if (currentRoute() === id && T.page === id) {
      renderPage();
      return;
    }
    location.hash = '#/' + id;
  }
  T.navigate = navigate;

  // ---------------------------------------------------------------------
  // State refresh
  // ---------------------------------------------------------------------

  async function refreshState(opts) {
    opts = opts || {};
    if (T.stopping) return false;
    if (T.refreshing) return false;
    if (T.busy && !opts.force) return false;
    T.refreshing = true;
    try {
      var st = await api('/api/state', { timeout: 45000 });
      if (st) T.state = st;
      T.connected = true;
      T.refreshing = false;
      if (!opts.noRender) {
        if (!(T.page === 'game' && T.gameDirty)) renderPage();
      }
      return true;
    } catch (e) {
      T.refreshing = false;
      if (!opts.silent) {
        toast('error', T.L.common.errorTitle, e.timeout ? T.L.web.timeout : T.L.web.disconnected);
      }
      if (!e.timeout) onDisconnected();
      return false;
    }
  }
  T.refreshState = refreshState;

  // ---------------------------------------------------------------------
  // Overlay (boot / stopped / disconnected)
  // ---------------------------------------------------------------------

  function showOverlay(o) {
    o = o || {};
    var boot = $('#boot');
    if (!boot) return;
    boot.hidden = false;
    var spinner = $('#bootSpinner');
    if (spinner) spinner.hidden = !o.spinner;
    setText($('#bootText'), o.title || '');
    var box = $('#bootError');
    if (!box) return;
    box.className = 'boot-error' + (o.tone === 'info' ? ' boot-info' : '');
    box.innerHTML = '';
    var showBox = !!(o.text || (o.buttons && o.buttons.length));
    box.hidden = !showBox;
    if (!showBox) return;
    if (o.text) {
      var tx = document.createElement('div');
      tx.className = 'boot-error-text';
      tx.textContent = o.text;
      box.appendChild(tx);
    }
    if (o.buttons && o.buttons.length) {
      var row = document.createElement('div');
      row.className = 'boot-actions';
      o.buttons.forEach(function (b) {
        var btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'btn ' + (b.primary ? 'btn-primary' : 'btn-secondary');
        btn.textContent = b.label;
        btn.addEventListener('click', b.onClick);
        row.appendChild(btn);
      });
      box.appendChild(row);
    }
  }

  function showBootError(title, text, retryLabel) {
    var buttons = [];
    if (retryLabel) {
      buttons.push({ label: retryLabel, primary: true, onClick: function () { location.reload(); } });
    }
    showOverlay({ title: title, text: text, spinner: false, tone: 'error', buttons: buttons });
  }

  function showStopped() {
    showOverlay({ title: T.L.web.exitDoneTitle, text: T.L.web.exitDoneText, spinner: false, tone: 'info', buttons: [] });
  }

  function onDisconnected() {
    if (T.stopping || !T.connected) return;
    T.connected = false;
    stopTimers();
    addLog('error', T.L.web.disconnected);
    showOverlay({
      title: T.L.common.errorTitle,
      text: T.L.web.disconnected,
      spinner: false,
      tone: 'error',
      buttons: [{ label: T.L.common.refresh, primary: true, onClick: function () { location.reload(); } }]
    });
  }

  // ---------------------------------------------------------------------
  // Action runner
  // ---------------------------------------------------------------------

  var NO_REFRESH_ACTIONS = {
    'diag.run': 1,
    'ai.diag': 1,
    'update.check': 1,
    'update.openLog': 1,
    'update.openFolder': 1,
    'tests.run': 1,
    'tests.openTargets': 1,
    'tests.openResults': 1,
    'about.openFolder': 1,
    'about.openReadme': 1,
    'about.openGithub': 1,
    'about.console': 1
  };

  function appendOutputToLog(res) {
    var parts = [];
    if (res.output && String(res.output).trim()) parts.push(String(res.output).replace(/\s+$/, ''));
    if (res.errorText && String(res.errorText).trim()) parts.push(String(res.errorText).replace(/\s+$/, ''));
    if (parts.length) addLog('muted', parts.join('\n'));
  }

  async function runAction(action, params, opts) {
    opts = opts || {};
    if (T.stopping) return null;
    if (T.busy) {
      toast('info', T.L.common.infoTitle, fmt(T.L.common.wait, T.busy.label));
      return null;
    }
    var label = opts.label || action;
    T.busy = { action: action, label: label };
    addLog('cmd', fmt(T.L.log.taskStarted, label));
    renderPage();

    var res = null;
    try {
      res = await api('/api/action', {
        method: 'POST',
        body: { action: action, params: params || {} },
        timeout: opts.timeout || 315000
      });
    } catch (e) {
      T.busy = null;
      var msg = e.timeout ? T.L.web.timeout : (e.message || T.L.web.disconnected);
      addLog('error', fmt(T.L.log.taskFailed, label, e.timeout ? 'timeout' : 'network'));
      toast('error', T.L.common.errorTitle, msg);
      if (!e.timeout) {
        renderPage();
        onDisconnected();
        return null;
      }
      renderPage();
      return null;
    }
    T.busy = null;

    if (!res || typeof res !== 'object') {
      addLog('error', fmt(T.L.log.taskFailed, label, 'empty'));
      toast('error', T.L.common.errorTitle, T.L.web.serverError ? fmt(T.L.web.serverError, 'empty response') : T.L.common.errorTitle);
      renderPage();
      return null;
    }

    // Admin rights required (read-only preview)
    if (res.code === 403 && res.title === T.L.common.noAdminTitle) {
      addLog('warn', res.message || T.L.common.noAdminText);
      renderPage();
      showConfirm({
        title: res.title || T.L.common.noAdminTitle,
        text: res.message || T.L.common.noAdminText,
        okLabel: T.L.common.close,
        cancelLabel: null,
        tone: 'warn',
        glyph: 'i-shield',
        focusCancel: false
      });
      return res;
    }

    // Log outcome
    if (res.ok) {
      addLog(res.level === 'warn' ? 'warn' : res.level === 'info' ? 'info' : 'ok', fmt(T.L.log.taskDone, label, res.code));
    } else {
      addLog(res.level === 'warn' ? 'warn' : 'error', fmt(T.L.log.taskFailed, label, res.code));
      if (res.message) addLog(res.level === 'warn' ? 'warn' : 'error', res.message);
    }
    appendOutputToLog(res);

    // Diagnostics data
    if (action === 'diag.run' && res.data) {
      T.diag = {
        results: res.data.results || [],
        summary: res.data.summary || res.message || '',
        counts: res.data.counts || {}
      };
      T.diagFilter = 'all';
      (res.data.results || []).forEach(function (item) {
        if (item.status === 'error') addLog('error', '[' + (item.title || '') + '] ' + (item.text || ''));
        else if (item.status === 'warn') addLog('warn', '[' + (item.title || '') + '] ' + (item.text || ''));
      });
    }

    // Toast
    if (!res.silent) {
      var lvl = res.level || (res.ok ? 'ok' : 'error');
      var tt = res.title || levelDefaultTitle(lvl);
      toast(lvl, tt, res.message || '');
    } else if (res.message && !res.output && action !== 'diag.run') {
      var curPage = T.page;
      addLog('muted', res.message);
    }

    // AI diagnostics output window
    if (action === 'ai.diag') {
      var body = '';
      if (res.output && String(res.output).trim()) body = String(res.output).replace(/\s+$/, '');
      else if (res.errorText && String(res.errorText).trim()) body = String(res.errorText).replace(/\s+$/, '');
      showOutput(res.title || T.L.ai.diagDoneTitle, res.message || '', body || T.L.web.noOutput);
    }

    // Extra log lines
    if (action === 'tests.run' && res.ok) {
      addLog('cmd', fmt(T.L.log.startedExternal, T.L.tests.title));
    }

    if (typeof opts.onResult === 'function') {
      try { opts.onResult(res); } catch (e) { /* ignore */ }
    }

    // Refresh or re-render
    if (res.ok && !NO_REFRESH_ACTIONS[action]) {
      await refreshState({ silent: true });
    } else {
      renderPage();
    }
    return res;
  }
  T.runAction = runAction;

  // ---------------------------------------------------------------------
  // Exit flow
  // ---------------------------------------------------------------------

  function stopTimers() {
    T.timers.forEach(function (id) { clearInterval(id); });
    T.timers = [];
  }

  async function requestExit() {
    if (T.stopping) return;
    if (T.busy) {
      toast('info', T.L.common.infoTitle, fmt(T.L.common.wait, T.busy.label));
      return;
    }
    var ok = await showConfirm({
      title: T.L.web.exitConfirmTitle,
      text: T.L.web.exitConfirmText,
      okLabel: T.L.web.exitButton,
      cancelLabel: T.L.common.cancel,
      tone: 'danger',
      glyph: 'i-power',
      focusCancel: true
    });
    if (!ok) return;
    T.stopping = true;
    stopTimers();
    addLog('info', T.L.web.serverStopped);
    try {
      await api('/api/bye', { method: 'POST', body: {}, timeout: 5000 });
    } catch (e) { /* server may already be down */ }
    var app = $('#app');
    if (app) app.hidden = true;
    showStopped();
    try { window.close(); } catch (e) { /* ignore */ }
  }

  // ---------------------------------------------------------------------
  // Chrome
  // ---------------------------------------------------------------------

  function applyChrome() {
    var L = T.L;
    document.documentElement.lang = 'ru';
    document.title = L.app.title;
    setText($('#brandTagline'), L.app.tagline);
    setText($('#versionChip'), fmt(L.app.version, T.boot.version));
    setText($('#localBadgeText'), L.web.localBadge);
    setText($('#localStatus'), L.web.localBadge);

    var admin = $('#adminBadge');
    if (admin) {
      admin.innerHTML = '';
      var dot = document.createElement('span');
      dot.className = 'dot ' + (T.boot.readOnly ? 'dot-warn' : 'dot-ok');
      var txt = document.createElement('span');
      txt.textContent = T.boot.readOnly ? L.web.readOnlyBadge : L.web.adminBadge;
      admin.appendChild(dot);
      admin.appendChild(txt);
      admin.classList.toggle('readonly', !!T.boot.readOnly);
      admin.title = T.boot.readOnly ? L.common.noAdminText : L.app.installPath ? fmt(L.app.installPath, T.boot.root) : '';
    }

    var exitBtn = $('#exitBtn');
    if (exitBtn) { exitBtn.title = L.web.exitButton; exitBtn.setAttribute('aria-label', L.web.exitButton); }
    var refreshBtn = $('#refreshBtn');
    if (refreshBtn) { refreshBtn.title = L.common.refresh; refreshBtn.setAttribute('aria-label', L.common.refresh); }
    var menuBtn = $('#menuBtn');
    if (menuBtn) { menuBtn.title = L.web.menu; menuBtn.setAttribute('aria-label', L.web.menu); }

    // output dialog static labels
    setText($('#outputCopy'), L.log.copy);
    setText($('#outputClose'), L.common.close);

    buildNav();
  }

  // ---------------------------------------------------------------------
  // Timers
  // ---------------------------------------------------------------------

  function startTimers() {
    stopTimers();
    // keep-alive ping
    T.timers.push(setInterval(async function () {
      if (T.stopping || T.busy || T.refreshing) return;
      if (!T.connected) return;
      try {
        await api('/api/ping', { method: 'POST', body: {}, timeout: 12000 });
      } catch (e) {
        if (T.stopping || T.busy) return;
        onDisconnected();
      }
    }, 15000));
    // state polling
    T.timers.push(setInterval(function () {
      if (T.stopping || T.busy || T.refreshing || !T.connected) return;
      if (document.hidden) return;
      refreshState({ silent: true });
    }, 20000));
  }

  // ---------------------------------------------------------------------
  // Boot
  // ---------------------------------------------------------------------

  async function startApp() {
    var L = T.L;
    applyChrome();
    addLog('info', fmt(L.log.sessionStart, T.boot.version, T.boot.root));
    var bootEl = $('#boot');
    if (bootEl) bootEl.hidden = true;
    var app = $('#app');
    if (app) app.hidden = false;

    T.page = currentRoute();
    if (!location.hash) {
      try { history.replaceState(null, '', '#/' + T.page); } catch (e) { /* ignore */ }
    }
    renderPage();

    try {
      await api('/api/hello', { method: 'POST', body: {}, timeout: 10000 });
    } catch (e) { /* ping will handle */ }
    startTimers();
  }

  async function boot() {
    try {
      var results = await Promise.all([
        api('/api/strings', { timeout: 15000 }),
        api('/api/bootstrap', { timeout: 15000 })
      ]);
      T.L = results[0];
      T.boot = results[1];
      setText($('#bootText'), T.L.web.loading);
    } catch (e) {
      var msg0 = e && e.timeout ? 'timeout' : (e && e.message ? e.message : 'error');
      var L0 = T.L;
      if (L0) {
        showBootError(L0.web.startError, L0.web.disconnected, L0.common.refresh);
      } else {
        showBootError('Tropa', 'Local server is unavailable: ' + msg0 + '\nRun tropa-gui.bat again.', '');
      }
      return;
    }
    try {
      var st = await api('/api/state', { timeout: 60000 });
      T.state = st;
      await startApp();
    } catch (e) {
      var msg = e && e.timeout ? T.L.web.timeout : (e && e.message ? e.message : T.L.web.disconnected);
      showBootError(T.L.web.startError, msg + '\n' + T.L.web.disconnected, T.L.common.refresh);
    }
  }

  // ---------------------------------------------------------------------
  // Static bindings
  // ---------------------------------------------------------------------

  function bindStatic() {
    var confirmDlg = $('#confirmDialog');
    if (confirmDlg) {
      confirmDlg.addEventListener('close', function () {
        var val = confirmDlg.returnValue;
        var r = confirmResolver;
        confirmResolver = null;
        if (r) r(val === 'ok');
      });
      confirmDlg.addEventListener('cancel', function (ev) {
        ev.preventDefault();
        confirmDlg.close('cancel');
      });
      confirmDlg.addEventListener('click', function (ev) {
        if (ev.target === confirmDlg) confirmDlg.close('cancel');
      });
      on(confirmDlg, '#confirmOk', 'click', function () { confirmDlg.close('ok'); });
      on(confirmDlg, '#confirmCancel', 'click', function () { confirmDlg.close('cancel'); });
    }

    var outputDlg = $('#outputDialog');
    if (outputDlg) {
      outputDlg.addEventListener('click', function (ev) {
        if (ev.target === outputDlg) outputDlg.close();
      });
      on(outputDlg, '#outputClose', 'click', function () { outputDlg.close(); });
      on(outputDlg, '#outputCopy', 'click', async function () {
        var pre = $('#outputPre');
        var ok = await copyText(pre ? pre.textContent : '');
        if (ok) {
          var btn = $('#outputCopy');
          if (btn) {
            var old = btn.textContent;
            btn.textContent = T.L.common.ok;
            setTimeout(function () { btn.textContent = old; }, 1200);
          }
        }
      });
    }

    on(document, '#exitBtn', 'click', requestExit);
    on(document, '#refreshBtn', 'click', async function () {
      if (T.busy) {
        toast('info', T.L.common.infoTitle, fmt(T.L.common.wait, T.busy.label));
        return;
      }
      var ok = await refreshState({ silent: false, manual: true });
      if (ok) {
        addLog('muted', T.L.log.refreshDone);
        if (T.page === 'log') renderPage();
      }
    });
    on(document, '#menuBtn', 'click', function () {
      var app = $('#app');
      if (!app) return;
      var open = !app.classList.contains('nav-open');
      app.classList.toggle('nav-open', open);
      var scrim = $('#scrim');
      if (scrim) scrim.hidden = !open;
    });
    on(document, '#scrim', 'click', closeNav);
    on(document, '#nav', 'click', function (ev) {
      var link = ev.target.closest ? ev.target.closest('.nav-item') : null;
      if (link) closeNav();
    });
    window.addEventListener('hashchange', function () {
      var next = currentRoute();
      if (next !== T.page) {
        T.page = next;
        if (!(T.page === 'game' && T.gameDirty)) { /* keep draft */ }
        renderPage();
        var main = $('#main');
        if (main) main.focus({ preventScroll: true });
        window.scrollTo({ top: 0, behavior: 'auto' });
      }
    });
    window.addEventListener('beforeunload', function () {
      // Do not stop server on refresh: only explicit exit stops it.
    });
  }

  // Expose for pages
  window.Tropa = T;

  document.addEventListener('DOMContentLoaded', function () {
    bindStatic();
    boot();
  });
})();
