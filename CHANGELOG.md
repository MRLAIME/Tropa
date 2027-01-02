# Changelog

Все заметные изменения проекта «Тропа» (Tropa).
Формат основан на Keep a Changelog; версионирование — SemVer с суффиксами предрелизов.

## [Unreleased]

### Added

- **Визуальный интерфейс «Тропа»** — веб-интерфейс в браузере (`tropa-gui.bat`,
  `utils/tropa-gui.ps1`, `utils/gui/*`, `utils/tropa-gui.strings.json`). Лаунчер `tropa-gui.bat`
  запрашивает UAC, а `utils/tropa-gui.ps1` на Windows PowerShell 5.1 без внешних модулей поднимает
  локальный HTTP-сервер на `127.0.0.1` (случайный порт, проверка `Host`/`Origin`, токен сессии,
  жёсткая CSP), отдаёт статику из `utils/gui/` (`index.html`, `app.css`, `app.js`, `pages.js`,
  `pages-tools.js`, `favicon.svg`) и открывает её в браузере. Тёмная адаптивная тема с
  выдвижным меню на узких экранах и 11 экранов: «Панель управления», «Служба zapret», «Игровой
  фильтр», «IPSet-фильтр», «Автообновление», «AI Region Bypass», «Диагностика», «Замена фейков»,
  «Тесты», «Журнал», «О программе». Интерфейс покрывает все пункты меню `service.bat`:
  установку/переустановку стратегии, запуск/остановку/перезапуск и удаление службы, режимы и
  диапазоны игрового фильтра, режимы IPSet и обновление списка, обновление hosts,
  включение/выключение автопроверки и ручную проверку обновлений, применение/отключение вариантов
  AI Region Bypass и диагностику, диагностику окружения с исправлениями (TCP timestamps, удаление
  конфликтующих служб, очистка кэша Discord), замену активных фейков, запуск тестов, журнал
  операций. Кнопка выхода в шапке останавливает сервер, при простое дольше 30 минут он
  завершается сам; `TROPA_GUI_PORT` задаёт порт, `TROPA_GUI_NO_BROWSER=1` отключает автозапуск
  браузера, `TROPA_GUI_ALLOW_NONADMIN=1` включает режим «Только просмотр» без UAC. Видимые строки
  вынесены в `utils/tropa-gui.strings.json` (UTF-8), серверный скрипт остаётся ASCII-only.
  `service.bat` при этом не изменяется и по-прежнему открывает терминальное меню.
- **`utils/tropa-gui-actions.bat`** — неинтерактивные операции для визуального интерфейса:
  `install_strategy <файл>`, `remove_services`, `ipset_update_ext`, `hosts_update_ext`,
  `load_user_lists` (чтобы не менять `service.bat`).
- **`utils/ai-region-bypass.ps1 -Action diagnostics`** — вывод диагностики AI Region Bypass без
  интерактивного меню.

### Changed

- **Интерфейс «Тропы» переработан в плоскую приборную панель** (`utils/gui/app.css`,
  `utils/gui/pages.js`, `utils/gui/pages-tools.js`, `utils/gui/index.html`,
  `utils/tropa-gui.strings.json`). Убраны декоративные градиентные фоны, орбы, контуры, свечения,
  glass-эффект шапки, анимации появления и «маркетинговые» карточки; панель управления показывает
  состояние службы и компонентов компактными строками фактов, списки выбора и журнал — плотными
  строками, статусы — текстом и семантическим цветом. Палитра, типографика и знак «Тропы»
  сохранены; поведение, API и безопасность не менялись.

### Fixed

- **RustDesk: подключение больше не блокируется игровым фильтром** (`lists/ipset-exclude.txt`).
  При игровом фильтре `mode=all` сегменты стратегии PLUS v5 десинхронизируют весь TCP/UDP-трафик
  на портах 1024–65535 до IP из `ipset-all.txt`; IP-адреса серверов RustDesk попадают под
  диапазоны `209.250.224.0/19` (rendezvous `rs-ny.rustdesk.com`) и `51.75.0.0/16` (relay
  `ovh-fr2.rustdesk.com`), из-за чего соединения на портах 21115–21119 получали фейковые пакеты
  (сбросы `10054`, тайм-ауты rendezvous). Оба адреса добавлены в `lists/ipset-exclude.txt` как
  `/32`; при смене IP сервера RustDesk новый адрес следует добавлять в
  `lists/ipset-exclude-user.txt`.

## [1.0.4] — 2026-12-31

Статус: **Pre-release** (альфа). Фикс автообновления: запуск службы `zapret` после установки обновления.

### Fixed

