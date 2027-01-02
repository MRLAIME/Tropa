/* Tropa web UI — pages: diagnostics, fakes, tests, log, about. */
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
  function on(root, sel, evt, fn) { gU().on(root, sel, evt, fn); }
  function busy() { return !!gT().busy; }
  function dis(cond) { return cond ? ' disabled' : ''; }

  function head(title, sub, actions) {
    var info = '<div><h1 class="page-title">' + esc(title) + '</h1>' +
      (sub ? '<p class="page-sub">' + esc(sub) + '</p>' : '') + '</div>';
    if (actions) {
      return '<div class="page-head page-head-row">' + info + '<div class="page-actions">' + actions + '</div></div>';
    }
    return '<div class="page-head">' + info + '</div>';
  }

  function panel(headHtml, bodyHtml, cls) {
    return '<section class="panel' + (cls ? ' ' + cls : '') + '">' + (headHtml || '') + (bodyHtml || '') + '</section>';
  }

  function phead(title, sub, actions) {
    return '<div class="panel-head"><div><h2 class="panel-title">' + esc(title) + '</h2>' +
      (sub ? '<p class="panel-sub">' + esc(sub) + '</p>' : '') + '</div>' +
      (actions ? '<div class="panel-actions">' + actions + '</div>' : '') + '</div>';
  }

  // =====================================================================
  // Diagnostics
  // =====================================================================

  var DIAG_ICONS = { ok: 'i-check', warn: 'i-alert', error: 'i-error', info: 'i-info' };

  TP.diagnostics = {
    enter: function () {},
    render: function () {
      var L = gL(), T = gT();
      var b = busy();
      var diag = T.diag;

      var runBtn = '<button type="button" class="btn btn-primary" id="diagRun"' + dis(b) + '>' + icon('i-diag') + esc(L.diag.runButton) + '</button>';

      var resultsPanel;
      if (!diag) {
        resultsPanel = panel('<div class="empty-state">' + esc(L.diag.notRun) + '</div>');
      } else {
        var results = diag.results || [];
        var counts = { ok: 0, warn: 0, error: 0, info: 0 };
        results.forEach(function (it) {
          var k = it.status || 'info';
          if (counts[k] === undefined) counts[k] = 0;
          counts[k]++;
        });
        var problemsCount = (counts.warn || 0) + (counts.error || 0);
        var okCount = (counts.ok || 0) + (counts.info || 0);
        var filter = T.diagFilter || 'all';
        var filtered = results.filter(function (it) {
          if (filter === 'problems') return it.status === 'warn' || it.status === 'error';
          if (filter === 'ok') return it.status === 'ok' || it.status === 'info';
          return true;
        });

        var tabs =
          '<div class="filter-tabs" id="diagTabs" role="tablist">' +
            '<button type="button" class="filter-tab' + (filter === 'all' ? ' active' : '') + '" data-diagfilter="all">' +
              esc(L.web.filterAll) + '<span class="tab-count">' + esc(String(results.length)) + '</span></button>' +
            '<button type="button" class="filter-tab' + (filter === 'problems' ? ' active' : '') + '" data-diagfilter="problems">' +
              esc(L.web.filterProblems) + '<span class="tab-count">' + esc(String(problemsCount)) + '</span></button>' +
            '<button type="button" class="filter-tab' + (filter === 'ok' ? ' active' : '') + '" data-diagfilter="ok">' +
              esc(L.web.filterOk) + '<span class="tab-count">' + esc(String(okCount)) + '</span></button>' +
          '</div>';

        var summaryHtml =
          '<div class="diag-summary">' +
            '<span class="panel-sub">' + esc(diag.summary || '') + '</span>' +
            '<div class="diag-counts">' +
              pill('ok', L.diag.resOk + ' · ' + counts.ok) +
              pill('warn', L.diag.resWarn + ' · ' + counts.warn) +
              pill('error', L.diag.resErr + ' · ' + counts.error) +
              pill('info', L.diag.resInfo + ' · ' + counts.info) +
            '</div>' +
          '</div>' +
          '<div class="btn-row">' + tabs + '</div>';

        var rows = '<div class="diag-list" id="diagList">';
        if (!filtered.length) {
          rows += '<div class="empty-state">' + esc(L.web.noOutput) + '</div>';
        } else {
          filtered.forEach(function (it) {
            var st = it.status || 'info';
            var label = st === 'ok' ? L.diag.resOk : st === 'warn' ? L.diag.resWarn : st === 'error' ? L.diag.resErr : L.diag.resInfo;
            rows += '<div class="diag-row ' + esc(st) + '">' +
              '<div class="diag-glyph">' + icon(DIAG_ICONS[st] || 'i-info') + '</div>' +
              '<div class="diag-row-main">' +
                '<div class="diag-row-title">' + esc(it.title || '') + '<span class="pill ' + gU().pillClass(st) + '">' + esc(label) + '</span></div>' +
                '<div class="diag-row-text">' + esc(it.text || '') + '</div>' +
              '</div>' +
            '</div>';
          });
        }
        rows += '</div>';

        resultsPanel = panel(summaryHtml + rows);
      }

      var fixPanel = panel(
        phead(L.diag.fixTitle) +
        '<div class="panel-text muted">' + esc(L.diag.fixText) + '</div>' +
        '<div class="btn-row" id="diagFixRow">' +
          '<button type="button" class="btn btn-secondary" id="diagTimestamps"' + dis(b) + '>' + icon('i-clock') + esc(L.diag.btnEnableTimestamps) + '</button>' +
          '<button type="button" class="btn btn-copper" id="diagConflicts"' + dis(b) + '>' + icon('i-trash') + esc(L.diag.btnRemoveConflicts) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="diagDiscord"' + dis(b) + '>' + icon('i-trash') + esc(L.diag.btnClearDiscord) + '</button>' +
        '</div>'
      );

      return head(L.diag.title, L.diag.subtitle, runBtn) +
        '<div class="stack">' + resultsPanel + fixPanel + '</div>';
    },
    mount: function (root) {
      var L = gL();

      on(root, '#diagRun', 'click', function () {
        gT().runAction('diag.run', {}, { label: L.diag.title });
      });

      on(root, '#diagTabs', 'click', function (ev) {
        var btn = ev.target.closest ? ev.target.closest('[data-diagfilter]') : null;
        if (!btn) return;
        gT().diagFilter = btn.getAttribute('data-diagfilter');
        gT().renderPage();
      });

      on(root, '#diagTimestamps', 'click', function () {
        gT().runAction('diag.timestamps', {}, { label: L.diag.btnEnableTimestamps });
      });

      on(root, '#diagConflicts', 'click', async function () {
        var ok = await gT().showConfirm({
          title: L.diag.confirmRemoveTitle,
          text: L.diag.confirmRemoveText,
          okLabel: L.diag.btnRemoveConflicts,
          cancelLabel: L.common.cancel,
          tone: 'danger',
          glyph: 'i-trash',
          focusCancel: true
        });
        if (ok) gT().runAction('diag.removeConflicts', {}, { label: L.diag.btnRemoveConflicts });
      });

      on(root, '#diagDiscord', 'click', async function () {
        var ok = await gT().showConfirm({
          title: L.diag.confirmDiscordTitle,
          text: L.diag.confirmDiscordText,
          okLabel: L.diag.btnClearDiscord,
          cancelLabel: L.common.cancel,
          tone: 'danger',
          glyph: 'i-trash',
          focusCancel: true
        });
        if (ok) gT().runAction('diag.clearDiscord', {}, { label: L.diag.btnClearDiscord });
      });
    }
  };

  // =====================================================================
  // Fakes
  // =====================================================================

  TP.fakes = {
    enter: function () {
      var T = gT(), S = gS();
      if (!S || !S.fakes) return;
      var names = (S.fakes.files || []).map(function (f) { return f.name; });
      if (!T.fakeSelected || names.indexOf(T.fakeSelected) < 0) {
        // keep previous selection only if still available
        if (T.fakeSelected && names.indexOf(T.fakeSelected) < 0) T.fakeSelected = '';
      }
    },
    render: function () {
      var L = gL(), S = gS(), T = gT();
      var fk = S.fakes;
      var b = busy();
      var files = fk.files || [];

      var currentPanel = panel(
        phead(L.fakes.currentTitle) +
        '<div class="fake-cards">' +
          '<div class="fake-card">' +
            '<div class="fake-card-head"><span class="fake-label">' + esc(L.fakes.discordLabel) + '</span>' +
              pill(fk.discordExists ? 'ok' : 'muted', fk.discordExists ? L.common.presentF : L.common.absentF) + '</div>' +
            '<div class="fake-name' + (fk.discordExists ? '' : ' missing') + '">' + esc(fk.discord || L.fakes.notFound) + '</div>' +
            '<div class="fake-meta">ACTIVE_DISCORD_UDP.bin</div>' +
          '</div>' +
          '<div class="fake-card">' +
            '<div class="fake-card-head"><span class="fake-label">' + esc(L.fakes.gameLabel) + '</span>' +
              pill(fk.gameExists ? 'ok' : 'muted', fk.gameExists ? L.common.presentF : L.common.absentF) + '</div>' +
            '<div class="fake-name' + (fk.gameExists ? '' : ' missing') + '">' + esc(fk.game || L.fakes.notFound) + '</div>' +
            '<div class="fake-meta">ACTIVE_GAME_UDP.bin</div>' +
          '</div>' +
        '</div>'
      );

      var listHtml;
      if (!files.length) {
        listHtml = '<div class="empty-state">' + esc(L.fakes.noFakes) + '</div>';
      } else {
        listHtml = '<div class="file-list" id="fakeFiles" role="radiogroup" aria-label="' + esc(L.fakes.availableTitle) + '">';
        files.forEach(function (f) {
          var checked = T.fakeSelected === f.name;
          var h = f.hash ? String(f.hash) : '';
          listHtml += '<label class="file-item">' +
            '<input type="radio" name="fakeFile" value="' + esc(f.name) + '"' + (checked ? ' checked' : '') + dis(b) + '>' +
            '<span class="file-row"><span class="file-radio"></span><span class="file-name">' + esc(f.name) + '</span>' +
              '<span class="file-hash" title="' + esc(h) + '">' + esc(h ? h.slice(0, 12) : '') + '</span></span></label>';
        });
        listHtml += '</div>';
      }

      var availablePanel = panel(
        phead(L.fakes.availableTitle, L.fakes.availableHint,
          '<button type="button" class="btn btn-secondary btn-sm" id="fakesRefresh"' + dis(b) + '>' + icon('i-refresh') + esc(L.fakes.refresh) + '</button>') +
        listHtml +
        '<div class="btn-row" id="fakeActions">' +
          '<button type="button" class="btn btn-copper" id="fakeDiscord"' + dis(b || !files.length) + '>' + icon('i-swap') + esc(L.fakes.replaceDiscord) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="fakeGame"' + dis(b || !files.length) + '>' + icon('i-swap') + esc(L.fakes.replaceGame) + '</button>' +
        '</div>' +
        '<div class="panel-note">' + esc(L.fakes.descText) + '</div>'
      );

      return head(L.fakes.title, L.fakes.subtitle) +
        '<div class="stack">' + currentPanel + availablePanel + '</div>';
    },
    mount: function (root) {
      var L = gL();

      on(root, '#fakeFiles', 'change', function (ev) {
        if (ev.target && ev.target.name === 'fakeFile') {
          gT().fakeSelected = ev.target.value;
        }
      });

      on(root, '#fakesRefresh', 'click', function () {
        gT().refreshState({ silent: false, manual: true }).then(function (ok) {
          if (ok) {
            gT().addLog('muted', L.log.refreshDone);
            if (gT().page === 'fakes') gT().renderPage();
          }
        });
      });

      async function doReplace(target) {
        var T = gT();
        var source = T.fakeSelected;
        if (!source) {
          T.toast('info', L.common.infoTitle, L.fakes.selectFake);
          return;
        }
        var ok = await T.showConfirm({
          title: L.fakes.replaceConfirmTitle,
          text: fmt(L.fakes.replaceConfirmText, source + '.bin', target),
          okLabel: target === 'ACTIVE_DISCORD_UDP.bin' ? L.fakes.replaceDiscord : L.fakes.replaceGame,
          cancelLabel: L.common.cancel,
          tone: 'warn',
          glyph: 'i-fakes'
        });
        if (ok) T.runAction('fakes.replace', { target: target, source: source }, {
          label: target === 'ACTIVE_DISCORD_UDP.bin' ? L.fakes.replaceDiscord : L.fakes.replaceGame
        });
      }

      on(root, '#fakeDiscord', 'click', function () { doReplace('ACTIVE_DISCORD_UDP.bin'); });
      on(root, '#fakeGame', 'click', function () { doReplace('ACTIVE_GAME_UDP.bin'); });
    }
  };

  // =====================================================================
  // Tests
  // =====================================================================

  TP.tests = {
    enter: function () {},
    render: function () {
      var L = gL(), b = busy();

      var runBtn = '<button type="button" class="btn btn-primary" id="testsRun"' + dis(b) + '>' + icon('i-play') + esc(L.tests.runButton) + '</button>';

      var mainPanel = panel(
        phead(L.tests.descTitle) +
        '<div class="panel-text">' + esc(L.tests.descText) + '</div>'
      );

      var filesPanel = panel(
        phead(L.tests.targetsTitle, null) +
        '<div class="panel-text muted">' + esc(L.tests.targetsHint) + '</div>' +
        '<div class="btn-row" id="testsFilesRow">' +
          '<button type="button" class="btn btn-secondary" id="testsTargets"' + dis(b) + '>' + icon('i-book') + esc(L.tests.openTargets) + '</button>' +
          '<button type="button" class="btn btn-secondary" id="testsResults"' + dis(b) + '>' + icon('i-folder') + esc(L.tests.openResults) + '</button>' +
        '</div>'
      );

      return head(L.tests.title, L.tests.subtitle, runBtn) +
        '<div class="stack">' + mainPanel + filesPanel + '</div>';
    },
    mount: function (root) {
      var L = gL();
      on(root, '#testsRun', 'click', function () {
        gT().runAction('tests.run', {}, { label: L.tests.title });
      });
      on(root, '#testsTargets', 'click', function () {
        gT().runAction('tests.openTargets', {}, { label: L.tests.openTargets });
      });
      on(root, '#testsResults', 'click', function () {
        gT().runAction('tests.openResults', {}, { label: L.tests.openResults });
      });
    }
  };

  // =====================================================================
  // Log
  // =====================================================================

  TP.log = {
    enter: function () {},
    render: function () {
      var L = gL(), T = gT();
      var b = busy();
      var actions =
        '<div class="log-toolbar">' +
          '<button type="button" class="btn btn-secondary btn-sm" id="logCopy">' + icon('i-copy') + esc(L.log.copy) + '</button>' +
          '<button type="button" class="btn btn-ghost btn-sm" id="logClear">' + icon('i-trash') + esc(L.log.clear) + '</button>' +
        '</div>';
      var body;
      if (!T.logs.length) {
        body = '<div class="empty-state">' + esc(L.log.empty) + '</div>';
      } else {
        body = '<div class="log-view" id="logView" tabindex="0" role="log" aria-label="' + esc(L.log.title) + '">';
        T.logs.forEach(function (e) {
          body += '<div class="log-entry ' + esc(e.level) + '">' +
            '<span class="log-time">' + esc(pad(e.t.getHours()) + ':' + pad(e.t.getMinutes()) + ':' + pad(e.t.getSeconds())) + '</span>' +
            '<span class="log-text">' + esc(e.text) + '</span></div>';
        });
        body += '</div>';
      }
      return head(L.log.title, L.log.subtitle, actions) + '<section class="panel">' + body + '</section>';
    },
    mount: function (root) {
      var L = gL(), T = gT();
      on(root, '#logClear', 'click', function () {
        T.logs = [];
        T.addLog('muted', L.log.cleared);
        T.renderPage();
      });
      on(root, '#logCopy', 'click', async function () {
        if (!T.logs.length) {
          T.toast('info', L.common.infoTitle, L.log.empty);
          return;
        }
        var text = T.logs.map(function (e) {
          return '[' + pad(e.t.getHours()) + ':' + pad(e.t.getMinutes()) + ':' + pad(e.t.getSeconds()) + '] ' + e.text;
        }).join('\n');
        var ok = await T.copyText(text);
        T.toast(ok ? 'info' : 'warn', ok ? L.common.infoTitle : L.common.warn, ok ? L.log.copied : L.log.empty);
      });
    }
  };

  function pad(n) { return n < 10 ? '0' + n : String(n); }

  // =====================================================================
  // About
  // =====================================================================

  TP.about = {
    enter: function () {},
    render: function () {
      var L = gL(), T = gT();
      var b = busy();
      var version = T.boot ? T.boot.version : '';
      var rootDir = T.boot ? T.boot.root : '';

      var body =
        '<div class="about-card">' +
          '<svg class="about-mark" aria-hidden="true"><use href="#brand-mark"></use></svg>' +
          '<div class="about-body">' +
            '<div class="about-title-row"><h2 class="about-name">' + esc(L.app.title) + '</h2>' +
              '<span class="about-version">' + esc(fmt(L.app.version, version)) + '</span></div>' +
            '<div class="about-text">' + esc(fmt(L.about.text, version, rootDir)) + '</div>' +
            '<div class="btn-row about-actions" id="aboutActions">' +
              '<button type="button" class="btn btn-secondary" id="aboutFolder"' + dis(b) + '>' + icon('i-folder') + esc(L.about.openFolder) + '</button>' +
              '<button type="button" class="btn btn-secondary" id="aboutReadme"' + dis(b) + '>' + icon('i-book') + esc(L.about.openReadme) + '</button>' +
              '<button type="button" class="btn btn-secondary" id="aboutGithub"' + dis(b) + '>' + icon('i-repo') + esc(L.about.openGithub) + '</button>' +
              '<button type="button" class="btn btn-copper" id="aboutConsole"' + dis(b) + '>' + icon('i-console') + esc(L.about.console) + '</button>' +
            '</div>' +
            '<div class="about-meta">' +
              '<span>MIT</span>' +
              '<span class="meta-sep" aria-hidden="true">·</span>' +
              '<span>' + esc(T.boot && T.boot.readOnly ? L.web.readOnlyBadge : L.web.adminBadge) + '</span>' +
            '</div>' +
          '</div>' +
        '</div>';

      return head(L.about.title, L.about.subtitle) + panel(body);
    },
    mount: function (root) {
      var L = gL();
      on(root, '#aboutFolder', 'click', function () {
        gT().runAction('about.openFolder', {}, { label: L.about.openFolder });
      });
      on(root, '#aboutReadme', 'click', function () {
        gT().runAction('about.openReadme', {}, { label: L.about.openReadme });
      });
      on(root, '#aboutGithub', 'click', function () {
        gT().runAction('about.openGithub', {}, { label: L.about.openGithub });
      });
      on(root, '#aboutConsole', 'click', function () {
        gT().runAction('about.console', {}, { label: L.about.console });
      });
    }
  };
})();
