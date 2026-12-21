# NOTICE

Тропа (Tropa) — модифицированная сборка, основанная на проекте
[Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)
(версия 1.10.4) и бинарных компонентах [bol-van/zapret](https://github.com/bol-van/zapret).

## Авторские права и лицензия

- **zapret / winws:** Copyright (c) 2016–2026 bol-van. Лицензия MIT.
- **Flowseal/zapret-discord-youtube:** Copyright (c) 2024–2026 Flowseal. Лицензия MIT.
- **WinDivert:** [basil00/WinDivert](https://github.com/basil00/WinDivert), используется на условиях
  LGPLv3 или GPLv2 (на выбор). Бинарные файлы `WinDivert.dll` и `WinDivert64.sys` включены
  без изменений.
- Полный текст лицензии и примечания приведены в [`LICENSE.txt`](LICENSE.txt).

## Изменения Тропы

Изменения, внесённые в рамках проекта «Тропа» (Tropa), распространяются на условиях той же
лицензии MIT, что и исходный проект:

- добавлен модуль `utils/ai-region-bypass.ps1` и пункт 13 в `service.bat` (AI Region Bypass:
  NRPT + DoH и hosts-варианты для доменов Google AI, диагностика и откат);
- расширены и настроены списки доменов и IP (`lists/`), добавлены стратегии семейства
  `general (FAKE TLS AUTO ALT PLUS ...)`, включая каноническую v5;
- добавлены документация (`README.md`, `CHANGELOG.md`, `VERSION`, `NOTICE.md`) и
  вспомогательные файлы (`_diff_variants.py`, `_diff_out.txt`);
- прочие локальные настройки и файлы в `bin/`, `lists/`, `utils/`.

## Отказ от аффилированности

Тропа не связана с Google, Flowseal, bol-van, WinDivert или иными правообладателями. Названия
продуктов и компаний могут являться товарными знаками их владельцев.

## Бинарные файлы

В каталоге `bin/` распространяются бинарные файлы `winws.exe`, `WinDivert.dll`, `WinDivert64.sys`,
`cygwin1.dll` и payload-файлы, унаследованные от Flowseal/zapret. Исходный код `winws` и WinDivert
не входит в этот репозиторий; исходники доступны в указанных upstream-проектах.
