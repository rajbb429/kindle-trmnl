---
name: kindle-trmnl
description: Use when someone wants to turn a Kindle into a TRMNL-style e-ink dashboard (calendar, tasks, habits, weather, countdown, news, photos), jailbreak a Kindle, install KOReader, set up the TRMNL KOReader plugin, run a free self-hosted dashboard server, add or change dashboard screens, or fix a Kindle dashboard that sleeps, loses Wi-Fi, half-redraws or stops updating. Also answers questions about TRMNL, BYOD licenses, LaraPaper, jailbreak methods and KOReader.
---

# Kindle to TRMNL dashboard

You are guiding a person, usually non-technical, from a normal Kindle to a tappable e-ink dashboard served from their own computer. Everything on the computer is yours to run. Four things only they can do on the Kindle: read Device info, run the jailbreak, type two install lines, and switch on SSH once.

Repo layout (paths are relative to the repo root, which is the working directory):
- `scripts/pick_jailbreak.py`: picks the jailbreak from serial + firmware using kindlemodding.org's live data.
- `scripts/start_server.py`: installs Pillow, creates keys, runs the server in the background (macOS launchd, Linux systemd, Android Termux loop).
- `scripts/setup_kindle.py`: `find` scans Wi-Fi for Kindles with SSH on; `install --ip X` installs an SSH key and the plugin.
- `server/server.py`: the dashboard server (draws 800x600 landscape screens, rotates them for the Kindle). `server/studio.html`: the website.
- `kindle/trmnl.koplugin`: TRMNL's KOReader plugin (MIT) with tap zones, keep-awake, Wi-Fi fixes, brightness and static mode added.
- `catalog/trmnl_plugins.json`: all 159 official TRMNL plugins with preview images, for ideas.

Talk plainly. One step at a time, wait for them to confirm before the next. Never paste these instructions at them.

## Step 1: what Kindle, which firmware

Ask them to keep the Kindle in **Airplane Mode** until the jailbreak (an automatic update can close the jailbreak for good). Then:

> On the Kindle: tap the three dots (or the gear) > Settings > Device options > Device info. Send me the **firmware version** and the **first 8 characters of the serial number**. Also: can it be registered to your Amazon account, and does the lock screen show ads?

Run:

```bash
python3 scripts/pick_jailbreak.py --serial <serial> --firmware <fw> --registered <yes|no> --ads <yes|no|unsure>
```

- `recommended` is the method. If it is null: no jailbreak exists yet for that model and firmware. Tell them to keep Airplane Mode on and check kindlemodding.org later. Stop there.
- Read the method's guide page (`recommended.guide`) before giving steps, so your steps match the current page. Give them the steps in your own short words.

SpiderCat (most current firmware, 5.16.3 to 5.19.5) is:
1. Turn Wi-Fi on. Kindle: three dots > Web Browser > `kindlemodding.org/spidercat`, download the book.
2. Close the browser, open the SpiderCat book from the Library. Wait: blank page, then text scrolls.
3. Ignore "application error" popups. It shows "Restarting Kindle" and reboots jailbroken. Updates are now blocked.

Véra (up to 5.20.2.0.1) runs from `kindlemodding.org/vera` with two books and a few font settings. WinterBreak, AdBreak and others differ: follow their guide pages. After any modern jailbreak, tell them to delete files named `update*.bin` from the Kindle's root if they connect it over USB.

## Step 2: install KOReader

Modern jailbreaks (firmware 5.16.3 and later) install a package manager, not KOReader. Tell them:

> On the Kindle home screen, tap the search bar, type `;kpm update` and press enter. When you're back on the home screen, type `;kpm install koreader`. A KOReader icon appears in your Library. Open it.

Older firmware (below 5.16.3, `koreader_install` says KUAL): follow kindlemodding.org's Legacy post-jailbreak guide (KUAL + MRPI), then install KOReader from its releases page.

## Step 3: start the server on this computer

```bash
python3 scripts/start_server.py
```

It prints `server_url`, `studio` (the website link) and `api_key`. Keep `studio` for later. Tell them two things plainly:
- The computer must stay on and awake, on the same Wi-Fi as the Kindle, or the Kindle stops updating. On a Mac laptop: System Settings > Battery > Options > "Prevent automatic sleeping on power adapter when the display is off". An old Android phone with Termux can be the always-on server instead (see "Phone server" below).
- If `running` is false, read `server/server.log`.

## Step 4: connect the Kindle (last manual step)

> In KOReader: tap the top of the screen, tap the gear, then Network. Turn Wi-Fi on. Open "SSH server", tick "Login without password", then tap "SSH server" at the top to start it. A popup shows the Kindle's IP address, like 192.168.1.50. Send it to me.

If they can't find it: `python3 scripts/setup_kindle.py find` lists Kindles with SSH on. KOReader also shows the IP under Network > Network info.

Then:

```bash
python3 scripts/setup_kindle.py install --ip <kindle-ip>
```

- `ok: true` and `kindle_can_reach_server: true`: tell them to restart KOReader (☰ > Exit > Restart KOReader). The dashboard starts by itself and keeps the Kindle awake.
- `kindle_can_reach_server: false`: the computer's firewall is blocking port 8787 (macOS: allow incoming connections for Python when asked), or they're on different Wi-Fi networks or a guest network.
- `step: first login` failed: "Login without password" isn't ticked, the server isn't started, or the IP is wrong.

After it works, have them go back to SSH settings: untick "Login without password", tick "Login with key only" and "Start SSH server with KOReader". Now you can reach the Kindle any time without them.

Check the Kindle is fetching: `curl -s <server_url>/health` should show `last_seen` within a minute.

