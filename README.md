# Kindle to TRMNL

Turn an old Kindle into a free, tappable e-ink dashboard: today's tasks, your calendar week, a habit tracker, weather, a countdown, news, quotes and photos. Tick a task or a habit right on the Kindle. Pick your screens on a small website. No TRMNL license needed.

| Today | Calendar | Habits |
| --- | --- | --- |
| ![Today](docs/img/today.png) | ![Calendar](docs/img/calendar.png) | ![Habits](docs/img/habits.png) |
| **Days left** | **Weather** | **Controls** |
| ![Days left](docs/img/days.png) | ![Weather](docs/img/weather.png) | ![Controls](docs/img/controls.png) |

The Kindle sits sideways; the buttons on the left switch screens. Tap the top bar for controls: refresh rate, static mode, Wi-Fi and brightness.

## The easy way: let Claude do it

You need [Claude Code](https://claude.com/claude-code), a Mac, Linux PC or Android phone that stays on, and a Kindle on the same Wi-Fi.

```bash
git clone https://github.com/kairothq/kindle-trmnl
cd kindle-trmnl
claude
```

Then say: **"Turn my Kindle into a dashboard."** Claude asks for your Kindle's firmware, picks the right jailbreak, starts the server, installs everything on the Kindle over Wi-Fi and hands you the website. You only do four things on the Kindle itself:

1. Read the firmware and serial in Settings > Device options > Device info.
2. Run the jailbreak Claude names (for most Kindles: open one web page, download a "book", open it).
3. Type `;kpm update` and `;kpm install koreader` in the Kindle's search bar.
4. In KOReader, turn on the SSH server once and tell Claude the IP address it shows.

Keep the Kindle in Airplane Mode until step 2, so it can't update itself to a firmware that has no jailbreak yet.

## The manual way

1. **Jailbreak.** Find your method with `python3 scripts/pick_jailbreak.py --serial <first 8 chars> --firmware <version>` or the [kindlemodding.org wizard](https://kindlemodding.org/jailbreak-wizard.html), and follow its guide.
2. **KOReader.** In the Kindle's home search bar: `;kpm update`, then `;kpm install koreader`. Open KOReader.
3. **Server.** On an always-on computer: `python3 scripts/start_server.py`. It prints your studio link.
4. **Connect.** In KOReader: Network > Wi-Fi on > SSH server (tick "Login without password", start it). Then `python3 scripts/setup_kindle.py install --ip <kindle-ip>`.
5. **Restart KOReader.** The dashboard starts on its own. Open the studio link to pick screens.

## What's inside

| Path | What it is |
| --- | --- |
| `.claude/skills/kindle-trmnl/SKILL.md` | The skill Claude follows, with answers to common questions |
| `server/server.py` | Dashboard server: draws the screens, handles taps (Python + Pillow) |
| `server/studio.html` | The website: pick screens, settings, tasks, photos, controls |
| `kindle/trmnl.koplugin` | TRMNL's KOReader plugin with taps, keep-awake, Wi-Fi and brightness fixes |
| `kindle/weatherclock.koplugin` | Standalone desk clock + weather for KOReader; no server needed. Copy it to `koreader/plugins/`, then Tools > Weather clock |
| `scripts/` | Jailbreak picker, server starter, Kindle installer |
| `catalog/trmnl_plugins.json` | All 159 official TRMNL plugins, for ideas |

Want a screen that isn't here? Ask Claude, for example: "Add a screen that shows my GitHub contributions as a heatmap."

## Thanks

Built on [TRMNL](https://trmnl.com)'s open-source [KOReader plugin](https://github.com/usetrmnl/trmnl-koreader), [KOReader](https://github.com/koreader/koreader) and the jailbreaks and guides at [kindlemodding.org](https://kindlemodding.org). Weather from [Open-Meteo](https://open-meteo.com). Jailbreaking is at your own risk.
