# AGENTS.md — инструкции для ИИ-агентов

Этот файл — обязательная точка входа для любых ИИ-агентов (OpenCode, Claude Code, Codex, Cursor,
GitHub Copilot и др.), работающих с репозиторием **«Тропа» (Tropa)**. Прочитайте его до начала
работы. Файл описывает проект, его актуальное состояние, технические инварианты и правила
обновления документации перед публикацией на GitHub.

> Для GitHub Copilot есть краткий указатель `.github/copilot-instructions.md`, который ссылается
> на этот файл.

## 1. О проекте

- **Что это:** «Тропа» (Tropa) — набор стратегий обхода DPI-блокировок и региональных ограничений
  для Windows. Проект вырос из [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)
  1.10.4 (менеджер службы `service.bat`, стратегии `general*.bat`) и
  [bol-van/zapret](https://github.com/bol-van/zapret) (`winws.exe`) и дополняет их слоем
  **AI Region Bypass** — доступом к Google AI-сервисам (Gemini, AI Studio, Google Labs) из России.
- **Это не VPN:** трафик не шифруется целиком, IP не меняется; точечный обход DPI + DNS/hosts-маршрутизация
  AI-доменов через SmartDNS-релеи (TLS остаётся сквозным).
- **Репозиторий:** https://github.com/MRLAIME/Tropa (публичный, ветка `main`).
- **Статус:** alpha; версии публикуются как GitHub **Pre-release**.
- **Платформа:** Windows 10/11 x64, Windows PowerShell 5.1+ (без внешних модулей).
- **Лицензия:** MIT — `LICENSE.txt` (Copyright bol-van, Flowseal; WinDivert — LGPLv3/GPLv2,
  см. `NOTICE.md`). Файл лицензии не редактируется; атрибуция сторонних компонентов — только
  через `NOTICE.md`.

## 2. Текущее состояние (обновлять обязательно!)

> **Правило:** при каждом значимом изменении и **перед любой загрузкой на GitHub** обновите этот
> раздел. Он — краткий снимок «что в проекте сейчас».

- **Версия:** `1.0.4` (`VERSION`), совпадает с тегом `v1.0.4` (без префикса `v`).
- **Последний релиз:** `v1.0.4` — GitHub Pre-release, 2026-12-31 — «фикс автообновления: запуск
  службы `zapret` после установки обновления (без `-Force`, добивание winws, повтор robocopy)».
- **Предыдущий релиз:** `v1.0.3` — GitHub Pre-release, 2026-12-29 — «расширение AI Region Bypass
  (ChatGPT/Claude/Grok/Copilot) и фикс воспроизведения YouTube/YT Music».
- **Дата обновления этого файла:** 2027-01-02.
- **Ключевые возможности сейчас:**
  - визуальный интерфейс «Тропа» (`tropa-gui.bat` + локальный HTTP-сервер `utils/tropa-gui.ps1`
    + веб-интерфейс `utils/gui/*` на PS 5.1, плоская тёмная приборная панель, 11 экранов: панель
    управления, служба, игровой и IPSet-фильтры, автообновление, AI Region Bypass, диагностика,
    замена фейков, тесты, журнал, о программе) — открывается в браузере, не встраивается в
    `service.bat`; строки UI — в `utils/tropa-gui.strings.json` (UTF-8);
  - служба Windows `zapret` (`winws.exe`) + неизменённый менеджер `service.bat` (терминальное
    меню); каноническая стратегия —
    `general (FAKE TLS AUTO ALT PLUS v5).bat`; QUIC-десинхронизация покрывает googlevideo
    (видео YouTube и YT Music воспроизводятся — фикс от 2026-12-29);
  - AI Region Bypass (пункт `13` меню, 5 вариантов: NRPT+DoH и Hosts; покрывает Google AI,
    ChatGPT/OpenAI, Claude/Anthropic, Grok/xAI и Microsoft Copilot);
  - RustDesk: IP-адреса серверов rendezvous/relay в `lists/ipset-exclude.txt` — игровой фильтр
    не десинхронизирует трафик RustDesk (порты 21115–21119);
  - автоматические обновления из GitHub Releases (`utils/tropa-autoupdate.ps1`, задача
    `Tropa Auto-Update`, пункты `6` и `10` меню `service.bat`);
  - игровой фильтр, IPSet-фильтр, пользовательские списки `lists/*-user.txt`.
- **Известные ограничения:** см. раздел «Ограничения и риски» в `README.md` (alpha, зависимость от
  сторонних релеев, браузерный DoH, Antigravity не патчится и т. п.).

## 3. Карта репозитория

| Путь | Назначение |
|---|---|
| `service.bat` | Менеджер службы `zapret` с терминальным меню (без изменений относительно Flowseal 1.10.4, кроме добавленного пункта 13). Пункты: `1` установка службы, `2` удаление, `3` статус, `4` игровой фильтр, `5` IPSet-фильтр, `6` автопроверка обновлений (вкл/выкл), `7` фейки, `8` IPSet-список, `9` hosts, `10` проверка обновлений, `11` диагностика, `12` тесты, `13` AI Region Bypass, `0` выход. `LOCAL_VERSION=1.10.4` — версия унаследованного менеджера Flowseal, **не версия проекта**. |
| `tropa-gui.bat` | Лаунчер визуального интерфейса (в корне): запрашивает UAC, создаёт шаблоны пользовательских списков и запускает `utils/tropa-gui.ps1`. |
| `utils/tropa-gui.ps1` | Локальный HTTP-сервер интерфейса (PS 5.1, ASCII-only, без внешних модулей): статика `utils/gui`, JSON API `/api/*`, проверка `Host`/`Origin`/токена, CSP, idle-timeout 30 мин, остановка по `/api/bye`. Запуск: `tropa-gui.bat`; `TROPA_GUI_PORT` — порт, `TROPA_GUI_NO_BROWSER=1` — без браузера, `TROPA_GUI_ALLOW_NONADMIN=1` — read-only preview без UAC. |
| `utils/gui/` | Фронтенд веб-интерфейса: `index.html` (шаблон с `{{TROPA_TOKEN}}`), `app.css`, `app.js` (ядро: токен, API, роутер, модалки, тосты, журнал), `pages.js` (dashboard, service, game, ipset, autoupdate, ai), `pages-tools.js` (diagnostics, fakes, tests, log, about), `favicon.svg`. LF, UTF-8, без внешних CDN и инлайн-скриптов/стилей. |
| `utils/tropa-gui.strings.json` | Все видимые строки интерфейса (UTF-8, LF): ключи `$script:L.*` (сервер) и `L.section.key` (фронтенд) должны существовать в JSON. |
| `utils/tropa-gui-actions.bat` | Неинтерактивные операции для GUI (ASCII, CRLF): `install_strategy <файл>`, `remove_services`, `ipset_update_ext`, `hosts_update_ext`, `load_user_lists`. `service.bat` не изменяется. |
| `general*.bat` | Стратегии `winws` (каноническая — `general (FAKE TLS AUTO ALT PLUS v5).bat`). |
| `bin/` | Бинарники: `winws.exe`, WinDivert, `cygwin1.dll`, фейковые payload-ы. |
| `lists/` | `list-general.txt`, `list-google.txt`, `ipset-all.txt`, `ipset-all-rematch.txt`, исключения, `*-user.txt` (шаблоны пользовательских списков), `ipset-all.txt.backup`. |
| `utils/tropa-autoupdate.ps1` | Автообновление из GitHub Releases (PS 5.1, ASCII, без внешних модулей). |
| `utils/ai-region-bypass.ps1` | AI Region Bypass + неинтерактивные действия (`-Action status/disable/apply/diagnostics`, `-Quiet`). |
| `utils/game_filter.enabled`, `utils/targets.txt`, `utils/check_updates.enabled` | Пользовательские настройки/флаги (шаблоны в репозитории). |
| `utils/ai-region.state`, `utils/ai-region.hosts.backup`, `utils/test results/` | Локальное состояние (не коммитится). |
| `README.md`, `CHANGELOG.md`, `VERSION` | Документация, история изменений, версия. |
| `AGENTS.md`, `.github/copilot-instructions.md` | Инструкции для ИИ-агентов. |
| `NOTICE.md`, `LICENSE.txt` | Атрибуция и лицензия. |
| `_diff_variants.py`, `_diff_out.txt` | Служебные материалы сравнения стратегий. |

## 4. Технические инварианты

- **PowerShell 5.1** (Windows PowerShell): только встроенные средства, без внешних модулей и без
  конструкций из PS 7.
- **`.ps1` — только ASCII** (все байты < 128), без BOM: консоль Windows может быть в cp866/cp1251.
  Сообщения и комментарии в скриптах — на английском.
- **Переводы строк:** `service.bat` и прочие `.bat` — CRLF; `README.md`, `CHANGELOG.md`, `.ps1`,
  `.json` и `utils/gui/*` — LF. `.gitattributes` в репозитории нет, `core.autocrlf=false` — байты
  сохраняются как есть.
- **`VERSION`** — ровно `X.Y.Z` (или `X.Y.Z-suffix`), без префикса `v`, с переводом строки.
  Значение обязано совпадать с тегом релиза без `v` (`vX.Y.Z` ↔ `X.Y.Z`): это проверяет
  автообновитель при установке zipball.
- **Автообновитель (`utils/tropa-autoupdate.ps1`)** — не ломать:
  - выбор последнего релиза по SemVer (предрелизы участвуют, черновики игнорируются);
  - проверки: SHA-256 архива, `VERSION` внутри архива == тег, наличие ключевых файлов
    (`service.bat`, `VERSION`, `utils\ai-region-bypass.ps1`, `bin\winws.exe`, `lists\list-general.txt`);
  - сохранение пользовательских данных (исключения robocopy): `ai-region.state`,
    `ai-region.hosts.backup`, `game_filter.enabled`, `check_updates.enabled`, `targets.txt`,
    `*-user.txt`, `ipset-all.txt.backup`, `.opencode/`, `test results/`, `*.log`;
    `lists\ipset-all.txt` исключается **по bare-имени** `ipset-all.txt` (не по пути) и только
    в режимах IPSet `any`/`none`;
  - резервные копии: `%ProgramData%\Tropa\backups` (последние 3), состояние `autoupdate.json`,
    лог `autoupdate.log` (ротация 1 МБ); mutex `Global\TropaAutoUpdate`; режим `-DryRun`;
  - откат при любой ошибке с восстановлением службы и AI-обхода;
  - задача `Tropa Auto-Update` (SYSTEM, старт Windows + 2 мин) — действия `install-task`/`remove-task`.
- **`service.bat`:** нумерация пунктов меню `0–12` сохранена для совместимости; `13` — AI Region
  Bypass. Не встраивать в `service.bat` GUI-режим и неинтерактивные команды — интерфейс отдельный
  (`tropa-gui.bat`). При изменении меню `service.bat` обновите таблицу в `README.md` и визуальный
  интерфейс (`utils/tropa-gui.ps1` + `utils/tropa-gui.strings.json`).
- **Визуальный интерфейс (`tropa-gui.bat`, `utils/tropa-gui.ps1`, `utils/gui/*`):**
  - запускается отдельным файлом `tropa-gui.bat` (UAC); `service.bat` остаётся терминальным
    менеджером и не изменяется;
  - неинтерактивные операции выполняет `utils/tropa-gui-actions.bat` (ASCII, CRLF): не
    переименовывать команды `install_strategy`, `remove_services`, `ipset_update_ext`,
    `hosts_update_ext`, `load_user_lists`;
  - `utils/tropa-gui.ps1` — локальный HTTP-сервер (`TcpListener` на `127.0.0.1`, случайный порт)
    и JSON API: `GET /api/strings|bootstrap|state`, `POST /api/action`, `POST /api/hello|ping|bye`.
    Безопасность: проверка заголовка `Host` (`127.0.0.1:<порт>`/`localhost:<порт>`), проверка
    `Origin` на POST, одноразовый токен сессии в `<meta name="tropa-token">` + заголовок
    `X-Tropa-Token` для `/api/*`, CSP без инлайн-скриптов/стилей, `Cache-Control: no-store`;
  - `/api/bye` даёт grace ~5 с и завершает сервер; idle-timeout 30 мин; `TROPA_GUI_PORT` фиксирует
    порт, `TROPA_GUI_NO_BROWSER=1` отключает открытие браузера;
  - скрипт `.ps1` — ASCII-only; вся кириллица и пользовательские сообщения только в
    `utils/tropa-gui.strings.json` (UTF-8, LF) и `utils/gui/*`; после правок проверяйте, что все
    ключи `$script:L.*` и `L.section.key` разрешаются, JSON валиден, а JS проходит `node --check`;
  - мутирующие действия перечислены в `$script:MutationActions`; в read-only preview
    (`TROPA_GUI_ALLOW_NONADMIN=1`) они возвращают HTTP 200 `{ok:false, code:403}` и показываются
    фронтендом как алерт «Нужны права администратора»;
  - фронтенд: CSP запрещает inline `style=` в HTML/JS (CSSOM-свойства допустимы); в `index.html`
    подключены `pages.js` и `pages-tools.js` перед `app.js`; `panel()` в `pages*.js` безопасно
    обрабатывает пустой `bodyHtml`; роутинг — hash (`#/dashboard`, `#/service`, ...), авто-refresh
    state — раз в 20 с (только visible и не busy), ping — раз в 15 с.
- **Документация и релизные заметки — на русском.**

## 5. Что сделать после изменений и ПЕРЕД загрузкой на GitHub

Чек-лист обязателен для любого агента:

1. **`AGENTS.md`** → обновить раздел «Текущее состояние» (версия, дата, релиз, что изменилось).
2. **`CHANGELOG.md`** → добавить запись в `## [Unreleased]` (Added/Changed/Fixed/Removed).
   При выпуске версии — перенести записи в `## [X.Y.Z] — YYYY-MM-DD` и указать статус.
3. **`VERSION`** → при выпуске поднять до `X.Y.Z` (совпадает с будущим тегом `vX.Y.Z`).
4. **`README.md`** → обновить: бейдж версии (строка 4), статус (строка 13), актуальный релиз в
   «Автоматические обновления», «Версионирование», «Структура репозитория», а также описание
   изменённого поведения/меню/файлов.
5. **Проверки:** синтаксис PowerShell (Parser), ASCII-контроль `.ps1`; безопасные прогоны:
   `-Action status`, `-Action check -Quiet`, `-Action install -Force -DryRun`.
6. **Коммит и push:** осмысленный коммит (`feat:`/`fix:`/`docs:`/`chore:`), затем `git push origin main`.
7. **Релиз (если менялась версия):** аннотированный тег `vX.Y.Z`, push тега, GitHub Release через
   API (`prerelease: true` для альфы, notes на русском — что добавлено).

## 6. Публикация релиза

- Тег: `git tag -a vX.Y.Z -m "Tropa X.Y.Z"` → `git push origin vX.Y.Z`.
- Релиз: `POST https://api.github.com/repos/MRLAIME/Tropa/releases`:
  `tag_name=vX.Y.Z`, `name`, `body` (русские notes), `prerelease=true`, `draft=false`.
- Проверка после релиза: релиз новый и `prerelease=true`; `VERSION` в теге == `X.Y.Z`;
  SemVer новой версии выше предыдущей.
- **Токен `GITHUB_PAT`** — только из переменной окружения. Никогда не печатать его, не коммитить,
  не вставлять в URL, файлы и историю команд. Для `git push` — askpass/credential-механизм,
  читающий токен из окружения во время выполнения.

## 7. Запреты

- Не коммитить и не публиковать: `.opencode/`, `utils/ai-region.state`,
  `utils/ai-region.hosts.backup`, `utils/test results/`, `*.log`, `*.zip`, секреты, машинные пути.
- Не удалять и не перезаписывать пользовательские данные/шаблоны без необходимости:
  `lists/*-user.txt`, `utils/game_filter.enabled`, `utils/targets.txt`, `utils/check_updates.enabled`.
- Не редактировать `LICENSE.txt`; `NOTICE.md` — только дополнять.
- Не запускать реальную установку/удаление службы и задачи планировщика без прав администратора и
  явной просьбы пользователя (нужен UAC).
- Не описывать в документации непроверенные факты о сторонних сервисах и релеях.

## 8. Быстрые команды проверки

```powershell
# Синтаксис PowerShell (должно быть без ошибок)
$e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path 'utils\tropa-autoupdate.ps1'), [ref]$null, [ref]$e); $e

# ASCII-контроль .ps1 (должно быть 0)
([System.IO.File]::ReadAllBytes((Resolve-Path 'utils\tropa-autoupdate.ps1').Path) | Where-Object { $_ -gt 127 }).Count

# Проверка GUI: синтаксис, ASCII, JSON строк, CRLF/ASCII .bat, JS, запуск без прав администратора
$e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path 'utils\tropa-gui.ps1'), [ref]$null, [ref]$e); $e
([System.IO.File]::ReadAllBytes((Resolve-Path 'utils\tropa-gui.ps1').Path) | Where-Object { $_ -gt 127 }).Count
(Get-Content 'utils\tropa-gui.strings.json' -Raw -Encoding UTF8) | ConvertFrom-Json | Out-Null
Get-ChildItem 'utils\gui\*.js' | ForEach-Object { node --check $_.FullName; "{0}: {1}" -f $_.Name, $(if ($LASTEXITCODE -eq 0) { 'OK' } else { 'FAIL' }) }
foreach ($f in @('tropa-gui.bat','utils\tropa-gui-actions.bat')) {
  $t = [IO.File]::ReadAllText((Resolve-Path $f).Path); "{0}: LF-only={1} nonascii={2}" -f $f, ([regex]::Matches($t, '(?<!\r)\n').Count), (@([IO.File]::ReadAllBytes((Resolve-Path $f).Path) | Where-Object { $_ -gt 127 }).Count)
}
$env:TROPA_GUI_ALLOW_NONADMIN = '1'; $env:TROPA_GUI_NO_BROWSER = '1'; powershell -NoProfile -ExecutionPolicy Bypass -File utils\tropa-gui.ps1

# Безопасные прогоны (без прав администратора ничего не меняют)
powershell -NoProfile -ExecutionPolicy Bypass -File utils\tropa-autoupdate.ps1 -Action status
powershell -NoProfile -ExecutionPolicy Bypass -File utils\tropa-autoupdate.ps1 -Action check -Quiet
powershell -NoProfile -ExecutionPolicy Bypass -File utils\tropa-autoupdate.ps1 -Action install -Force -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File utils\ai-region-bypass.ps1 -Action status
```
