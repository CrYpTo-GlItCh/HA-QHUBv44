# QOSMIQ-HUB `v4.4-INTERSTELLAR` *(FINAL)*

[![Live Demo](https://img.shields.io/badge/LIVE_DEMO-GitHub_Pages-18f0d8?style=for-the-badge&logo=github&logoColor=black)](https://crypto-glitch.github.io/HA-QHUB/)
[![Debian 13 Trixie](https://img.shields.io/badge/Debian_13-Trixie-A81D33?style=for-the-badge&logo=debian&logoColor=white)](#option-b-full-debian-13-trixie-stack-3-steps)
[![Home Assistant](https://img.shields.io/badge/Home_Assistant-Container-18BCF2?style=for-the-badge&logo=homeassistant&logoColor=white)](#connect-to-live-home-assistant)
[![Zero Dependency HUD](https://img.shields.io/badge/HUD-Single_File_Offline--First-0ea5e9?style=for-the-badge)](#option-a-zero-install-instant-demo-30-seconds)
[![License: MIT](https://img.shields.io/badge/License-MIT-22c55e?style=for-the-badge)](#license)

Minimal, hardened, single-script **Debian 13 (Trixie)** deployment bundling a compliant **Home Assistant Container** backend, a **v4.3 / v5.0-compatible autodiscovery integration** (`custom_components/qosmiq_hub`), and a zero-dependency, single-file **terminal workstation dashboard (`QOSMIQ-HUD v4.4-FINAL`)**.

Designed to be **publish-safe and offline-first**: zero embedded API keys, zero external CDN dependencies, zero private data leakage, instant `file://` / air-gapped Nginx / GitHub Pages support, and an automated container-hardening & secret scanner built directly into the CLI.

**LIVE DEMO PREVIEW:** [https://crypto-glitch.github.io/HA-QHUBv44/](https://crypto-glitch.github.io/HA-QHUBv44/)

### Quick Navigation
- [Beginner Quick Start & Install](#beginner-quick-start--install) *(Novice-friendly 3-step Debian deploy, instant browser demo & HA setup)*
- [Core Features & Architecture](#core-features--architecture) *(9-hub workstation, Open Satellite + optional Google Maps, AI Vision, DAG microgrids, 10 themes, PiP dock, xrdp/SSH)*
- [Power User ProTips & Deep Tweaks](#power-user-protips--deep-tweaks) *(Ops CLI, user schema, Bake-to-HTML, Lovelace embeds, `window.QHUB` API, keyboard shortcuts & roadmap)*
- [Support & Donations](#support--donations)
- [License](#license)

---

## Beginner Quick Start & Install

Choose **Option A** if you just want to try the dashboard immediately on any laptop/tablet, or **Option B** for the full hardened Home Assistant + Nginx Debian 13 server stack.

### Option A: Zero-Install Instant Demo *(30 Seconds)*
No server, Docker, or Home Assistant required:
1. Open the hosted preview at **[crypto-glitch.github.io/HA-QHUBv44](https://crypto-glitch.github.io/HA-QHUBv44/)**, **or** download `index.html` and double-click it locally (`file://`).
2. QOSMIQ-HUD boots straight into **Interactive Simulation Mode** with realistic median defaults, working toggles, live canvas camera loops + AI Vision overlays, Open Satellite map tiles, local audio synth, and a **`+ Simulate HA Device`** button.
3. Click any of the **9 hub tabs** across the top bar (or press keys `1`–`9`) to explore every workstation screen.

---

### Option B: Full Debian 13 (Trixie) Stack *(3 Steps)*

1. **Install Debian 13 (Trixie):** Start with a fresh minimal 64-bit install (`x86_64` or `arm64`) with OpenSSH enabled.
2. **Run the installer as `root`:**
   ```bash
   git clone https://github.com/CrYpTo-GlItCh/HA-QHUBv44.git
   cd HA-QHUB
   chmod +x qhubv44instub.sh
   ./qhubv44instub.sh
   ```
   > **Beginner Tip:** Pass `./qhubv44instub.sh --defaults` to skip all interactive prompts and accept the standard hardened configuration automatically.
3. **Open your new workstation:**
   - **QOSMIQ-HUB (Demo & Live Dashboard):** `http://<your-host-ip>:8088/`
   - **Home Assistant Backend:** `http://<your-host-ip>:8123/`

Everything—Docker's `data-root`, Compose manifests, configs, `systemd` services, web assets, and `zstd` backups—lives cleanly inside **`/opt/QOSMIQ-HAOS`**.

---

### Connect to Live Home Assistant

Once Home Assistant is running (either from Option B or an existing HA instance on your LAN):

1. Complete Home Assistant onboarding at `http://<your-host-ip>:8123/` and add your smart home devices.
2. Generate a Long-Lived Access Token inside Home Assistant: **Profile → Security → Long-Lived Access Tokens → Create Token**.
3. In QOSMIQ-HUB (`:8088`), open **OPSHUB → CONNECTORS** *(or click **Customize / API Keys** in the top bar)*:
   - **Home Assistant API Base URL:** Leave blank to use the built-in same-origin Nginx reverse proxy, or enter your HA URL (e.g. `http://<your-host-ip>:8123`).
   - **HA Long-Lived Access Token:** Paste your token into the browser-local API Key Vault *(use **Show/Hide** to inspect)*.
   - **REST Poll Interval:** Choose `2s`, `5s` (default), `10s`, `15s`, or `30s` *(runs alongside live WebSocket streaming)*.
   - **Dishylink Endpoint *(Optional)*:** Set `/dishy` or a custom Starlink telemetry URL.
4. Click **Test HA Token** to verify `GET /api/` returns `200 OK`, then click **Save & Connect Live**.

> **Blank-Token & 401 Ban Guard:** Live HA polling stays paused until a valid token is saved, and automatically backs off if Home Assistant returns `HTTP 401` so you never lock out your browser IP via HA's `ip_ban_enabled`. Discovered HA entities are cached locally (`QOSMIQ_HUD_V44_CACHE`) and automatically override generic simulator defaults.

---

### First-5-Minutes Orientation *(How the Workstation Layout Works)*

Every hub follows the same contiguous **Terminal Workstation** layout:
- **Main Stage Viewport (Top Left):** Displays the active feed for that hub—live camera optics, Open Satellite / Google Maps overlay, Weather Radar, ANSI SSH terminal, Debian XFCE `xrdp` desktop, AI Prompt console, or Media Deck (and a crisp live summary badge on overview/status hubs).
- **Essential Switches Sidebar (Top Right):** Immediate primary toggles, scene/host selectors, and quick mode switches right next to the main screen.
- **Expanded Device & Telemetry Panels (Below the Frame):** Detailed device cards, microgrid topology, lighting/climate sliders, and diagnostics—all patched live in place without reloading active streams.
- **Persistent PiP Dock & Sub-Windows:** Click **Pin to PiP Dock** or **Sub-Window** on any camera, media player, map, terminal, or isolated web browser to keep it visible while switching tabs.

---

## Core Features & Architecture

### Unified 9-Hub Architecture

Every hub uses a single top-level tab (desktop theme-specific labels + 3-character compact callsigns, hotkeys `1`–`9`) paired with an inline segmented **Mode Switcher** (`[` / `]`):

| Hub | Code | Modes | Scope |
| :--- | :---: | :--- | :--- |
| **COREHUB** | `CMD` | `OVERVIEW` · `PINNED` · `ALERTS` | Master multi-view stage, KPI ribbon, expandable hub portals, alerts |
| **IONHUB** | `ION` | `TOPOLOGY` · `NODES` · `AUDIT` | Microgrids, solar, batteries, generators, DAG anti-double-counting |
| **ENVIROHUB** | `ENV` | `CLIMATE` · `WEATHER` · `EPHEMERIS` | HVAC, fans, live radar, weather, offline solar/lunar ephemeris |
| **NETHUB** | `NET` | `LINKS` · `SATCOM` · `RADIO` | Open Satellite & optional Google Maps (`zone.home`), Nominatim, Starlink, Tailscale, Pi-hole, GMRS/SDR |
| **COMPUTEHUB** | `SYS` | `HOSTS` · `TERMINAL` · `XRDP` · `CONTAINERS` | Host diagnostics, Docker, local/web AI prompt, ANSI SSH, Debian XFCE `xrdp` |
| **IRISHUB** | `IRI` | `CAMERAS` · `LIGHTING` · `SCENES` | Frigate/`go2rtc` cameras with AI Vision toggles, locks, smart lights (`light.*`), and scenes |
| **FOCUSHUB** | `FOC` | `MEDIA` · `COMMS` · `ROUTINES` | Unified Media Deck (local + streaming), comms pad, focus timers, routines |
| **ARCHIVEHUB** | `ARC` | `VAULT` · `BACKUPS` · `OFFLINE DOCS` | Entity vault, backups, Syncthing, IIAB/Kiwix offline archives, isolated PiP browser |
| **OPSHUB** | `OPS` | `CONNECTORS` · `LOGS` · `TEMPLATES` · `CUSTOMIZER` | Watchdog, Universal Connector Registry, logs, Template Studio, Theme & Export |

---

### Hardened Debian 13 Backend & 2-Container Core
- **Minimal 2-Container Footprint:** Runs only `qosmiq-ha` (Home Assistant Container on `network_mode: host` with LAN mDNS/UPnP & D-Bus Bluetooth) and `qosmiq-nginx` (`nginx:1.30.7-alpine`).
- **Locked-Down Nginx:** Non-root (`UID 101:101`), `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges`, `pids_limit: 64`, `mem_limit: 128m`, HTTP/1.1-only, with isolated `tmpfs` mounts.
- **v4.3 / v5.0 Autodiscovery (`custom_components/qosmiq_hub`):** Watches Home Assistant entity & device registry events, auto-tags entities (`qosmiq_*`), mounts a native HA sidebar panel, and serves `/api/qosmiq_hub/manifest`.
- **Laptop-Server Ready:** Auto-configures lid-close ignore, TLP battery charge thresholds (`75%–80%`), UFW trusted LAN firewall rules, `systemd` stack/watchdog/backup timers, and a real-time CLI console.

---

### Non-Destructive Data-Only Patch Engine & Persistent PiP Dock
- **Zero State Loss on Refresh:** Separates one-time structural mount from live telemetry ticks. Updates patch only leaf `data-bind` nodes, attributes, and SVG paths—so active `<audio>`/`<video>` playback, Spotify/YouTube embeds, WebRTC/MJPEG cameras, SSH sessions, `xrdp` viewers, and form inputs never reload or lose focus.
- **Keep-Alive Viewports:** Switching hubs or panel modes toggles CSS visibility (`hidden` + `inert`) instead of tearing down live DOM nodes.
- **Unified Persistent PiP Dock + Isolated PiP Browser:** Reparents live media players, cameras, SSH/xrdp panels, microgrid scopes, or weather cards into a draggable floating PiP dock with zero reconnects, alongside a sandboxed draggable **Isolated PiP Web Browser** (`minimize`, `maximize`, `back/forward/reload`, quick bookmarks).

---

### Open Satellite Imagery Map, Optional Google Maps & Nominatim
- **Open Satellite Default (Zero Key Required):** NETHUB, the Overview Main Stage, and the floating SatMap Sub-Window render a zero-dependency Web Mercator slippy-tile satellite map (**Esri World Imagery** + optional **Hybrid Boundaries & Places** overlay) centered directly on Home Assistant's `zone.home` coordinates with a geofence ring, `device_tracker.*` / `person.*` pins, drag-to-pan, zoom `+`/`−`, and one-click recenter (`⌂`).
- **Multiple Map Layers:** Switch instantly between **Open Sat**, **Hybrid**, **Google Maps** *(optional)*, **OpenStreetMap (OSM)**, **Weather Radar (Windy)**, and an **Offline Orbital Constellation Tracker** canvas.
- **Optional User Google Maps Source:** Choose **Google Maps** and add your own Google Maps Platform **Maps Embed API** key (plus optional Google Cloud account/project label) in the browser-local API Key Vault. Keys stay exclusively in `localStorage` and are stripped from default exports.
- **Nominatim Reverse Geocoding:** Automatically resolves `zone.home` and tracker coordinates into readable street/region summaries with local caching and an offline toggle.

---

### IRISHUB: Cameras, Per-Camera AI Vision Toggles, Lighting & Scenes
- **Inline AI Vision ON/OFF Toggles Everywhere:** Toggle AI object detection overlays individually on **any camera card or viewport** (Overview Stage, Quick Optics, IRISHUB Stage, Camera Wall, Camera Sub-Window, Expanded Camera Modal, and Media Deck optics) or toggle all cameras at once via the master **AI Vision Detection** switch—without interrupting live feeds.
- **Unified Lighting & Scenes:** All `light.*` and `scene.*` entities live alongside perimeter security in **IRISHUB**, featuring room/zone grouping, brightness sliders, Kelvin color temperature, RGB pickers, effect selectors, real-time lighting wattage correlation, and one-click scene triggers.

---

### DAG Anti-Double-Counting Microgrid Engine & Telemetry Pills
- **Conservation-Verified Power Flow:** Directed Acyclic Graph (DAG) accounting separates external generation, internal pass-through transfers, sub-metered vs. residual unmetered loads, and net battery delta (`P_gen - P_storage = P_load`) so cascaded EcoFlow/UPS/battery units are never double-counted. Includes cycle rejection, an interactive **Microgrid Studio**, animated SVG flow diagrams, and a built-in **3/3 Accounting Self-Test**.
- **At-a-Glance Telemetry Pills & Provenance:** Tabular `NET`, `IN`, `OUT`, `UP`, `DOWN`, `GAIN`, `LOSS`, `SoC%`, and `TTE/TTF` readouts with automatic fallback (`Live → Cached → Local Calc → Sim`) clearly badged **`LIVE | CACHE | CALC | SIM`**.

---

### 10 Custom Themes with Reactive Thematic Labels
Every theme dynamically re-skins colors, unified Canvas/CSS backdrops, status badges, and hub/module terminology across the entire UI (all user-overridable via Template Studio):

| Theme | Style & Aesthetic |
| :--- | :--- |
| **QOSMIQ PRIME** *(Default)* | Futuristic deep-space cyan & obsidian terminal workstation |
| **MATRIX** | Phosphor digital rain green with full Matrix terminology alignment |
| **ᚲᛁᚲᚨᛞᚨ 3301** | Cryptic runic parchment & amber cipher terminal |
| **ᛁᛟ33 · IO33** | High-contrast ultraviolet & runic sovereign grid |
| **SPY VS SPY** | Monochrome noir high-contrast espionage dossier |
| **λ** | Industrial orange/amber HEV research facility console |
| **NPX NEON** | Synthwave magenta/cyan cyberdeck workstation |
| **MILSPEC** | Tactical olive/amber C4I field operations terminal |
| **DEFCON** | Strategic crimson/cyan WOPR command display |
| **PORTAL C-137** | Portal-gun acid green & interdimensional Sanchez Lab workstation |

Includes live **Accent RGB + Alpha**, **Panel Opacity**, **Glass Blur**, **Glow Intensity**, **Backdrop Intensity**, **Font Scale**, **Compact/Comfortable Density**, and **Reduced Motion** controls.

---

### Media Deck, SSH Terminal, Debian XFCE `xrdp` & AI Prompt Console
- **Unified Media Deck (`FOCUSHUB` & PiP):** Built-in offline Web Audio ambient synth, local browser file player (`MP3/FLAC/WAV/OGG/MP4/WebM`), Spotify & YouTube embeds, SomaFM streams, and self-hosted Jellyfin / Plex / Navidrome / Audiobookshelf / MPD links—plus a URL parser to add custom streams on the fly.
- **ANSI Web SSH + Debian XFCE `xrdp` (`COMPUTEHUB`):** Zero-dependency ANSI SSH console (`ttyd` WebSocket, iframe, or offline interactive simulation shell) paired with a Debian XFCE **`xrdp` Remote Desktop** viewer (port `3389` / `Guacamole` / `noVNC` / `KasmVNC` gateway with scaling, bandwidth presets, quick keys, and clipboard sync).
- **Offline Weather & Astronomical Ephemeris (`ENVIROHUB`):** Pure-JS local solar/lunar calculator (sunrise/sunset, solar noon, twilight, golden hour, live azimuth/elevation, moon phase SVG, illumination %, lunar age) paired with HA climate/weather and opt-in Open-Meteo/NOAA alerts.
- **Local & Optional Web AI Ops Console:** Run local inference (**Ollama**, **LM Studio**, **llama.cpp**, **Open WebUI**, **LocalAI**, or the built-in offline telemetry analyst) or opt-in cloud APIs (**Google Gemini**, **OpenAI**, **Anthropic Claude**, **OpenRouter**, **Groq**, **Mistral**, **Perplexity**, **DeepSeek**, **xAI Grok**, **Together AI**, **Hugging Face**) with optional live HUD telemetry context injection.

### Universal Connector Registry
Managed inside **OPSHUB → CONNECTORS** with circuit breakers, backoff, and CORS/mixed-content diagnostics:
- **Smart Home & IoT:** Home Assistant (WS + REST + `qosmiq_hub`), MQTT over WebSocket, WLED, Shelly / Tasmota / ESPHome, Zigbee2MQTT, Generic REST / Webhooks.
- **Homelab & Remote Ops:** Docker Engine / Socket Proxy, Portainer, Proxmox VE, Glances / Netdata / Prometheus / Uptime Kuma, Ollama / LiteLLM, `ttyd` SSH, Debian XFCE `xrdp` / `Guacamole` / `noVNC` / `KasmVNC`, Wake-on-LAN.
- **Network, Optics & Media:** Pi-hole / AdGuard Home, Tailscale, Starlink / Dishylink, Frigate NVR & `go2rtc` (WebRTC/HLS/MJPEG), Jellyfin / Plex / Navidrome / MPD, IIAB / Kiwix, Syncthing, OpenWebRX / SDR.
- **Opt-In Keyless Web & Browser APIs:** Esri World Imagery, OpenStreetMap, Nominatim, Open-Meteo, NOAA/NWS, plus native `WebSocket`, `RTCPeerConnection`, `IndexedDB`/`localStorage`, `BroadcastChannel`, `Wake Lock`, `Geolocation`, `Web Audio`, `Notifications`, and `Web Serial`.

---

## Power User ProTips & Deep Tweaks

### 1. Ops CLI (`qosmiq-ops`) & HTML Recompile
Manage the Debian 13 stack, run security audits, and create compressed backups from SSH:

```bash
sudo qosmiq-ops console     # Real-time terminal HUD & watchdog tail ('q' to quit)
sudo qosmiq-ops verify      # Container hardening + publish-safety secret scan
sudo qosmiq-ops watchdog    # Force health check & refresh /ops-status.json
sudo qosmiq-ops backup      # Create .tar.zst + .sha256 snapshot in /opt/QOSMIQ-HAOS/backups
sudo qosmiq-ops stack-up    # Start / update the Docker stack
sudo qosmiq-ops stack-down  # Stop the Docker stack
```

Recompile `index.html` anytime after modifying `/opt/QOSMIQ-HAOS/config/qosmiq.env`:
```bash
sudo /opt/QOSMIQ-HAOS/scripts/qosmiq-build-html.sh
```

---

### 2. Default Debian User Schema & Security Hardening
Accepting `--defaults` during Debian setup provisions these accounts *(all customizable interactively)*:

| User | Role | Access | Default Password |
| :--- | :--- | :--- | :--- |
| `root` | System Root | Local root (`PermitRootLogin no`) | `3301033` |
| `CIC` | Sysadmin | `sudo`, `docker`, SSH | `3301033` |
| `ADA` | Server Admin | `sudo`, `docker`, SSH | `3301033` |
| `Q` | Main User | `sudo`, `docker`, SSH | `3301033` |
| `dockr-ag` | HA Agent (`UID 18123`) | Service account owning HA data | *(locked)* |
| `dbman` | DB Agent (`UID 13306`) | Service account reserved for DB storage | *(locked)* |

> **Security ProTip:** Change default passwords (`passwd`) and install SSH public keys (`ssh-copy-id`) before exposing the host beyond a trusted LAN. Keep `/opt/QOSMIQ-HAOS/config/qosmiq.env` (`chmod 600`) strictly out of Git.

---

### 3. Browser-Local API Key Vault, Exports & Bake-to-HTML
All secrets are organized into **5 collapsible vault groups** (Home Assistant/IoT, Cloud AI, Local AI & Media, Remote Ops/Backups, and Optional Google Maps) and isolated in browser `localStorage`:

| `localStorage` Key | Purpose | Included in Default Export? |
| :--- | :--- | :---: |
| `QOSMIQ_HUD_V44_CONFIG` | Layouts, themes, microgrids, services, non-secret preferences | **Yes** |
| `QOSMIQ_HUD_V44_SECRETS_LOCAL_ONLY` | HA token, AI API keys, media/ops tokens, optional Google Maps key | **No *(Stripped by default)*** |
| `QOSMIQ_HUD_V44_CACHE` | Last discovered Home Assistant entities (overrides simulator defaults) | **No** |

- **Bake-to-HTML (`Export Self-Contained HTML`):** Downloads a portable standalone `index.html` with your customized theme, hub names, widgets, and microgrid DAG baked directly into the file—with secrets stripped unless you explicitly opt in.
- **Copy-Paste Template Studio (`OPSHUB → TEMPLATES`):** Clone, edit, validate, and paste raw JSON snippets for themes, microgrid topologies, devices, services, and connectors directly in the browser.
- **Instant Credential Wipe:** Click **Wipe Local Keys** inside the API Key Vault to erase all stored tokens without losing your layouts or themes.

---

### 4. Home Assistant Lovelace Flush Embeds
Embed any individual hub cleanly inside a Home Assistant Lovelace dashboard using `?embed=1&tab=<hub>` (`overview`, `ion`, `enviro`, `net`, `compute`, `iris`, `focus`, `archive`, `ops` — legacy `v4.3` slugs such as `optics` automatically route to `iris`):

```yaml
type: iframe
url: http://<your-host-ip>:8088/?embed=1&tab=overview
aspect_ratio: 65%
```

---

### 5. Optional Google Maps Satellite Setup ProTip
Open Satellite Imagery (Esri) works out-of-the-box with zero configuration. If you prefer **Google Maps Satellite** in NETHUB:
1. Enable the **Maps Embed API** in your [Google Cloud Console](https://console.cloud.google.com/google/maps-apis/credentials) project.
2. Create an API key and **restrict it to your HTTP referrers** (e.g. `http://192.168.1.*:8088/*` or your custom domain) and **restrict API access to Maps Embed API only**.
3. Open **API Key Vault → 5. Maps & Satellite Imagery**, paste your key (and optional account/project label), then click **Google Maps** in the NETHUB map layer bar.

---

### 6. Debian XFCE `xrdp` & Web Gateway ProTip
To connect the **COMPUTEHUB → xrdp** viewport to a live Debian XFCE desktop:
```bash
sudo apt update && sudo apt install -y xfce4 xfce4-goodies xrdp
sudo systemctl enable --now xrdp
```
Point your host's `rdpUrl` in QOSMIQ-HUB to an Apache Guacamole (`http://<host>:8085/guacamole/`), `noVNC`, or `KasmVNC` web gateway fronting port `3389`, and pair with `ttyd` (`ttyd -p 7681 bash`) for live browser WebSocket SSH.

---

### 7. Keyboard Shortcuts & `window.QHUB` Runtime Facade

| Shortcut | Action |
| :---: | :--- |
| `1` – `9` | Jump directly to hubs 1–9 (`COREHUB` → `OPSHUB`) |
| `[` / `]` | Cycle inline Mode Switcher on the active hub |
| `C` | Open / close Customize & API Key Vault drawer |
| `M` | Open Microgrid Anti-Double-Counting Accounting Audit modal |
| `Esc` | Close active modals, drawers, or blur focused input |

**v4.3 ↔ v5.0 Runtime Bridge (`window.QHUB`):** Power users and custom companion scripts can inspect or extend the live runtime directly from DevTools or injected scripts:
- `window.QHUB.version` / `window.QHUB.compat` — Schema & compatibility metadata (`v4.3` auto-migration + `v5.0` key preservation).
- `window.QHUB.registerEntity(entityObj)` — Inject custom live sensors/switches into the reactive store and trigger targeted `PATCH_ENGINE` updates.
- `window.QHUB.microgrid.runMicrogridAccountingSelfTest()` — Execute the 3-case DAG anti-double-counting & cycle-rejection verification suite on demand.

---

### 8. Roadmap (`v4.4-INTERSTELLAR` → `v5.0`) & AI Development Transparency

`v4.4-INTERSTELLAR` *(FINAL)* is the stable, hardened 2-container core with full `v4.3` config auto-migration and forward-compatible `v5.0` schema (`window.QHUB` + `/api/qosmiq_hub/manifest`). **`v5.0`** preserves the exact visual system, 9-hub architecture, and manifest contract while scaling into the full modular production stack (MariaDB, Pi-hole v6, Glances hardware telemetry, Dishylink Starlink telemetry, local/cloud AI gateways with Assist/MCP, and Tailscale subnet routing).

> **Transparency Notice (Post-v4.4 AI-Assisted Development & Autonomous Stack Architecture):**
> Beyond version **`v4.4`**, artificial intelligence will be actively utilized to **develop, test, and maintain** future versions of QOSMIQ-HUB.
>
> The long-term architectural goal is to integrate dedicated **AI agent services** directly into the stack. Embedded via **Strata** and **Antigravity** to evolve QOSMIQ-HUB into a **self-contained, self-updating, and self-maintaining system**.
>
> All embedded inference, agent tooling, and automated maintenance pipelines are guided by and trained on **security-first and privacy-first principles**, preserving local ownership, zero telemetry leakage, and full user control over hardware and credentials.

---

## Support & Donations

If **QOSMIQ-HUB** saves you time or powers your homelab, consider supporting ongoing development toward **v5.0**:

[![PayPal](https://img.shields.io/badge/PayPal-paypal.me%2FiQuantum-00457C?style=for-the-badge&logo=paypal&logoColor=white)](https://paypal.me/iQuantum)

| Asset | Network | Address | Memo / Tag |
| :--- | :--- | :--- | :--- |
| **BTC** (Bitcoin) | Bitcoin Network | `3JNvWL6hSaF3kMVKydfRhfrt82wXDDcaBV` | — |
| **ETH** (Ethereum) | ERC-20 / ETH | `0x314523ca487b9BDf158c2072701bdCfA89AbB0e2` | — |
| **USDC** (USD Coin) | ERC-20 / ETH | `0x4cc71b7c65eF753B8f497EBFb87eae40739a29F3` | — |
| **XRP** (Ripple) | XRP Ledger | `rw2ciyaNshpHe7bCHo4bRWq6pqqynnWKQg` | **`4218899529`** *(Required)* |
| **DOGE** (Dogecoin) | Dogecoin Network | `DDVRVa3BcTAb2UC7mEEXmT3wJmViKGMsP7` | — |

> **XRP Transfers:** Always include Destination Tag / Memo **`4218899529`** when sending XRP.

---

## License

MIT License — Copyright (c) 2026 **CrYpTo-GlItCh (iO33)**. Free to copy, modify, and distribute with author credit and a copy of `LICENSE`.
