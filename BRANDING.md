# Айдентика и права «Орбита Дел» (OrbitaDel)

## Название и домен
- **Название приложения:** `Орбита Дел`
- **Репозиторий и CLI/бинарник:** `OrbitaDel`
- **Bundle Identifier:** `dev.orbitadel.app`
- **Миграция данных:** при первом запуске автоматически переносит задачи из предыдущих папок `~/Library/Application Support/NudgeOrbit/tasks.json` и `TaskRadar/tasks.json` в `~/Library/Application Support/OrbitaDel/tasks.json` без удаления старых резервных копий.

## Авторская графика и права
- **Иконка и баннер (`assets/orbitadel-icon.png`, `assets/orbitadel-banner.png`):**
  на 100% нарисованы с нуля программно через CoreGraphics и SwiftUI (`OrbitaDelLogoMark`, `OrbitaDelMenuBarIcon`, `scripts/build_app.sh`). Сторонний клипарт и икон-паки не используются.
- **Геометрия знака:** тёмный squircle (`#172033 → #0B0E16`), орбитальное кольцо, кобальтовая дуга отсчёта 270° (`#79C0FF → #388BFD`), белый центральный маяк (`#F0F6FC`) и коралловая точка напоминания на 9 часах (`#FF6B57`).

## Палитра
| Токен | Тёмная (Obsidian) | Светлая | Назначение |
| --- | --- | --- | --- |
| `canvasBackground` | `#0B0E16` | `#F5F7FB` | Основной фон |
| `columnBackground` | `#10141F` | `#EDF0F4` | Колонки канбана |
| `cardBackground` | `#161B2A` | `#FFFFFF` | Карточки и поля ввода |
| `activeBlue` | `#388BFD` | `#0B5ED6` | Основные кнопки и дуга |
| `urgentRed` | `#FF6B57` | `#C72525` | Просроченные напоминания |
| `warningAmber` | `#F2A93B` | `#A35C00` | Ожидание ответа |
| `doneGreen` | `#3BBA61` | `#1A7A33` | Готово и подтверждение пинга |
| `progressIndigo` | `#8F8AFF` | `#4238C9` | В работе и Snooze |

## Типографика
Используются системные шрифты macOS (загружаются в рантайме, не включаются в репозиторий):
- **Интерфейс и заголовки:** `Avenir Next` (`Regular`, `Medium`, `DemiBold`, `Bold`)
- **Таймеры, счётчики и шорткаты:** `PT Mono` (`Regular`, `Bold`)

## Лицензия
Проект открыт под [MIT License](LICENSE).
