# NudgeOrbit Identity & Rights

## Brand Name
- **App & Repository:** `NudgeOrbit`
- **Bundle Identifier:** `dev.nudgeorbit.app`
- **Legacy Migration:** Automatically copies existing `~/Library/Application Support/TaskRadar/tasks.json` and preferences on first launch without deleting legacy backups.

## Original Artwork & Assets
- **App Icon & Wordmark (`assets/nudgeorbit-icon.png`, `assets/nudgeorbit-banner.png`):**
  100% original procedural artwork drawn directly via CoreGraphics and SwiftUI (`NudgeOrbitLogoMark`, `NudgeOrbitMenuBarIcon`, `scripts/build_app.sh`). Zero third-party icon packs or copyrighted clip art are included in the repository.
- **Icon Geometry:** Obsidian squircle (`#172033 -> #0B0E16`) with an orbital track, 270° cobalt countdown sweep (`#79C0FF -> #388BFD`), central pale-ice beacon (`#F0F6FC`), and 9 o'clock coral ping node (`#FF6B57`).

## Color Palette
| Token | Obsidian Dark | Light | Role |
| --- | --- | --- | --- |
| `canvasBackground` | `#0B0E16` | `#F5F7FB` | Primary canvas |
| `columnBackground` | `#10141F` | `#EDF0F4` | Kanban columns |
| `cardBackground` | `#161B2A` | `#FFFFFF` | Task cards & inputs |
| `activeBlue` | `#388BFD` | `#0B5ED6` | Primary CTA & orbit sweep |
| `urgentRed` | `#FF6B57` | `#C72525` | Overdue alert & ping node |
| `warningAmber` | `#F2A93B` | `#A35C00` | Waiting / approaching ping |
| `doneGreen` | `#3BBA61` | `#1A7A33` | Completed & ping confirmation |
| `progressIndigo` | `#8F8AFF` | `#4238C9` | In-progress & snooze |

## Typography
Uses native macOS system fonts (loaded at runtime, not redistributed in git):
- **UI & Headlines:** `Avenir Next` (`Regular`, `Medium`, `DemiBold`, `Bold`)
- **Timers, Counts & Keycaps:** `PT Mono` (`Regular`, `Bold`)

## License
Released under the [MIT License](LICENSE).