- **Автообновление: запуск службы `zapret` после установки обновления**
  (`utils/tropa-autoupdate.ps1`). Скрипт вызывал `Start-Service -Name 'zapret' -Force`,
  но у `Start-Service` нет параметра `-Force` — если служба работала до обновления,
  установка падала с ошибкой «A parameter cannot be found that matches parameter name
  'Force'» и откатывалась. Лишний `-Force` убран. Кроме того, перед копированием
  файлов принудительно завершаются оставшиеся процессы `winws.exe` (иначе захваченные
  ими `bin\winws.exe`/`cygwin1.dll` роняют robocopy с кодом 11), а основное копирование
  robocopy повторяется до трёх попыток при временной блокировке файлов. Проверено:
  установка обновления при работающей службе завершается успешно (stop → copy → start
  без ошибок).

## [1.0.3] — 2026-12-29

Статус: **Pre-release** (альфа). Расширение AI Region Bypass на другие AI-сервисы и фикс воспроизведения YouTube/YT Music.

### Added

- **Документация для ИИ-агентов:** `AGENTS.md` — описание проекта, текущее состояние,
  технические инварианты и обязательный чек-лист обновления документации перед публикацией на
  GitHub; `.github/copilot-instructions.md` — указатель для GitHub Copilot; ссылка в `README.md`.

### Changed

- **AI Region Bypass покрывает не только Google AI, но и другие сервисы** (`utils/ai-region-bypass.ps1`):
  - ChatGPT / OpenAI — `chatgpt.com`, `auth.openai.com`, `api.openai.com`, `platform.openai.com`,
    `cdn.platform.openai.com`;
  - Claude / Anthropic — `claude.ai`, `claude.com`, `anthropic.com`, `api.anthropic.com`,
    `s-cdn.anthropic.com`;
  - Grok / xAI — `grok.com`, `x.ai`, `api.x.ai`;
  - Microsoft Copilot — `copilot.microsoft.com`.

  Списки доменов всех пяти вариантов расширены (MagicDNS — 67 доменов, Pereval — 53); из меток
  вариантов убран суффикс «(Gemini)». Диагностика (пункт 6) и автопроверка после применения теперь
  контролируют и новые домены. Проверено в браузере: ChatGPT, Claude, Grok и Copilot работают через
  релей; Perplexity, DeepSeek и Mistral доступны и напрямую. Формат файла состояния не изменился,
  поэтому автообновление совместимо.

### Fixed

- **Воспроизведение видео YouTube и YT Music.** Каноническая стратегия
  `general (FAKE TLS AUTO ALT PLUS v5).bat`: в правило QUIC-десинхронизации (UDP/443)
  добавлен `--hostlist list-google.txt`. Раньше это правило покрывало только
  `list-general.txt`, поэтому QUIC-стриминг к `googlevideo.com` не десинхронизировался,
  и TSPU обрывал соединение — видео и YT Music зависали (readyState 0). Теперь
  googlevideo попадает под fake QUIC-пакеты и воспроизведение работает. Проверено
  в браузере: A/B-тест — без фикса 0/3 видео зависают, с фиксом 8/8 играют; YT Music
  воспроизводится. Изменение включено в установленную службу `zapret` (автозапуск).

## [1.0.2] — не выпускалась отдельным тегом

Поддержка AI-сервисов, запланированная для `1.0.2`, вошла в состав `1.0.3` вместе с фиксом
воспроизведения YouTube/YT Music. Проверено в браузере через релей AI Region Bypass:
ChatGPT (OpenAI), Claude (Anthropic), Grok (xAI), Microsoft Copilot; напрямую доступны
Perplexity, DeepSeek, Mistral. Изначально релей покрывал Google Gemini.

## [1.0.1] — 2026-12-22

Статус: **Pre-release** (альфа). Выпуск добавляет автоматические обновления из GitHub.

### Added

- **`utils/tropa-autoupdate.ps1`** — автоматическое обновление Тропы (Windows PowerShell 5.1,
  только встроенные средства, без VPN, токенов и внешних модулей):
  - действия `auto`, `check`, `install`, `status`, `install-task`, `remove-task`;
  - проверка релизов `MRLAIME/Tropa` через GitHub API с учётом предрелизов, сравнение SemVer
    (черновики игнорируются, префикс `v` отбрасывается);
  - скачивание zipball с повторными попытками, проверка SHA-256 и совпадения `VERSION`
    внутри архива с тегом релиза, валидация ключевых файлов;
  - снимок настроек (`settings-<время>.json`), полная резервная копия в
    `%ProgramData%\Tropa\backups` (хранятся последние 3), ротация лога
    `%ProgramData%\Tropa\autoupdate.log` и состояние в `autoupdate.json`;
  - откат из резервной копии при любой ошибке установки с восстановлением службы и AI-обхода;
  - защита от параллельного запуска (mutex `Global\TropaAutoUpdate`), режим `-DryRun`;
  - сохранение режима IPSet-фильтра: в режимах `any`/`none` локальный `lists/ipset-all.txt`
    не заменяется списком из релиза.
- **Задача планировщика `Tropa Auto-Update`** — регистрация/удаление действием `install-task` /
  `remove-task`; запуск при старте Windows с задержкой 2 минуты от имени SYSTEM.
