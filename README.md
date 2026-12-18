# Dimly

A simple control screen for venue pixel lighting.

Dimly sits on top of [ENTTEC ELM](https://www.enttec.com/product/controls/addressable-led-pixel-control/pixel-mapping-software/) (LED Mapper) and gives venue staff one page to run the room: pick a preset, set zone levels and colors, black out. No lighting console training needed. It opens in any browser on an iPad, phone or laptop.

**In daily use at Loop in Atlanta**, running the venue's pixel lighting every day. Built by Studio Studio.

![Tapping presets and dragging zone levels in the 3D view](docs/screenshots/demo.gif)

## Why Dimly

ELM is a pixel mapping tool. It is built for the person who designs the system, not the person who opens the bar.

- **One screen instead of a mapping tool.** Staff get presets, zone levels and blackout. They can't break the mapping because they never see it.
- **It runs on the devices already in the room.** Any phone, iPad or laptop on the network, behind a login. Nobody has to walk to the lighting PC.
- **It runs itself.** Presets fire on a clock or with the sun, and a watchdog restarts things if they stop.

## What it does

- **Presets.** One tap recalls a saved look for the whole room.
- **Zones.** Each lighting zone has its own level, color and media.
- **3D view.** A model of the venue that shows what each zone is doing.
- **Mixer.** A fader per zone, a color wheel, media and shader effects.
- **Schedule.** Presets can fire by clock time or by sunrise and sunset.
- **Master and blackout.** Always on screen.
- **Controller health.** A password-gated page showing the status of the Advatek PixLite controllers.

| Mixer | Presets and schedule |
|---|---|
| ![Mixer](docs/screenshots/mixer.jpg) | ![Settings](docs/screenshots/settings.jpg) |

Screenshots and the clip above show demo data.

## How it fits together

```
 iPad / phone / laptop
          |
          |  browser, port 4200
          v
 +---------------------------- lighting PC (Windows) ---+
 |                                                       |
 |   Dimly server (serve.cjs)  --->  ELM, port 8057      |
 |   presets, schedule, login        pixel mapping       |
 |                                                       |
 |   watchdog.ps1 restarts both if they stop             |
 +-------------------------------------------------------+
          |
          |  sACN / Art-Net on a dedicated pixel network
          v
   Advatek PixLite controllers  --->  LED pixel tubes
```

ELM does the pixel mapping and output. Dimly never talks to the lights directly. It sends ELM simple commands over ELM's HTTP API and adds presets, scheduling and a login on top.

If Dimly is down, ELM keeps running the lights.

## Pages

| Path | What it is |
|---|---|
| `/` | 3D view, presets and zone levels |
| `/mixer` | Faders, color, media and effects per zone |
| `/dashboard` | Presets, schedule, appearance |
| `/controllers` | Controller health (admin password) |
| `/calibrate` | Color calibration |

## Try it without any hardware

Demo mode runs the full interface on fake zones. No ELM, no lights.

```
git clone https://github.com/ssttuuddiioo/loop-lights.git
cd loop-lights
npm install
VITE_MOCK=true STAGE_PASSWORD=demo npm run dev
```

Open http://localhost:4200 and log in with `demo`.

On Windows PowerShell:

```
$env:VITE_MOCK="true"; $env:STAGE_PASSWORD="demo"; npm run dev
```

## Develop against a real ELM

```
cp .env.example .env      # then edit it
npm run dev
```

The dev server runs on port 4200 and proxies `/elm/*` to the ELM address in `VITE_ELM_URL`.

## Run in production

```
npm install
npm run build
npm run serve
```

`serve.cjs` serves the built app on port 4200 and proxies to ELM on the same machine.

On the venue PC this is automated by `start.bat`, which runs at login. See **[RUNBOOK.md](RUNBOOK.md)** for how the venue PC starts, how to check it, and what to do when the lights are off.

## Settings

Set these in a `.env` file next to `serve.cjs`. All are optional.

| Variable | Default | What it does |
|---|---|---|
| `PORT` | `4200` | Port Dimly listens on |
| `ELM_HOST` | `localhost` | Where ELM is running |
| `ELM_PORT` | `8057` | ELM's HTTP port |
| `STAGE_PASSWORD` | set in code | Login password for the app. **Set your own.** |
| `ADMIN_PASSWORD` | set in code | Extra password for the Controllers page. **Set your own.** |
| `COOKIE_SECRET` | random per start | Signs the login cookie. Set it to keep logins across restarts. |
| `DIMLY_CONTROLLERS` | one controller | Controllers to monitor, as `ip:label,ip:label` |
| `DIMLY_POLL_INTERVAL` | `30000` | Controller poll interval in ms |
| `DIMLY_SCENES_PATH` | `./scenes.json` | Where presets and schedule are saved |
| `VITE_ELM_URL` | `http://localhost:8057` | ELM address for the dev server |
| `VITE_MOCK` | off | `true` runs demo mode |

## What's in the repo

| Path | What it is |
|---|---|
| `src/` | The web app (Preact + TypeScript) |
| `serve.cjs` | Production server: static files, ELM proxy, login, presets, schedule |
| `src/scheduler.cjs` | Clock and sun-based triggers |
| `src/advatek.cjs` | Controller health polling |
| `shaders/` | GLSL effects, copied into ELM at startup |
| `scenes.json` | Saved presets and schedule |
| `start.bat` | Venue PC startup: pull, build, start server and watchdog |
| `watchdog.ps1` | Keeps ELM and the Dimly server running |
| `RUNBOOK.md` | How the venue PC works and how to fix it |
| `MAINTENANCE.md` | Dated log of incidents and changes |
| `PROJECT_CONTEXT.md` | Older architecture notes |

## Branches

- `feature/scene-engine` is what the venue PC runs. It pulls this branch at every 5 AM reboot, so **anything pushed here goes live the next morning.**
- `main` is older and behind.

## Stack

Preact, TypeScript, Vite, three.js for the 3D view, a plain Node server with no framework.
