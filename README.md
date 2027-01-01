# Тропа (Tropa)

[![Status: Alpha](https://img.shields.io/badge/status-alpha-orange.svg)](#статус-проекта)
[![Version](https://img.shields.io/badge/version-1.0.4-blue.svg)](CHANGELOG.md)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D6.svg)](#требования)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE.txt)

**Тропа** — набор стратегий обхода DPI-блокировок и региональных ограничений для Windows.
Проект вырос из [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) 1.10.4
и дополняет классический `winws` слоем доступа к AI-сервисам (Google Gemini/AI Studio, ChatGPT,
Claude, Grok, Microsoft Copilot) из России.

> **Статус проекта:** `1.0.4` — ранняя альфа-версия (GitHub Pre-release). Основные сценарии проверены на Windows 11
> (сборка 26200) и Windows PowerShell 5.1, но интерфейс, имена файлов, пункты меню и формат состояния
> могут меняться до стабильного релиза. Используйте с осторожностью и держите резервные копии.

> **Это не VPN.** Тропа не шифрует весь трафик и не меняет ваш IP. Она точечно обходит DPI-фильтрацию
> (zapret/winws) и направляет только AI-домены (Google, OpenAI, Anthropic, xAI, Copilot) через
> SmartDNS-релеи (TLS остаётся сквозным).

> **ИИ-агентам:** перед изменениями и публикацией на GitHub прочитайте [AGENTS.md](AGENTS.md) —
> описание проекта, актуальное состояние и обязательный чек-лист обновления документации.

---

## Содержание

- [Возможности](#возможности)
- [Быстрый старт](#быстрый-старт)
- [Менеджер службы `service.bat`](#менеджер-службы-servicebat)
  - [Визуальный интерфейс](#визуальный-интерфейс)
- [Автоматические обновления](#автоматические-обновления)
- [AI Region Bypass](#ai-region-bypass)
- [Стратегии zapret](#стратегии-zapret)
- [Структура репозитория](#структура-репозитория)
- [Требования](#требования)
- [Ограничения и риски](#ограничения-и-риски)
- [Версионирование](#версионирование)
- [Лицензия и благодарности](#лицензия-и-благодарности)

---

## Возможности

### 1. DPI-обход на базе zapret / winws

- **Визуальный интерфейс «Тропа»** (`tropa-gui.bat` + `utils/tropa-gui.ps1`, WinForms на
  PowerShell 5.1): отдельное графическое приложение с тёмной темой, 11 экранов и всеми пунктами
  меню; классическое терминальное меню остаётся в неизменённом `service.bat`.
- **Служба Windows `zapret`** с менеджером `service.bat`: установка/удаление, выбор стратегии,
  диагностика, автообновление списков, игровой фильтр, IPSet-фильтр.
- **Каноническая стратегия:** `general (FAKE TLS AUTO ALT PLUS v5).bat` — расширенный набор
  сегментов `winws` для TCP/QUIC, Discord, YouTube/Google (QUIC-десинхронизация покрывает
  googlevideo — воспроизведение видео YouTube и YT Music), игрового UDP и диапазона 7000–7999.
- **Пользовательские списки:** расширенный `lists/list-general.txt` (Telegram, WhatsApp, 7TV/FFZ/BTTV,
  Hypixel, Ollama, Epic Games), обновлённый `lists/ipset-all.txt`, отдельный `lists/ipset-all-rematch.txt`.
- **Гибкий игровой фильтр:** текущая конфигурация `utils/game_filter.enabled` — `mode=all`,
  TCP/UDP `1024-65535` (значения попадают в командную строку службы при её установке).
  IP-адреса серверов RustDesk (rendezvous и relay) исключены из игрового фильтра через
  `lists/ipset-exclude.txt`, поэтому удалённый доступ RustDesk не десинхронизируется.

### 2. AI Region Bypass (новое в 1.0.0-alpha)

- Пункт **`13. AI Region Bypass`** в меню `service.bat`.
- **5 взаимоисключающих вариантов** маршрутизации AI-доменов (Google AI, ChatGPT, Claude, Grok,
  Microsoft Copilot):

  | № | Вариант | Тип | Релей |
  |---|---|---|---|
  | 1 | NRPT + DoH: Pereval | динамический DNS | `144.31.159.229` (DE) |
  | 2 | NRPT + DoH: MagicDNS | динамический DNS | `217.144.190.216` (DE) |
  | 3 | Hosts: Pereval relay | статический hosts | `144.31.159.229` (DE) |
  | 4 | Hosts: MagicDNS SE | статический hosts | `217.144.190.216` (DE) |
  | 5 | Hosts: MagicDNS FI | статический hosts | `109.120.187.249` (FI) |

- **Домены маршрутизируются по сервисам** (проверены: заблокированы напрямую, работают через релей):
  - **Google AI (39)** — шлюзы Antigravity `cloudcode-pa` / `daily-cloudcode-pa` /
    `generativelanguage` / `aicode`, Gemini web, AI Studio, Labs;
  - **ChatGPT / OpenAI (5)** — `chatgpt.com`, `auth.openai.com`, `api.openai.com`,
    `platform.openai.com`, `cdn.platform.openai.com`;
  - **Claude / Anthropic (5)** — `claude.ai`, `claude.com`, `anthropic.com`, `api.anthropic.com`,
    `s-cdn.anthropic.com`;
  - **Grok / xAI (3)** — `grok.com`, `x.ai`, `api.x.ai`;
  - **Copilot (1)** — `copilot.microsoft.com`.
- **+14 Google session/auth-доменов только для MagicDNS-вариантов**: `accounts.google.com`,
  `oauth2.googleapis.com`, `www.googleapis.com` и др. — чтобы Google не привязывал сессию Gemini
  к российскому IP (ошибка `1060`).
- **Итого доменов:** MagicDNS-варианты — **67** (53 Google + 14 других сервисов), Pereval-варианты —
  **53** (39 Google + 14 других сервисов).
- **Работают и без обхода (напрямую, проверено в браузере):** Perplexity, DeepSeek, Mistral, Qwen,
  Kimi, Poe, HuggingChat, Character.AI, You.com, Cohere, а также `x.com`, `openai.com`,
  `oaistatic.com`, `oaiusercontent.com`. Meta AI релей не перенаправляет (не поддерживается).
- **Диагностика** (пункт 6): показывает состояние, резолв ключевых доменов, доступность релеев и
  результат TLS/HTTP-проверки.
- **Безопасный откат** (пункт 7): удаляет только созданные Тропой NRPT-правила (по комментарию
  `zapret-ai-region`), DoH-записи и/или hosts-блок с маркерами.
- **Автопроверка после применения:** если резолв не ведёт на релей или релей недоступен по TCP 443,
  изменения автоматически откатываются.
- **Защита входа:** логин-хосты никогда не подменяются в Pereval-вариантах; в MagicDNS-вариантах они
  идут через тот же релей, что и Gemini, а не напрямую с российского IP.
- **Совместимость с zapret:** релейные IP и AI-домены отсутствуют в hostlist/ipset стратегии PLUS v5,
  поэтому `winws` не перехватывает их трафик. Не добавляйте эти домены в hostlist zapret при
  включённом AI-обходе.

### 3. Оформление проекта

- `VERSION` — `1.0.4`; теги `v1.0.0-alpha`, `v1.0.1`, `v1.0.3` и `v1.0.4` — предрелизы на GitHub.
- `CHANGELOG.md`, `NOTICE.md`, `LICENSE.txt` (MIT, с сохранением авторских прав bol-van и Flowseal).
- `.gitignore` исключает локальные артефакты (`utils/ai-region.state`, резервную копию `hosts`,
  `.opencode/`, результаты тестов).

---

## Быстрый старт

1. Скачайте репозиторий (Code → Download ZIP) и распакуйте в Папку без кириллицы в пути (желательно).
2. Запустите **`tropa-gui.bat`** (скрипт сам запросит UAC) — откроется визуальный интерфейс
   «Тропа». Классическое терминальное меню открывается отдельно через **`service.bat`** (или
   кнопкой «Открыть консольное меню» в интерфейсе).
3. На экране **«Служба zapret»** выберите стратегию
   **`general (FAKE TLS AUTO ALT PLUS v5).bat`** и нажмите «Установить службу»
   (в текстовом меню — **`1. Install Service`**).
4. Проверьте статус на **«Панели управления»** или **«Служба zapret»**: служба `zapret` должна быть
   в состоянии **«Работает»** (`Running`) (в текстовом меню — **`3. Check Status`**).
5. Для Gemini/ChatGPT/Claude/Grok откройте **«AI Region Bypass»** и примените один из вариантов
   (в текстовом меню — пункт **`13`**):
   - начните с **`NRPT + DoH: MagicDNS`** или **`NRPT + DoH: Pereval`**;
   - если браузер игнорирует NRPT из-за собственного Secure DNS (DoH) — используйте
     **`Hosts: MagicDNS SE`** (рекомендуется для Gemini web) или другой Hosts-вариант;
   - после смены варианта полностью закройте и заново откройте браузер и Antigravity/CLI.
6. Проверьте результат на экране **«AI Region Bypass»** кнопкой **«Диагностика»**
   (в текстовом меню — **`13` → `6. Diagnostics`**).

> После первого применения Hosts-варианта исходный файл `hosts` сохраняется в
> `utils/ai-region.hosts.backup` (в репозиторий не входит).

---

## Менеджер службы `service.bat`

`service.bat` — классический менеджер службы `zapret` с терминальным меню (пункты 0–13). Он
остаётся без изменений и работает как раньше; визуальный интерфейс вынесен в отдельный
`tropa-gui.bat`. Пункты меню:

| Пункт | Назначение |
|---|---|
| 1 | Установить службу `zapret` с выбранной стратегией |
| 2 | Удалить службы |
| 3 | Проверить статус |
| 4 | Игровой фильтр (вкл/выкл, диапазоны TCP/UDP) |
| 5 | IPSet-фильтр |
| 6 | Автопроверка обновлений |
| 7 | Заменить активные фейки |
| 8 | Обновить IPSet-список |
| 9 | Обновить hosts (вручную) |
| 10 | Проверить обновления |
| 11 | Диагностика |
| 12 | Запустить тесты (`utils/test zapret.ps1`) |
| **13** | **AI Region Bypass (новое)** |
| 0 | Выход |

Пункт 13 добавлен в раздел `SETTINGS`; нумерация 0–12 сохранена для совместимости.

### Визуальный интерфейс

`tropa-gui.bat` — отдельный лаунчер (запрашивает права администратора через UAC) для
`utils/tropa-gui.ps1` — WinForms-приложения на Windows PowerShell 5.1 (без внешних модулей).
`service.bat` при этом не изменяется и по-прежнему открывает терминальное меню. Неинтерактивные
операции (установка стратегии, удаление служб, обновление IPSet и hosts) выполняет
`utils/tropa-gui-actions.bat`.

- **Экраны:** «Панель управления», «Служба zapret», «Игровой фильтр», «IPSet-фильтр»,
  «Автообновление», «AI Region Bypass», «Диагностика», «Замена фейков», «Тесты», «Журнал»,
  «О программе».
- **Что доступно:**
  - служба `zapret`: статус, выбор стратегии и установка/переустановка, запуск, остановка,
    перезапуск, удаление служб;
  - игровой фильтр: режимы `disabled`/`all`/`tcp`/`udp`, диапазоны TCP/UDP с проверкой и
    сохранением в `utils/game_filter.enabled`;
  - IPSet: текущий режим (`loaded`/`none`/`any`), переключение с резервной копией и обновление
    списка;
  - hosts: проверка актуальности и обновление;
  - автообновление: включение/выключение задачи и флага, ручная проверка, просмотр лога и папки;
  - AI Region Bypass: 5 вариантов, применение/отключение, диагностика (подробности — в журнале);
  - диагностика окружения (18 проверок): сводка, список результатов, исправления — TCP timestamps,
    удаление конфликтующих служб, очистка кэша Discord;
  - замена активных фейков (`ACTIVE_DISCORD_UDP.bin`, `ACTIVE_GAME_UDP.bin`) из списка `bin\*.bin`;
  - тесты (`utils/test zapret.ps1`), открытие `utils/targets.txt` и папки результатов;
  - журнал операций текущей сессии: копирование и очистка.
- **Оформление и данные:** тёмная тема, русские подписи; все строки вынесены в
  `utils/tropa-gui.strings.json` (UTF-8), сам скрипт остаётся ASCII-only.
- **Без прав администратора** доступны просмотр статусов, диагностика, журнал и «О программе»;
  изменяющие действия требуют UAC (лаунчер `tropa-gui.bat` запрашивает права сразу).

---

## Автоматические обновления

Скрипт `utils/tropa-autoupdate.ps1` (Windows PowerShell 5.1, без внешних модулей) проверяет
релизы GitHub и обновляет установку с сохранением настроек.

- **Задача планировщика `Tropa Auto-Update`** регистрируется пунктом `6` меню `service.bat`
  и запускается **при старте Windows с задержкой 2 минуты** от имени **SYSTEM**
  (`RunLevel: Highest`, повторный запуск игнорируется, лимит — 30 минут).
- Задача проверяет релизы репозитория **`MRLAIME/Tropa`** (включая предрелизы: последний релиз
  `v1.0.4` — prerelease, сравниваются версии в формате SemVer, черновики игнорируются).
- Если доступна более новая версия, выполняется установка по шагам:
  1. снимок настроек и полная резервная копия в `%ProgramData%\Tropa\backups`
     (`backup-<версия>-<дата>.zip`, хранятся последние 3 копии);
  2. остановка службы `zapret` и отключение активного AI Region Bypass;
  3. скачивание zipball релиза и проверка: SHA-256 архива, версия внутри `VERSION` должна
     совпадать с тегом релиза, наличие ключевых файлов (`service.bat`, `VERSION`,
     `utils\ai-region-bypass.ps1`, `bin\winws.exe`, `lists\list-general.txt`);
  4. замена файлов программы (робокопирование с исключением пользовательских данных);
  5. запуск службы с той же конфигурацией: `ImagePath`, стратегия
     `zapret-discord-youtube`, `start= auto`;
  6. повторное применение того же варианта AI Region Bypass;
  7. запись результата в лог; при любой ошибке — **откат из резервной копии** с
     восстановлением службы и AI-обхода.
- **Что сохраняется при обновлении:** аргументы службы и выбранная стратегия (реестр
  `HKLM\System\CurrentControlSet\Services\zapret`), игровой фильтр (`utils/game_filter.enabled`),
  флаг автопроверки (`utils/check_updates.enabled`), `utils/targets.txt`, пользовательские списки
  `lists/*-user.txt`, `lists/ipset-all.txt.backup`, режим IPSet-фильтра (в `any`/`none`
  локальный `lists/ipset-all.txt` не заменяется), состояние AI Region Bypass
  (`utils/ai-region.state`, `utils/ai-region.hosts.backup`), `.opencode/` и результаты тестов.
- **Лог и состояние:** `%ProgramData%\Tropa\autoupdate.log` (ротация при 1 МБ) и
  `%ProgramData%\Tropa\autoupdate.json` (последняя проверка/результат/версии/путь к бэкапу).
- **Управление из меню `service.bat`:**
  - пункт `6` — включение/выключение автообновления: при включении создаётся флаг
    `utils/check_updates.enabled` и регистрируется задача; при выключении — удаляются оба;
    статус показывает `enabled`, `enabled (task missing)` или `disabled`;
  - пункт `10` — ручная проверка и установка обновления в отдельном окне;
  - включение/выключение пункта `6` также синхронизирует задачу при каждом запуске меню.
- **Ограничения:**
  - обновления берутся только из релизов GitHub (`MRLAIME/Tropa`), другие источники не поддерживаются;
  - сейчас это альфа-предрелиз (`1.0.4`), до стабильного возможны несовместимые изменения;
  - для проверки при старте Windows нужен доступ в сеть (при недоступности обновление
    откладывается до следующего запуска, служба не страдает);
  - архивы релизов не подписаны кодом — проверяются только SHA-256 и содержимое архива;
  - задача запускается от SYSTEM и привязана к текущему пути установки: при переносе папки
    перерегистрируйте задачу (пункт `6`).

---

## AI Region Bypass

### Проблема

AI-сервисы ограничивают доступ по региону (с российского IP):

| Сервис / уровень | Проявление | Решается Тропой? |
|---|---|---|
| Google — сетевая гео-проверка | `400 User location is not supported`, `UNSUPPORTED_LOCATION` | **Да** — через релей |
| Google — клиент Antigravity | «not eligible … not available in your location» | Нет (нужен патч клиента сообщества) |
| Google — регион аккаунта | `1060`, `402`, «недоступно в вашем регионе» после входа | Частично: сессия через релей помогает, если дело в IP сессии; страна аккаунта не меняется |
| ChatGPT / OpenAI | `403` на `chatgpt.com`, `auth.openai.com`, `api.openai.com`, `platform.openai.com` | **Да** — через релей |
| Claude / Anthropic | переход на `app-unavailable-in-region` | **Да** — через релей (при первом входе возможен Cloudflare challenge) |
| Grok / xAI | `403` на `grok.com`, `x.ai` | **Да** — через релей |
| Microsoft Copilot | `403` на `copilot.microsoft.com` | **Да** — через релей |
| Квоты / верификация аккаунта | лимиты, `Verification Required`, `402 Payment Required` | Нет |

### Как работает

1. **NRPT + DoH.** Для доменов из списка Windows отправляет DNS-запросы на DoH-сервер провайдера
   (`free.pereval.top` или `dns.magicdns.ru`). Провайдер возвращает IP своего SNI-релея.
   Клиент устанавливает TLS напрямую с реальным именем сервиса (Google, OpenAI, Anthropic, xAI)
   на этот IP; релей передаёт трафик по SNI дальше. Сертификат остаётся подлинным
   (Google Trust Services / Cloudflare и т. п.), MITM нет.
2. **Hosts.** Те же домены статически сопоставляются с IP выбранного релея в
   `%SystemRoot%\System32\drivers\etc\hosts` внутри блока:
   ```
   # >>> zapret-ai-region-begin >>>
   ...
   # <<< zapret-ai-region-end <<<
   ```
   Такой вариант работает в любом браузере и приложении, даже если они используют собственный DoH.
3. **Только выбранные домены.** Остальной трафик (включая банки, госуслуги, обычный Google-поиск)
   идёт напрямую. В NRPT-вариантах это обеспечивается per-domain правилами Name Resolution Policy;
   в Hosts-вариантах — точечными записями.

### Почему MagicDNS-варианты получили 14 дополнительных доменов

После входа в аккаунт Gemini проверяет регион сессии. Если `gemini.google.com` идёт через релей, а
`accounts.google.com`, `oauth2.googleapis.com`, `www.googleapis.com` и RPC-хосты Gemini
(`geminiweb-pa.clients6.google.com` и др.) — напрямую с российского IP, сайт отвечает
«Gemini пока недоступен в вашем регионе (1060)». Поэтому MagicDNS-варианты (NRPT и Hosts) ведут эти
14 session-хостов вместе с Gemini. У Pereval-вариантов их нет: Pereval не подставляет релейные IP
для session-хостов, а его общий релей Google чаще проверяет антибот-страницей. Домены других
сервисов (ChatGPT, Claude, Grok, Copilot) маршрутизируются во всех вариантах одинаково.

### Диагностика и откат

- **`13` → `6`** — состояние, резолв ключевых доменов Google (`cloudcode-pa`, `gemini`, `accounts`,
  `aistudio`) и других сервисов (`chatgpt`, `claude`, `grok`, `x.ai`, `copilot`), TCP 443 и
  TLS/HTTP-пробы релеев (google / chatgpt / claude).
- **`13` → `7`** — удаление блока hosts, всех NRPT-правил с комментарием `zapret-ai-region/*` и
  добавленных Тропой DoH-записей; состояние сбрасывается в `disabled`.

---

## Стратегии zapret

| Файл | Назначение |
|---|---|
| `general (FAKE TLS AUTO ALT PLUS v5).bat` | **Каноническая стратегия Тропы.** PLUS + UDP-правило `7000-7999` для `54.115.192.0/19` (Rematch / AWS eu-north-1) с `stun.bin`, `ttl=7`, `repeats=10`, `cutoff=n4`; QUIC-десинхронизация покрывает googlevideo (видео YouTube/YT Music) |
| `general (FAKE TLS AUTO ALT PLUS v2).bat` | Историческая копия, байт-в-байт совпадает с v5 |
| `general (FAKE TLS AUTO ALT PLUS v3).bat` | PLUS + правила Epic Games + UDP 7000–7999 |
| `general (FAKE TLS AUTO ALT PLUS).bat` | База семейства PLUS |
| остальные `general*.bat` | Стратегии из Flowseal 1.10.4 (ALT, EXP, FAKE TLS AUTO, SIMPLE FAKE и др.) |
| `_diff_variants.py` / `_diff_out.txt` | Вспомогательный разбор отличий стратегий |

Списки:

- `lists/list-general.txt` — расширенный основной hostlist (Discord/Cloudflare, Telegram, WhatsApp,
  medias, Hypixel, Ollama, Epic Games и др.).
- `lists/list-google.txt` — YouTube/Google-домены.
- `lists/ipset-all.txt` — обновлённый IPSet; в конец добавлен `54.115.192.0/19`.
- `lists/ipset-all-rematch.txt` — отдельный IPSet для UDP 7000–7999.
- `lists/*-user.txt` — пользовательские списки (в репозитории — заготовки; заполняйте под себя).
- `lists/ipset-exclude.txt` — исключение IP из игрового фильтра: локальные сети и сервера RustDesk
  (`209.250.254.15/32` — rendezvous `rs-ny.rustdesk.com`, `51.75.205.165/32` — relay
  `ovh-fr2.rustdesk.com`). Если IP сервера RustDesk изменится, добавьте новый в
  `lists/ipset-exclude-user.txt`.
- `lists/ipset-all.txt.backup` — резервная копия прежнего IPSet.

> **Важно:** `service.bat` хранит выбранную стратегию и параметры фильтра в реестре службы при
> установке. После изменения `game_filter.enabled` или выбора другой стратегии переустановите службу
> (пункты 1–2), чтобы новые аргументы попали в `binPath`.

---

## Структура репозитория

```
Tropa/
├── tropa-gui.bat                       # Запуск визуального интерфейса (с запросом UAC)
├── service.bat                         # Менеджер службы zapret (терминальное меню)
├── general*.bat                        # Стратегии winws
├── bin/                                # winws.exe, WinDivert, cygwin1.dll, фейковые payload-ы
├── lists/                              # hostlist, ipset, пользовательские списки
├── utils/
│   ├── tropa-gui.ps1                   # Визуальный интерфейс (WinForms, PowerShell 5.1)
│   ├── tropa-gui.strings.json          # Строки визуального интерфейса (UTF-8)
│   ├── tropa-gui-actions.bat           # Неинтерактивные операции для интерфейса
│   ├── ai-region-bypass.ps1            # Меню AI Region Bypass (PowerShell 5.1)
│   ├── tropa-autoupdate.ps1            # Автообновление (задача Tropa Auto-Update)
│   ├── game_filter.enabled             # Настройки игрового фильтра
│   ├── check_updates.enabled           # Флаг автопроверки обновлений
│   ├── targets.txt                     # Цели для тестов
│   └── test zapret.ps1                 # Тесты zapret
├── _diff_variants.py                   # Сравнение стратегий
├── _diff_out.txt                       # Результат сравнения
├── VERSION                             # 1.0.4
├── CHANGELOG.md
├── AGENTS.md                           # Инструкции для ИИ-агентов (обновлять перед публикацией)
├── .github/
│   └── copilot-instructions.md         # Указатель для GitHub Copilot → AGENTS.md
├── NOTICE.md
├── LICENSE.txt
└── .gitignore
```

---

## Требования

- Windows 10/11 (x64). Проверено на Windows 11 Pro 26200.
- Права администратора для установки службы, изменения hosts, NRPT и DoH-настроек.
- Windows PowerShell 5.1+ (WinForms для визуального интерфейса входит в состав Windows).
- Для работы `winws.exe` — служба должна быть установлена через `service.bat` или `tropa-gui.bat`.
- Доступ к DoH-провайдеру (`free.pereval.top` / `dns.magicdns.ru`) и к релеям по TCP 443.
- Для AI-обхода не требуется устанавливать сертификаты и ставить VPN.

---

## Ограничения и риски

- **Alpha.** Возможны ошибки, несовместимые изменения и необходимость повторного применения
  AI-обхода после обновлений списков/хостов.
- **Зависимость от сторонних релеев.** IP релеев и доступность DoH-провайдеров могут меняться.
  Если вариант перестал работать — переключитесь на другой из меню 13; скрипт проверяет доступность
  и откатывает неудачное применение.
- **Аккаунт.** Регион аккаунта Google, `Verification Required`, `402 Payment Required`, квоты и
  блокировки аккаунта не исправляются сетевым обходом. `1060` может остаться, если страна аккаунта
  не поддерживается; помогает смена аккаунта/региона аккаунта, а не только DNS.
- **Браузеры с собственным DoH.** Chrome/Edge/Яндекс.Браузер могут игнорировать NRPT — используйте
  Hosts-варианты или отключите Secure DNS в браузере.
- **Конфликт с zapret hostlist.** Если AI-домены попадут в hostlist zapret, они пойдут мимо релея.
  Не добавляйте их в `list-general*.txt` / `list-google.txt` при включённом AI-обходе.
- **Бинарные файлы.** `bin/` содержит неподписанные исполняемые файлы и драйвер WinDivert; антивирус
  может реагировать на WinDivert. Проверяйте источники и контрольные суммы.
- **Antigravity.** Тропа не патчит клиент Antigravity (проверка `ineligible` / `license_required`).
  Для Antigravity может потребоваться дополнительный патч клиента сообщества; Тропа отвечает только
  за сетевой уровень (региональные шлюзы).
- **Cloudflare challenge.** Claude (а иногда и другие сервисы на Cloudflare) при первом доступе через
  релей может показать страницу challenge. Браузеры обычно проходят её автоматически; если не
  проходит — попробуйте другой вариант (другой релей).
- **Сервисы, работающие без обхода.** Perplexity, DeepSeek, Mistral, Qwen, Kimi, Poe, HuggingChat,
  Character.AI, You.com, Cohere и `x.com` доступны напрямую из России и через релей не
  маршрутизируются. Meta AI не поддерживается (релей его не перенаправляет).
- **Ответственность.** Используйте в соответствии с законодательством вашей юрисдикции и условиями
  сервисов. Авторы не гарантируют работу сторонних сервисов и не несут ответственности за блокировки
  аккаунтов.

---

## Версионирование

Проект следует SemVer-подобной схеме с суффиксами предрелизов:

- `1.0.0-alpha` — первый альфа-выпуск (тег `v1.0.0-alpha`, GitHub Pre-release).
- `1.0.1` — автоматические обновления (тег `v1.0.1`, GitHub Pre-release).
- `1.0.3` — расширение AI Region Bypass (ChatGPT/Claude/Grok/Copilot) и фикс воспроизведения YouTube/YT Music (тег `v1.0.3`, GitHub Pre-release).
- `1.0.4` — текущий предрелиз: фикс автообновления — запуск службы `zapret` после установки обновления (тег `v1.0.4`, GitHub Pre-release).

> **Примечание.** Отдельный тег `v1.0.2` не выпускался — поддержка AI-сервисов
> (ChatGPT, Claude, Grok, Copilot через релей; Perplexity, DeepSeek, Mistral напрямую)
> вошла в состав `v1.0.3` вместе с фиксом YouTube/YT Music.

Изменения перечислены в [CHANGELOG.md](CHANGELOG.md). Версия проекта (`VERSION`) независима от
`LOCAL_VERSION=1.10.4` в `service.bat` — это версия унаследованного менеджера Flowseal.

---

## Лицензия и благодарности

- **MIT License** — см. [LICENSE.txt](LICENSE.txt): Copyright (c) 2016–2026 bol-van,
  Copyright (c) 2024–2026 Flowseal.
- **Основа проекта:** [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)
  1.10.4 и [bol-van/zapret](https://github.com/bol-van/zapret).
- **WinDivert** — [basil00/WinDivert](https://github.com/basil00/WinDivert), LGPLv3 / GPLv2;
  бинарные файлы включены без изменений.
- Подробности об авторстве и внесённых изменениях — в [NOTICE.md](NOTICE.md).
- Тропа не аффилирована с Google, Flowseal, bol-van или WinDivert.
