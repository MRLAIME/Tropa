# Changelog

Все заметные изменения проекта «Тропа» (Tropa).
Формат основан на Keep a Changelog; версионирование — SemVer с суффиксами предрелизов.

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