- **Неинтерактивные действия `utils/ai-region-bypass.ps1`** — блок `param` и режимы:
  `-Action status` (печать состояния без админа), `-Action disable` и
  `-Action apply -Key <provider>` (с кодами выхода 0/1/2), `-Quiet`;
  `Invoke-Apply` / `Invoke-Disable` теперь возвращают `$true` / `$false`.

### Changed

- **`service.bat`:**
  - внешняя команда `check_updates` в режиме `soft` теперь только запускает
    `tropa-autoupdate.ps1 -Action check -Quiet` (без установки и без открытия браузера);
  - пункт `10` меню запускает установку обновления в отдельном окне и завершает пакет,
    чтобы обновитель мог заменить `service.bat`;
  - пункт `6` управляет задачей планировщика: статус `enabled` / `enabled (task missing)` /
    `disabled`, включение регистрирует задачу (при неудаче флаг откатывается),
    выключение удаляет задачу;
  - при запуске меню от администратора отсутствующая задача регистрируется автоматически
    (best effort) — существующие установки получают задачу после первого открытия `service.bat`.

## [1.0.0-alpha] — 2026-12-21

Первый публичный альфа-выпуск. Статус: **Alpha / Pre-release**.

### Added

- **AI Region Bypass** — новый пункт `13` в меню `service.bat` и PowerShell-модуль
  `utils/ai-region-bypass.ps1` (Windows PowerShell 5.1, интерфейс на английском для совместимости
  с кодовой страницей консоли):
  - вариант 1 — NRPT + DoH: Pereval (`free.pereval.top`, релей `144.31.159.229`);
  - вариант 2 — NRPT + DoH: MagicDNS (Gemini) (`dns.magicdns.ru`, релей `217.144.190.216`);
  - вариант 3 — Hosts: Pereval relay (`144.31.159.229`);
  - вариант 4 — Hosts: MagicDNS SE (Gemini) (`217.144.190.216`);
  - вариант 5 — Hosts: MagicDNS FI (Gemini) (`109.120.187.249`);
  - вариант 6 — диагностика состояния, резолва, TCP 443 и TLS/HTTP-проб;
  - вариант 7 — откат изменений (hosts-блок, NRPT-правила, DoH-записи);
  - 39 базовых AI-доменов (шлюзы Antigravity, Gemini web, AI Studio, Google Labs);
  - 14 дополнительных session/auth-доменов для MagicDNS-вариантов (всего 53) для устранения
    ошибки `1060` («Gemini пока недоступен в вашем регионе»);
  - автопроверка после применения и автоматический откат при недоступности релея;
  - состояние в `utils/ai-region.state`, резервная копия hosts в `utils/ai-region.hosts.backup`.
- **Служба и менеджер:**
  - `service.bat` — статус AI Region Bypass в меню, обработчик пункта 13, вспомогательная функция
    `:ai_region_switch_status`.
- **Стратегии и списки:**
  - каноническая стратегия `general (FAKE TLS AUTO ALT PLUS v5).bat` (PLUS + UDP 7000–7999 для
    `54.115.192.0/19` с `stun.bin`, `ttl=7`, `repeats=10`, `cutoff=n4`);
  - `general (FAKE TLS AUTO ALT PLUS v3).bat` — PLUS + правила Epic Games + UDP 7000–7999;
  - расширенный `lists/list-general.txt` (Telegram, WhatsApp, 7TV/FFZ/BTTV, Hypixel, Ollama,
    Epic Games и др.);
  - обновлённый `lists/ipset-all.txt` с добавленным `54.115.192.0/19` и резервная копия
    `lists/ipset-all.txt.backup`;
  - новый `lists/ipset-all-rematch.txt`.
- **Документация и оформление:**
  - `README.md`, `CHANGELOG.md`, `NOTICE.md`, `VERSION`, `.gitignore`;
  - сохранён `LICENSE.txt` с авторскими правами bol-van и Flowseal (MIT) и примечанием о WinDivert.
- **Вспомогательные инструменты:** `_diff_variants.py`, `_diff_out.txt`.

### Changed

- `service.bat`: пункт 13 добавлен в раздел `SETTINGS`; приглашение выбора изменено на `(0-13)`;
  нумерация пунктов 0–12 сохранена.
- `utils/game_filter.enabled`: `mode=all`, `tcp=1024-65535`, `udp=1024-65535`.
- `utils/check_updates.enabled`: автопроверка обновлений включена.

### Known limitations

- Это альфа-выпуск: возможны несовместимые изменения до стабильного релиза.
- AI-обход не меняет регион аккаунта Google и не лечит `402`, `Verification Required`, квоты и
  блокировки аккаунта; ошибка `1060` может сохраниться при неподдерживаемом регионе аккаунта.
- Работоспособность зависит от сторонних DoH-провайдеров и SNI-релеев; при их недоступности нужно
  переключиться на другой вариант.
- Клиент Antigravity не патчится: проверка `ineligible` / `license_required` остаётся на стороне
  клиента и требует отдельного патча сообщества.
- Не добавлены автоматические тесты PowerShell-скрипта и CI.