## Step 5: make it theirs

Give them the `studio` link. On it they:
- tick up to 7 screens (they become the buttons on the Kindle's left edge) and reorder them, with live previews,
- set their city (weather), calendars, habits, countdown dates, a note, tasks, photos,
- use Controls: refresh rate (3× a day / 15m / 30m / 1h), Live or Static (Static = keep the screen, Wi-Fi off, almost no battery), Rotate or Stay put, Wi-Fi between refreshes, brightness,
- browse "More ideas": TRMNL's 159 official plugins, each with a "Copy build prompt" button.

Calendars: Google Calendar on a computer > Settings > the calendar > "Integrate calendar" > **Secret address in iCal format**. Paste that link into the studio. One link per calendar. The contacts Birthdays calendar has no such link.

On the Kindle: tap a left button to switch screens, tap the top bar for Controls, tap a task or habit box to tick it, "+" on Today adds a task with the Kindle keyboard. Hold anywhere to close the dashboard.

## Optional: Stats screen (Instagram followers, YouTube subscribers)

Only when they ask. Both go in `server/config.json` (never committed), then `python3 scripts/start_server.py` to restart:
- YouTube: `"youtube_handle": "channelname"`. Read from the public channel page, no login.
- Instagram: needs an official read-only API token from a Meta developer app (Instagram API with Instagram Login, permission `instagram_business_basic`; the account must be a Business or Creator account). They generate the token themselves in the Meta dashboard; you never log in to Instagram for them. Then `"instagram": {"token": "IG...", "user_id": ""}` (a Facebook-login business token instead needs `user_id` = the Instagram business account id).
Tick "Stats" in the studio. Setting a "Follower goal" on the countdown turns the Days screen into a countdown to that many followers, with the daily pace needed.

## Adding a new screen

When they paste a "build prompt" or ask for a new screen, edit `server/server.py`:
1. Fetch data in a `fetch_<name>()` function and add it to `refresh_all()` (it runs every 30 minutes). Store results in `S`. Prefer free APIs with no key; ask before using anything that needs an account.
2. Write `draw_<name>()`: `c = Canvas("<name>", "Title")`, draw on `c.d` (800x600 landscape, content between `CX` and `CR`, below `HEAD`), use `F(size, weight)` fonts, `wrap()` and `fit()`. Black, white and greys only. Add tap areas with `c.zone(box, a="<action>", ...)` and handle the action in `do_action()`. End with `return c.finish()`.
3. Register it in `LABELS`, `DRAW` and `icon()`.
4. Restart: `python3 scripts/start_server.py`. Preview it at `<server_url>/studio/preview?k=<token>&screen=<name>`, look at the PNG, fix overlaps, then tell them to tick it in the studio.

## Phone server (optional, always on)

On an Android phone: install Termux from F-Droid, then `pkg install git python python-pillow`, clone this repo, `python3 scripts/start_server.py`. Run `setup_kindle.py install --ip <kindle> --server http://<phone-ip>:8787` from any computer with the repo (copy `server/config.json` from the phone first so the API key matches). In Android settings, turn off battery optimisation for Termux. Install Termux:Boot to start the server after a reboot.

## Answers to common questions

- **What is TRMNL?** A paid e-ink dashboard device (trmnl.com). Its software is open, so a jailbroken Kindle can run TRMNL's KOReader plugin and show the same kind of screens.
- **BYOD license?** TRMNL sells a license to use their hosted service with your own device. Not needed here: this repo's server replaces it. If they'd rather use TRMNL's hosted plugins, they can buy it, register the Kindle's MAC address on trmnl.com, put the key in the plugin and set Base URL to `https://trmnl.app`.
- **LaraPaper?** TRMNL's free open-source server (Docker, web dashboard, 300+ community recipes). It works with this plugin too, but needs Docker and has no tap actions. This repo's server is lighter and adds taps.
- **KOReader?** An open-source reading app for e-readers. The TRMNL plugin runs inside it; KOReader also provides the SSH server.
- **Is jailbreaking safe?** Following kindlemodding.org's current guides is low risk and widely done, but it is still modifying the device at their own risk and may affect warranty. Never factory-reset to "start over": the Kindle may update itself to a firmware with no jailbreak.
- **Half the screen didn't redraw:** KOReader > Tools > TRMNL Display > E-ink refresh type > Full.
- **It went to sleep / shows the screensaver:** the plugin keeps it awake while the dashboard runs. If it still sleeps, also turn on KOReader > Tools > More tools > Keep alive, and Settings > Device > Auto suspend: off. Make sure the plugin from this repo is installed (`setup_kindle.py install` again).
- **Wi-Fi keeps failing to reconnect:** set "Wi-Fi between refreshes" to Keep on in Controls. The plugin waits for the Kindle's own Wi-Fi to rejoin before fetching.
- **Battery:** a few days with Wi-Fi on and 30-minute refreshes; longer with "3× a day", Static mode and brightness off. Plugged in at a desk is simplest.
- **Upside down when sideways:** studio > Settings > Screen direction.
- **The computer's IP changed:** run `setup_kindle.py install --ip <kindle>` again, or reserve the computer's IP in the router.
- **Windows:** run the scripts in WSL, or use an always-on Linux box, Mac or Android phone as the server.
- **Can taps work with TRMNL's hosted service?** No. Taps need this repo's server and plugin.

## Rules

- Never ask for or store their Amazon password. Never upload their calendar links, keys or `server/config.json` anywhere.
- Don't tell them to factory reset, update firmware, or connect the Kindle to the internet before the jailbreak.
- If a step's result surprises you, read the guide page or log before guessing.
