/* Tropa web UI — pages: dashboard, service, game, ipset, autoupdate, ai. */
(function () {
  'use strict';

  var TP = window.TropaPages = window.TropaPages || {};

  function gT() { return window.Tropa; }
  function gL() { return window.Tropa.L; }
  function gS() { return window.Tropa.state; }
  function gU() { return window.Tropa.U; }

  function esc(v) { return gU().esc(v); }
  function fmt() { return gU().fmt.apply(null, arguments); }
  function icon(n, c) { return gU().icon(n, c); }
  function pill(k, t) { return gU().pill(k, t); }
  function pillFor(kind, text) { return '<span class="pill ' + gU().pillClass(kind) + '">' + esc(text) + '</span>'; }
  function on(root, sel, evt, fn) { gU().on(root, sel, evt, fn); }
  function busy() { return !!gT().busy; }
  function dis(cond) { return cond ? ' disabled' : ''; }

  function head(title, sub) {
    return '<div class="page-head"><h1 class="page-title">' + esc(title) + '</h1>' +
      (sub ? '<p class="page-sub">' + esc(sub) + '</p>' : '') + '</div>';
  }

  function panel(headHtml, bodyHtml, cls) {
    return '<section class="panel' + (cls ? ' ' + cls : '') + '">' + (headHtml || '') + (bodyHtml || '') + '</section>';
  }

  function phead(title, sub, actions) {
    return '<div class="panel-head"><div><h2 class="panel-title">' + esc(title) + '</h2>' +
      (sub ? '<p class="panel-sub">' + esc(sub) + '</p>' : '') + '</div>' +
      (actions ? '<div class="panel-actions">' + actions + '</div>' : '') + '</div>';
  }

  function kv(key, valueHtml, opts) { return gU().kv(key, valueHtml, opts); }

  // =====================================================================
  // Dashboard
  // =====================================================================

  TP.dashboard = {
    enter: function () {},
    render: function () {
      var L = gL(), S = gS(), T = gT();
      var svc = S.service;
      var game = S.game;
      var ip = S.ipset;
      var up = S.autoupdate;
      var ai = S.ai;

      var orbKind = svc.statusKind === 'ok' ? '' : svc.statusKind === 'warn' ? ' warn' : svc.statusKind === 'error' ? ' error' : ' muted';
      var procText = svc.winwsCount > 0 ? (svc.winwsCount + ' · ' + L.common.runningShort) : L.common.notRunningShort;
      var heroButtons = '';
      if (svc.installed) {
        if (svc.status === 'Running') {
          heroButtons += '<button type="button" class="btn btn-secondary" data-hero="restart"' + dis(busy()) + '>' + icon('i-restart') + esc(L.service.restartButton) + '</button>';
          heroButtons += '<button type="button" class="btn btn-secondary" data-hero="stop"' + dis(busy()) + '>' + icon('i-stop') + esc(L.service.stopButton) + '</button>';
        } else {
          heroButtons += '<button type="button" class="btn btn-primary" data-hero="start"' + dis(busy()) + '>' + icon('i-play') + esc(L.service.startButton) + '</button>';
        }
      }
      heroButtons += '<button type="button" class="btn btn-secondary" data-hero="open">' + icon('i-arrow-right') + esc(L.nav.service) + '</button>';

      var versionMetric = esc(up.local);
      if (up.latest && up.latest !== up.local) versionMetric += ' → ' + esc(up.latest);

      var hero =
        '<section class="panel hero">' +
          '<div class="hero-main">' +
            '<div class="hero-status">' +
              '<div class="hero-orb' + orbKind + '">' + icon('i-shield') + '</div>' +
              '<div class="hero-info">' +
                '<div class="hero-eyebrow">' + esc(L.dashboard.serviceTitle) + '</div>' +
                '<div class="hero-state"><span class="hero-state-text">' + esc(svc.installed ? svc.statusLabel : L.common.notInstalled) + '</span></div>' +
                '<div class="hero-strategy">' + esc(L.dashboard.strategyLabel) + ': <strong>' + esc(svc.strategy || L.service.noStrategy) + '</strong></div>' +
              '</div>' +
            '</div>' +
            '<div class="hero-actions">' + heroButtons + '</div>' +
          '</div>' +
          '<div class="hero-side">' +
            '<div class="hero-metric"><div class="hero-metric-label">' + esc(L.dashboard.processLabel) + '</div><div class="hero-metric-value">' + esc(procText) + '</div></div>' +
            '<div class="hero-metric"><div class="hero-metric-label">' + esc(L.service.windivertLabel) + '</div><div class="hero-metric-value">' + esc(svc.winDivertStatusLabel) + '</div></div>' +
            '<div class="hero-metric"><div class="hero-metric-label">' + esc(L.service.startTypeLabel) + '</div><div class="hero-metric-value">' + esc(svc.startTypeLabel) + '</div></div>' +
            '<div class="hero-metric"><div class="hero-metric-label">' + esc(L.dashboard.versionLabel) + '</div><div class="hero-metric-value">' + versionMetric + '</div></div>' +
          '</div>' +
        '</section>';

      var gameKind = game.mode === 'disabled' ? 'muted' : 'ok';
      var gameCard = panel('',
        '<div class="stat-top"><div class="stat-title">' + icon('i-game') + esc(L.dashboard.gameTitle) + '</div>' + pill(gameKind, gU().modeLabel(game.mode)) + '</div>' +
        '<div class="stat-body">' +
          '<div class="stat-line">' + esc(L.dashboard.tcpShort) + ': <strong>' + esc(game.tcp) + '</strong></div>' +
          '<div class="stat-line">' + esc(L.dashboard.udpShort) + ': <strong>' + esc(game.udp) + '</strong></div>' +
        '</div>' +
        '<div class="stat-foot"><span></span><button type="button" class="stat-open" data-goto="game">' + esc(L.dashboard.open) + '</button></div>',
        'stat-card'
      );

      var ipKind = ip.mode === 'loaded' ? 'ok' : 'info';
      var ipLines = ip.exists
        ? (esc(L.dashboard.linesLabel) + ': <strong>' + esc(String(ip.lineCount)) + '</strong>')
        : '<strong>' + esc(L.ipset.noFile) + '</strong>';
      var ipCard = panel('',
        '<div class="stat-top"><div class="stat-title">' + icon('i-ipset') + esc(L.dashboard.ipsetTitle) + '</div>' + pill(ipKind, ip.mode) + '</div>' +
        '<div class="stat-body">' +
          '<div class="stat-line">' + ipLines + '</div>' +
          '<div class="stat-line">' + esc(L.ipset.backupLabel) + ': <strong>' + esc(ip.hasBackup ? (L.common.presentF + (ip.backupTime ? ' · ' + ip.backupTime : '')) : L.common.absentF) + '</strong></div>' +
        '</div>' +
        '<div class="stat-foot"><span></span><button type="button" class="stat-open" data-goto="ipset">' + esc(L.dashboard.open) + '</button></div>',
        'stat-card'
      );

      var updKind = up.flag ? 'ok' : 'muted';
      var taskStr = up.task ? L.dashboard.taskPresent : L.dashboard.taskAbsent;
      var lastStr = up.lastResult || L.autoupdate.noState;
      if (up.lastCheck) lastStr += ' · ' + up.lastCheck;
      var updCard = panel('',
        '<div class="stat-top"><div class="stat-title">' + icon('i-update') + esc(L.dashboard.updTitle) + '</div>' + pill(updKind, up.flag ? L.common.enabledF : L.common.disabledF) + '</div>' +
        '<div class="stat-body">' +
          '<div class="stat-line">' + esc(L.dashboard.versionLabel) + ': <strong>' + esc(up.local) + '</strong></div>' +
          '<div class="stat-line">' + esc(L.dashboard.taskLabel) + ': <strong>' + esc(taskStr) + '</strong></div>' +
          '<div class="stat-line">' + esc(L.dashboard.lastLabel) + ': <strong>' + esc(lastStr) + '</strong></div>' +
        '</div>' +
        '<div class="stat-foot"><span></span><button type="button" class="stat-open" data-goto="autoupdate">' + esc(L.dashboard.open) + '</button></div>',
        'stat-card'
      );

      var aiActive = ai.key && ai.key !== 'disabled';
      var aiCard = panel('',
        '<div class="stat-top"><div class="stat-title">' + icon('i-ai') + esc(L.dashboard.aiTitle) + '</div>' + pill(aiActive ? 'ok' : 'muted', aiActive ? L.ai.activeBadge : L.common.disabledF) + '</div>' +
        '<div class="stat-body">' +
          '<div class="stat-main">' + esc(aiActive ? ai.label : L.common.disabledF) + '</div>' +
          '<div class="stat-line">' + esc(L.dashboard.hostsBlockLabel) + ': <strong>' + esc(ai.hostsBlock ? L.common.present : L.common.absent) + '</strong></div>' +
          '<div class="stat-line">' + esc(L.ai.nrptRules) + ': <strong>' + esc(ai.rules < 0 ? L.ai.unknownCount : String(ai.rules)) + '</strong> · ' +
            esc(L.ai.dohEntries) + ': <strong>' + esc(ai.doh < 0 ? L.ai.unknownCount : String(ai.doh)) + '</strong></div>' +
        '</div>' +
        '<div class="stat-foot"><span></span><button type="button" class="stat-open" data-goto="ai">' + esc(L.dashboard.open) + '</button></div>',
        'stat-card'
      );

      var cards = '<div class="grid grid-2">' + gameCard + ipCard + updCard + aiCard + '</div>';

      var quickButtons = [
        { q: 'install', icon: 'i-download', text: L.dashboard.quickInstall },
        { q: 'diag', icon: 'i-diag', text: L.dashboard.quickDiag },
        { q: 'check', icon: 'i-update', text: L.dashboard.quickCheckUpdates },
        { q: 'tests', icon: 'i-tests', text: L.dashboard.quickTests },
        { q: 'console', icon: 'i-console', text: L.dashboard.quickConsole, copper: true }
      ];
      var qHtml = '<div class="quick-grid" id="quickGrid">';
      quickButtons.forEach(function (b) {
        qHtml += '<button type="button" class="quick-btn' + (b.copper ? ' copper' : '') + '" data-quick="' + b.q + '"' + dis(busy()) + '>' +
          icon(b.icon) + '<span>' + esc(b.text) + '</span></button>';
      });
      qHtml += '</div>';
      var quickPanel = panel(phead(L.dashboard.quickTitle, L.dashboard.quickSubtitle) + qHtml);

      var infoPanel = panel(
        phead(L.dashboard.infoTitle) +
        '<div class="panel-text">' + esc(L.dashboard.infoText) + '</div>'
      );

      return head(L.dashboard.title, L.dashboard.subtitle) +
        '<div class="stack">' + hero + cards + quickPanel + infoPanel + '</div>';
    },
    mount: function (root) {
      var L = gL();

      on(root, '#quickGrid', 'click', function (ev) {
        var btn = ev.target.closest ? ev.target.closest('[data-quick]') : null;
        if (!btn || btn.disabled) return;
        var T = gT();
        var q = btn.getAttribute('data-quick');
        if (q === 'install') T.navigate('service');
        else if (q === 'diag') {
          T.navigate('diagnostics');
          T.runAction('diag.run', {}, { label: L.diag.title });
        } else if (q === 'check') {
          T.runAction('update.check', {}, { label: L.web.taskUpdateCheck });
        } else if (q === 'tests') {
          T.runAction('tests.run', {}, { label: L.tests.title });
        } else if (q === 'console') {
          T.runAction('about.console', {}, { label: L.app.consoleButton });
        }
      });

      gU().$$('[data-goto]', root).forEach(function (b) {
        b.addEventListener('click', function () {
          gT().navigate(b.getAttribute('data-goto'));
        });
      });

      gU().$$('[data-hero]', root).forEach(function (b) {
        b.addEventListener('click', function () {
          var T = gT();
          var act = b.getAttribute('data-hero');
          if (act === 'open') { T.navigate('service'); return; }
          if (act === 'start') T.runAction('service.start', {}, { label: L.service.starting });
          else if (act === 'stop') T.runAction('service.stop', {}, { label: L.service.stopping });
          else if (act === 'restart') T.runAction('service.restart', {}, { label: L.service.restarting });
        });
      });
    }
  };

  // =====================================================================
  // Service
  // =====================================================================

  TP.service = {
    enter: function () {
      var T = gT(), S = gS();
      if (!S || !S.strategies) return;
      var names = S.strategies.map(function (s) { return s.name; });
      if (!T.selectedStrategy || names.indexOf(T.selectedStrategy) < 0) {
        T.selectedStrategy = S.preselectedStrategy || (names.length ? names[0] : '');
      }
    },
    render: function () {
      var L = gL(), S = gS(), T = gT();
      var svc = S.service;
      var b = busy();

      var actions = '';
      actions += '<button type="button" class="btn btn-primary" id="svcStart"' + dis(b || !svc.installed || svc.status === 'Running' || svc.status === 'StartPending') + '>' + icon('i-play') + esc(L.service.startButton) + '</button>';
      actions += '<button type="button" class="btn btn-secondary" id="svcStop"' + dis(b || !svc.installed || svc.status !== 'Running') + '>' + icon('i-stop') + esc(L.service.stopButton) + '</button>';
      actions += '<button type="button" class="btn btn-secondary" id="svcRestart"' + dis(b || !svc.installed) + '>' + icon('i-restart') + esc(L.service.restartButton) + '</button>';
      actions += '<button type="button" class="btn btn-danger" id="svcRemove"' + dis(b || (!svc.installed && !svc.winDivertInstalled)) + '>' + icon('i-trash') + esc(L.service.removeButton) + '</button>';
      actions += '<button type="button" class="btn btn-ghost" id="svcRefresh"' + dis(b) + '>' + icon('i-refresh') + esc(L.service.refreshButton) + '</button>';

      var cmdBlock = '';
      if (svc.imagePath) {
        cmdBlock =
          '<details class="cmd-details">' +
            '<summary class="cmd-summary">' + esc(L.service.imagePathLabel) + '</summary>' +
            '<pre class="cmd-pre">' + esc(svc.imagePath) + '</pre>' +
          '</details>';
      }

      var statusBody =
        '<div class="kv">' +
          kv(L.service.serviceLabel, pillFor(svc.statusKind, svc.installed ? svc.statusLabel : L.common.notInstalled)) +
          kv(L.service.windivertLabel, svc.winDivertInstalled ? pillFor(svc.winDivertStatusKind, svc.winDivertStatusLabel) : pill('muted', L.common.notInstalled)) +
          kv(L.service.processLabel, esc(svc.winwsCount > 0 ? (svc.winwsCount + ' · ' + L.common.runningShort) : L.common.notRunningShort)) +
          kv(L.service.strategyLabel, esc(svc.strategy || L.service.noStrategy)) +
          kv(L.service.startTypeLabel, esc(svc.startTypeLabel)) +
        '</div>' +
        '<div class="btn-row" id="svcButtons">' + actions + '</div>' +
        cmdBlock;

      var statusPanel = panel(phead(L.service.statusTitle) + statusBody);

      var listHtml = '';
      if (!S.strategies || !S.strategies.length) {
        listHtml = '<div class="empty-state">' + esc(L.service.noStrategy) + '</div>';
      } else {
        listHtml = '<div class="select-list" id="strategyList" role="radiogroup" aria-label="' + esc(L.service.listLabel) + '">';
        S.strategies.forEach(function (st) {
          var checked = T.selectedStrategy === st.name;
          listHtml += '<label class="select-item">' +
            '<input type="radio" name="strategy" value="' + esc(st.name) + '"' + (checked ? ' checked' : '') + dis(b) + '>' +
            '<span class="select-card"><span class="select-radio"></span><span class="select-main">' +
              '<span class="select-name">' + esc(st.name) + (st.recommended ? ' <span class="pill pill-rec">' + esc(L.service.recommended) + '</span>' : '') + '</span>' +
              '<span class="select-desc">' + esc(st.description) + '</span>' +
            '</span></span></label>';
        });
        listHtml += '</div>';
      }

      var installBody =
        '<div class="field-label">' + esc(L.service.listLabel) + '</div>' +
        listHtml +
        '<div class="btn-row" id="installRow">' +
          '<button type="button" class="btn btn-primary" id="svcInstall"' + dis(b || !S.strategies || !S.strategies.length || !T.selectedStrategy) + '>' + icon('i-save') + esc(L.service.installButton) + '</button>' +
        '</div>' +
        '<div class="panel-note">' + esc(L.service.note) + '</div>';

      var installPanel = panel(phead(L.service.installTitle, L.service.installText) + installBody);

      return head(L.service.title, L.service.subtitle) +
        '<div class="stack">' + statusPanel + installPanel + '</div>';
    },
    mount: function (root) {
      var L = gL();

      // Keep the preselected strategy card visible inside the scrollable list.
      var list = root.querySelector('#strategyList');
      var checked = list ? list.querySelector('input[name="strategy"]:checked') : null;
      if (list && checked) {
        var card = checked.closest ? checked.closest('.select-item') : null;
        if (card) {
          var lr = list.getBoundingClientRect();
          var cr = card.getBoundingClientRect();
          if (cr.top < lr.top || cr.bottom > lr.bottom) {
            var desired = lr.top + Math.max(0, (list.clientHeight - cr.height) / 2);
            list.scrollTop += cr.top - desired;
          }
        }
      }

      on(root, '#strategyList', 'change', function (ev) {
        if (ev.target && ev.target.name === 'strategy') {
          gT().selectedStrategy = ev.target.value;
          var btn = root.querySelector('#svcInstall');
          if (btn) btn.disabled = busy() || !gT().selectedStrategy;
        }
      });

      on(root, '#svcStart', 'click', function () { gT().runAction('service.start', {}, { label: L.service.starting }); });
      on(root, '#svcStop', 'click', function () { gT().runAction('service.stop', {}, { label: L.service.stopping }); });
      on(root, '#svcRestart', 'click', function () { gT().runAction('service.restart', {}, { label: L.service.restarting }); });
      on(root, '#svcRefresh', 'click', function () {
        gT().refreshState({ silent: false, manual: true }).then(function (ok) {
          if (ok && gT().page === 'service') gT().renderPage();
        });
      });
      on(root, '#svcRemove', 'click', async function () {
        var ok = await gT().showConfirm({
          title: L.service.removeConfirmTitle,
          text: L.service.removeConfirmText,
          okLabel: L.service.removeButton,
          cancelLabel: L.common.cancel,
          tone: 'danger',
          glyph: 'i-trash',
          focusCancel: true
        });
        if (ok) gT().runAction('service.remove', {}, { label: L.service.removing });
      });
      on(root, '#svcInstall', 'click', async function () {
        var T = gT();
        var name = T.selectedStrategy;
        if (!name) {
          T.toast('info', L.common.infoTitle, L.service.noSelection);
          return;
        }
        var ok = await T.showConfirm({
          title: L.service.installConfirmTitle,
          text: fmt(L.service.installConfirmText, name),
          okLabel: L.service.installButton,
          cancelLabel: L.common.cancel,
          tone: 'warn',
          glyph: 'i-service'
        });
        if (ok) T.runAction('service.install', { strategy: name }, { label: fmt(L.service.installRunning, name) });
      });
    }
  };

  // =====================================================================
  // Game filter
  // =====================================================================

  TP.game = {
    enter: function () {
      var T = gT(), S = gS();
      if (!S || !S.game) return;
      if (!T.gameDirty || !T.gameDraft) {
        T.gameDraft = { mode: S.game.mode, tcp: S.game.tcp, udp: S.game.udp };
      }
    },
    render: function () {
      var L = gL(), S = gS(), T = gT(), U = gU();
      var draft = T.gameDraft || S.game;
      var saved = S.game;
      var b = busy();
      var modes = [
        { v: 'disabled', t: L.game.modeDisabled },
        { v: 'all', t: L.game.modeAll },
        { v: 'tcp', t: L.game.modeTcp },
        { v: 'udp', t: L.game.modeUdp }
      ];
      var seg = '<div class="segmented" id="gameModes" role="radiogroup" aria-label="' + esc(L.game.modeLabel) + '">';
      modes.forEach(function (m) {
        seg += '<label class="seg-item">' +
          '<input type="radio" name="gameMode" value="' + m.v + '"' + (draft.mode === m.v ? ' checked' : '') + dis(b) + '>' +
          '<span class="seg-card"><span class="seg-card-title">' + esc(m.t) + '</span></span></label>';
      });
      seg += '</div>';

      var form =
        '<div class="field"><span class="field-label">' + esc(L.game.modeLabel) + '</span>' + seg + '</div>' +
        '<div class="form-grid">' +
          '<label class="field"><span class="field-label">' + esc(L.game.tcpLabel) + '</span>' +
            '<input type="text" class="input" id="gameTcp" value="' + esc(draft.tcp) + '" spellcheck="false" autocomplete="off"' + dis(b) + '></label>' +
          '<label class="field"><span class="field-label">' + esc(L.game.udpLabel) + '</span>' +
            '<input type="text" class="input" id="gameUdp" value="' + esc(draft.udp) + '" spellcheck="false" autocomplete="off"' + dis(b) + '></label>' +
        '</div>' +
        '<div class="field-hint">' + esc(L.game.rangeHint) + '</div>' +
        '<div class="btn-row">' +
          '<button type="button" class="btn btn-primary" id="gameSave"' + dis(b) + '>' + icon('i-save') + esc(L.game.save) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="gameReset"' + dis(b) + '>' + icon('i-restart') + esc(L.game.reset) + '</button>' +
        '</div>';

      var settingsPanel = panel(phead(L.game.settingsTitle) + form);

      var currentPanel = panel(
        phead(L.game.currentTitle) +
        '<div class="kv">' +
          kv(L.game.modeLabel, pill(saved.mode === 'disabled' ? 'muted' : 'ok', U.modeLabel(saved.mode))) +
          kv(L.game.tcpLabel, esc(saved.tcp), { mono: true }) +
          kv(L.game.udpLabel, esc(saved.udp), { mono: true }) +
        '</div>'
      );

      var descPanel = panel(
        phead(L.game.descTitle) +
        '<div class="panel-text">' + esc(L.game.descText) + '</div>' +
        '<div class="panel-note">' + esc(L.game.note) + '</div>'
      );

      return head(L.game.title, L.game.subtitle) +
        '<div class="stack">' + settingsPanel + '<div class="grid grid-2">' + currentPanel + descPanel + '</div></div>';
    },
    mount: function (root) {
      var L = gL(), T = gT();
      on(root, '#gameModes', 'change', function (ev) {
        if (ev.target && ev.target.name === 'gameMode') {
          if (!T.gameDraft) T.gameDraft = { mode: ev.target.value, tcp: T.state.game.tcp, udp: T.state.game.udp };
          T.gameDraft.mode = ev.target.value;
          T.gameDirty = true;
        }
      });
      on(root, '#gameTcp', 'input', function (ev) {
        if (!T.gameDraft) return;
        T.gameDraft.tcp = ev.target.value;
        T.gameDirty = true;
        ev.target.classList.remove('is-invalid');
      });
      on(root, '#gameUdp', 'input', function (ev) {
        if (!T.gameDraft) return;
        T.gameDraft.udp = ev.target.value;
        T.gameDirty = true;
        ev.target.classList.remove('is-invalid');
      });
      on(root, '#gameReset', 'click', function () {
        if (!T.gameDraft) return;
        T.gameDraft.tcp = '1024-65535';
        T.gameDraft.udp = '1024-65535';
        T.gameDirty = true;
        var a = root.querySelector('#gameTcp');
        var u = root.querySelector('#gameUdp');
        if (a) { a.value = '1024-65535'; a.classList.remove('is-invalid'); }
        if (u) { u.value = '1024-65535'; u.classList.remove('is-invalid'); }
      });
      on(root, '#gameSave', 'click', function () {
        var draft = T.gameDraft;
        if (!draft) return;
        T.runAction('game.save', { mode: draft.mode, tcp: String(draft.tcp).trim(), udp: String(draft.udp).trim() }, {
          label: L.game.save,
          onResult: function (res) {
            if (res && res.ok && res.data && res.data.game) {
              T.gameDraft = { mode: res.data.game.mode, tcp: res.data.game.tcp, udp: res.data.game.udp };
              T.gameDirty = false;
            }
          }
        });
      });
    }
  };

  // =====================================================================
  // IPSet filter
  // =====================================================================

  TP.ipset = {
    enter: function () {},
    render: function () {
      var L = gL(), S = gS();
      var ip = S.ipset;
      var b = busy();
      var modeLabels = { loaded: 'loaded', none: 'none', any: 'any' };

      var currentPanel = panel(
        phead(L.ipset.currentTitle) +
        '<div class="kv">' +
          kv(L.ipset.modeLabel, pill(ip.mode === 'loaded' ? 'ok' : 'info', ip.mode)) +
          kv(L.ipset.linesLabel, esc(String(ip.lineCount))) +
          kv(L.ipset.backupLabel, ip.hasBackup ? esc(L.common.presentF + ' · ' + (ip.backupTime || '')) : esc(L.common.absentF)) +
          kv(L.ipset.modifiedLabel, esc(ip.exists ? (ip.modified || '—') : L.ipset.noFile)) +
        '</div>'
      );

      var cards = '';
      ['loaded', 'none', 'any'].forEach(function (m) {
        var active = ip.mode === m;
        var desc = m === 'loaded' ? L.ipset.descLoaded : m === 'none' ? L.ipset.descNone : L.ipset.descAny;
        var btnHtml;
        if (active) {
          btnHtml = '';
        } else {
          var noBackup = (m === 'loaded' && !ip.hasBackup);
          btnHtml = '<button type="button" class="btn btn-secondary btn-sm" data-ipset="' + m + '"' + dis(b || noBackup) + '>' + icon('i-swap') + esc(fmt(L.ipset.switchTo, m)) + '</button>';
        }
        cards += '<div class="mode-card' + (active ? ' active' : '') + '">' +
          '<div class="mode-card-head"><span class="mode-name">' + esc(modeLabels[m]) + '</span>' + (active ? pill('ok', L.ai.activeBadge) : '') + '</div>' +
          '<div class="mode-desc">' + esc(desc) + '</div>' +
          btnHtml +
        '</div>';
      });

      var switchPanel = panel(
        phead(L.ipset.switchTitle) +
        '<div class="mode-grid" id="ipsetModes">' + cards + '</div>' +
        ((!ip.hasBackup && ip.mode !== 'loaded') ? '<div class="panel-note">' + esc(L.ipset.switchNoBackup) + '</div>' : '')
      );

      var updatePanel = panel(
        phead(L.ipset.updateTitle) +
        '<div class="panel-text">' + esc(L.ipset.updateText) + '</div>' +
        '<div class="btn-row" id="ipsetUpdateRow"><button type="button" class="btn btn-primary" id="ipsetUpdate"' + dis(b) + '>' + icon('i-download') + esc(L.ipset.updateButton) + '</button></div>'
      );

      var descPanel = panel(
        phead(L.ipset.descTitle) +
        '<div class="panel-text muted">' + esc(L.ipset.descLoaded) + '\n' + esc(L.ipset.descNone) + '\n' + esc(L.ipset.descAny) + '</div>'
      );

      return head(L.ipset.title, L.ipset.subtitle) +
        '<div class="stack">' +
          '<div class="grid grid-2">' + currentPanel + descPanel + '</div>' +
          switchPanel + updatePanel +
        '</div>';
    },
    mount: function (root) {
      var L = gL(), T = gT();
      on(root, '#ipsetModes', 'click', async function (ev) {
        var btn = ev.target.closest ? ev.target.closest('[data-ipset]') : null;
        if (!btn || btn.disabled) return;
        var target = btn.getAttribute('data-ipset');
        var cur = T.state.ipset.mode;
        if (target === cur) return;
        var ok = await T.showConfirm({
          title: L.ipset.switchConfirmTitle,
          text: fmt(L.ipset.switchConfirmText, cur, target),
          okLabel: fmt(L.ipset.switchTo, target),
          cancelLabel: L.common.cancel,
          tone: 'warn',
          glyph: 'i-swap'
        });
        if (ok) T.runAction('ipset.switch', { target: target }, { label: fmt(L.ipset.switchTo, target) });
      });
      on(root, '#ipsetUpdate', 'click', function () {
        gT().runAction('ipset.update', {}, { label: L.ipset.updateRunning });
      });
    }
  };

  // =====================================================================
  // Auto-update
  // =====================================================================

  TP.autoupdate = {
    enter: function () {},
    render: function () {
      var L = gL(), S = gS();
      var up = S.autoupdate;
      var b = busy();
      var last = up.lastResult || L.autoupdate.noState;
      if (up.lastCheck) last += ' · ' + up.lastCheck;
      var localStr = up.local + (up.latest && up.latest !== up.local ? ' → ' + up.latest : '');

      var toggleBtn = up.flag
        ? '<button type="button" class="btn btn-danger" id="updDisable"' + dis(b) + '>' + icon('i-stop') + esc(L.autoupdate.disableButton) + '</button>'
        : '<button type="button" class="btn btn-primary" id="updEnable"' + dis(b) + '>' + icon('i-check') + esc(L.autoupdate.enableButton) + '</button>';

      var statusPanel = panel(
        phead(L.autoupdate.statusTitle) +
        '<div class="kv">' +
          kv(L.autoupdate.flagLabel, up.flag ? pill('ok', L.common.enabledF) : pill('muted', L.common.disabledF)) +
          kv(L.autoupdate.taskLabel, up.task ? pill('ok', L.common.presentF) : pill('muted', L.common.absentF)) +
          kv(L.autoupdate.localLabel, esc(localStr), { mono: true }) +
          kv(L.autoupdate.lastLabel, esc(last)) +
          kv(L.autoupdate.backupLabel, esc(up.backup || L.common.absentF), { mono: !!up.backup }) +
        '</div>' +
        '<div class="btn-row" id="updToggleRow">' + toggleBtn + '</div>'
      );

      var manualBody =
        '<div class="btn-row" id="updManualRow">' +
          '<button type="button" class="btn btn-primary" id="updCheck"' + dis(b) + '>' + icon('i-update') + esc(L.autoupdate.checkButton) + '</button>' +
          '<button type="button" class="btn btn-copper" id="updInstall"' + dis(b) + '>' + icon('i-download') + esc(L.autoupdate.installButton) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="updLog"' + dis(b) + '>' + icon('i-log') + esc(L.autoupdate.logButton) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="updFolder"' + dis(b) + '>' + icon('i-folder') + esc(L.autoupdate.folderButton) + '</button>' +
        '</div>' +
        '<div class="panel-note">' + esc(L.autoupdate.installNote) + '</div>';
      var manualPanel = panel(phead(L.autoupdate.manualTitle) + manualBody);

      var descPanel = panel(
        phead(L.autoupdate.descTitle) +
        '<div class="panel-text">' + esc(L.autoupdate.descText) + '</div>'
      );

      return head(L.autoupdate.title, L.autoupdate.subtitle) +
        '<div class="stack">' + statusPanel + manualPanel + descPanel + '</div>';
    },
    mount: function (root) {
      var L = gL();
      on(root, '#updEnable', 'click', function () {
        gT().runAction('update.enable', {}, { label: L.autoupdate.enableButton });
      });
      on(root, '#updDisable', 'click', function () {
        gT().runAction('update.disable', {}, { label: L.autoupdate.disableButton });
      });
      on(root, '#updCheck', 'click', function () {
        gT().runAction('update.check', {}, { label: L.web.taskUpdateCheck });
      });
      on(root, '#updInstall', 'click', async function () {
        var ok = await gT().showConfirm({
          title: L.autoupdate.installConfirmTitle,
          text: L.autoupdate.installConfirmText,
          okLabel: L.autoupdate.installButton,
          cancelLabel: L.common.cancel,
          tone: 'warn',
          glyph: 'i-download'
        });
        if (ok) gT().runAction('update.install', {}, { label: L.web.taskUpdateInstall });
      });
      on(root, '#updLog', 'click', function () {
        gT().runAction('update.openLog', {}, { label: L.autoupdate.logButton });
      });
      on(root, '#updFolder', 'click', function () {
        gT().runAction('update.openFolder', {}, { label: L.autoupdate.folderButton });
      });
    }
  };

  // =====================================================================
  // AI Region Bypass
  // =====================================================================

  TP.ai = {
    enter: function () {
      var T = gT(), S = gS();
      if (!S || !S.ai) return;
      var keys = (S.ai.variants || []).map(function (v) { return v.key; });
      if (T.aiSelected === null || T.aiSelected === undefined || (T.aiSelected && keys.indexOf(T.aiSelected) < 0)) {
        T.aiSelected = (S.ai.key && S.ai.key !== 'disabled' && keys.indexOf(S.ai.key) >= 0) ? S.ai.key : '';
      }
    },
    render: function () {
      var L = gL(), S = gS(), T = gT();
      var ai = S.ai;
      var b = busy();
      var active = ai.key && ai.key !== 'disabled';
      var rulesText = ai.rules < 0 ? L.ai.unknownCount : String(ai.rules);
      var dohText = ai.doh < 0 ? L.ai.unknownCount : String(ai.doh);

      var currentPanel = panel(
        phead(L.ai.currentTitle) +
        '<div class="kv">' +
          kv(L.ai.activeVariant, active ? pill('ok', ai.label) : pill('muted', L.common.disabledF)) +
          kv(L.ai.hostsBlock, ai.hostsBlock ? pill('ok', L.common.presentF) : pill('muted', L.common.absentF)) +
          kv(L.ai.nrptRules, esc(rulesText)) +
          kv(L.ai.dohEntries, esc(dohText)) +
        '</div>'
      );

      var listHtml = '<div class="select-list ai-list" id="aiVariants" role="radiogroup" aria-label="' + esc(L.ai.variantsTitle) + '">';
      (ai.variants || []).forEach(function (v) {
        var checked = T.aiSelected === v.key;
        var isActive = active && ai.key === v.key;
        var badges = '';
        if (isActive) badges += '<span class="pill pill-ok">' + esc(L.ai.activeBadge) + '</span>';
        listHtml += '<label class="select-item ai-card">' +
          '<input type="radio" name="aiVariant" value="' + esc(v.key) + '"' + (checked ? ' checked' : '') + dis(b) + '>' +
          '<span class="select-card"><span class="select-radio"></span><span class="select-main">' +
            '<span class="select-name">' + esc(v.label) + (badges ? ' <span class="ai-badges">' + badges + '</span>' : '') + '</span>' +
            '<span class="select-desc">' + esc(v.details) + '</span>' +
          '</span></span></label>';
      });
      listHtml += '</div>';

      var selVariant = (ai.variants || []).filter(function (v) { return v.key === T.aiSelected; })[0];
      var selectedLabel = T.aiSelected ? fmt(L.ai.selectedLabel, selVariant ? selVariant.label : T.aiSelected) : L.ai.selectedNone;
      var applyDisabled = b || !T.aiSelected;

      var variantsBody =
        listHtml +
        '<div class="btn-row">' +
          '<button type="button" class="btn btn-primary" id="aiApply"' + dis(applyDisabled) + '>' + icon('i-check') + esc(L.ai.applyButton) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="aiDisable"' + dis(b || !active) + '>' + icon('i-stop') + esc(L.ai.disableButton) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="aiDiag"' + dis(b) + '>' + icon('i-diag') + esc(L.ai.diagButton) + '</button>' +
          '<span class="ai-selected-line" id="aiSelectedLine">' + esc(selectedLabel) + '</span>' +
        '</div>';

      var variantsPanel = panel(phead(L.ai.variantsTitle, L.ai.variantsHint) + variantsBody);
      var notesPanel = panel('<h2 class="panel-title">' + esc(L.ai.notesTitle) + '</h2><div class="panel-text" id="aiNotes">' + esc(L.ai.notesText) + '</div>');

      return head(L.ai.title, L.ai.subtitle) +
        '<div class="stack">' +
          currentPanel +
          variantsPanel +
          '<div class="panel">' + phead(L.ai.descTitle) + '<div class="panel-text">' + esc(L.ai.descText) + '</div></div>' +
          notesPanel +
        '</div>';
    },
    mount: function (root) {
      var L = gL();

      function syncSelection() {
        var T = gT();
        var ai = T.state && T.state.ai ? T.state.ai : { variants: [] };
        var sel = T.aiSelected;
        var label = L.ai.selectedNone;
        if (sel) {
          var found = (ai.variants || []).filter(function (v) { return v.key === sel; })[0];
          label = fmt(L.ai.selectedLabel, found ? found.label : sel);
        }
        var line = root.querySelector('#aiSelectedLine');
        if (line) line.textContent = label;
        var apply = root.querySelector('#aiApply');
        if (apply) apply.disabled = busy() || !sel;
      }

      on(root, '#aiVariants', 'change', function (ev) {
        if (ev.target && ev.target.name === 'aiVariant') {
          gT().aiSelected = ev.target.value;
          syncSelection();
        }
      });
      on(root, '#aiApply', 'click', async function () {
        var T = gT();
        if (!T.aiSelected) {
          T.toast('info', L.common.infoTitle, L.ai.selectVariant);
          return;
        }
        var variants = T.state.ai.variants || [];
        var found = variants.filter(function (v) { return v.key === T.aiSelected; })[0];
        var name = found ? found.label : T.aiSelected;
        var ok = await T.showConfirm({
          title: L.ai.applyConfirmTitle,
          text: fmt(L.ai.applyConfirmText, name),
          okLabel: L.ai.applyButton,
          cancelLabel: L.common.cancel,
          tone: 'warn',
          glyph: 'i-ai'
        });
        if (ok) T.runAction('ai.apply', { key: T.aiSelected }, { label: L.ai.applying });
      });
      on(root, '#aiDisable', 'click', async function () {
        var ok = await gT().showConfirm({
          title: L.ai.disableConfirmTitle,
          text: L.ai.disableConfirmText,
          okLabel: L.ai.disableButton,
          cancelLabel: L.common.cancel,
          tone: 'danger',
          glyph: 'i-stop',
          focusCancel: true
        });
        if (ok) gT().runAction('ai.disable', {}, {
          label: L.ai.disabling,
          onResult: function (res) { if (res && res.ok) gT().aiSelected = ''; }
        });
      });
      on(root, '#aiDiag', 'click', function () {
        gT().runAction('ai.diag', {}, { label: L.web.taskAiDiag });
      });
    }
  };
})();
