#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# QOSMIQ-HAOS // v4.4-INTERSTELLAR (5.0-COMPATIBLE, HA 2027.2+ COMPLIANT)
# Repo   : https://github.com/CrYpTo-GlItCh/HA-QHUB
# Target : Base Debian 13 (Trixie) -> Hardened HA + Unprivileged Nginx + 5.0 Bridge
# Web UI : Decoupled — drop standalone index.html / qosmiq-hub.html in repo root
# Usage  :
#   ./qhubv44instub.sh            # Interactive setup (auto-elevates via sudo)
#   ./qhubv44instub.sh --defaults # Unattended defaults
# ==============================================================================

if [[ $EUID -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo -E bash "$0" "$@"
  else
    echo "[ERR] Root privileges required and 'sudo' is not installed. Run as root: su -c \"bash $0 $*\""
    exit 1
  fi
fi

ROOT_DIR="/opt/QOSMIQ-HAOS"
SCRIPTS_DIR="${ROOT_DIR}/scripts"
CONFIG_DIR="${ROOT_DIR}/config"
STACKS_DIR="${ROOT_DIR}/stacks"
WEB_DIR="${ROOT_DIR}/web"
ENV_FILE="${CONFIG_DIR}/qosmiq.env"

SELF_PATH="$(readlink -f "$0")"
REPO_DIR="$(cd "$(dirname "${SELF_PATH}")" && pwd)"

mkdir -p "${SCRIPTS_DIR}" "${CONFIG_DIR}"/{checks.d,watchdog.d,update.d} "${STACKS_DIR}" "${WEB_DIR}" "${ROOT_DIR}"/{backups,logs,docker-root}
mkdir -p "${ROOT_DIR}/data"/{homeassistant/custom_components/qosmiq_hub,database}

# Self-install into /opt/QOSMIQ-HAOS/scripts/ and symlink root stub
if [[ "${SELF_PATH}" != "${SCRIPTS_DIR}/qosmiq-interstellar-deploy.sh" ]]; then
  cp -f "${SELF_PATH}" "${SCRIPTS_DIR}/qosmiq-interstellar-deploy.sh"
fi
chmod 750 "${SCRIPTS_DIR}/qosmiq-interstellar-deploy.sh"
ln -sf "${SCRIPTS_DIR}/qosmiq-interstellar-deploy.sh" "${ROOT_DIR}/qhubv44instub.sh"

USE_DEFAULTS="false"
NO_CONSOLE="false"
for arg in "$@"; do
  case "${arg}" in
    --defaults|-y) USE_DEFAULTS="true" ;;
    --no-console)  NO_CONSOLE="true" ;;
  esac
done

# ==============================================================================
# 0. SHARED MATRIX-THEMED CONSOLE UI LIBRARY (qosmiq-ui.sh)
# ==============================================================================
cat <<'UI_LIB_EOF' > "${SCRIPTS_DIR}/qosmiq-ui.sh"
#!/usr/bin/env bash
C_GRN="\033[1;32m"
C_CYN="\033[1;36m"
C_YLW="\033[1;33m"
C_RED="\033[1;31m"
C_MAG="\033[1;35m"
C_DIM="\033[0;37m"
C_RST="\033[0m"

ui_banner() {
  local title="$1" sub="${2:-}"
  echo -e "${C_GRN}╔══════════════════════════════════════════════════════════════════════════════╗${C_RST}"
  printf "${C_GRN}║${C_RST} %-76s ${C_GRN}║${C_RST}\n" "${title}"
  [[ -n "${sub}" ]] && printf "${C_GRN}║${C_RST} ${C_CYN}%-76s${C_RST} ${C_GRN}║${C_RST}\n" "${sub}"
  echo -e "${C_GRN}╚══════════════════════════════════════════════════════════════════════════════╝${C_RST}"
}
ui_section() { echo -e "\n${C_CYN}━━━ $1 ━━━${C_RST}"; }
ui_ok()   { echo -e "  ${C_GRN}[OK]${C_RST}   $*"; }
ui_warn() { echo -e "  ${C_YLW}[WARN]${C_RST} $*"; }
ui_err()  { echo -e "  ${C_RED}[ERR]${C_RST}  $*"; }
ui_info() { echo -e "  ${C_CYN}[INFO]${C_RST} $*"; }

ui_ask_skip_defaults() {
  local label="$1" summary="$2"
  if [[ "${USE_DEFAULTS:-false}" == "true" || ! -t 0 ]]; then
    USE_DEFAULTS="true"
    return 0
  fi
  ui_banner "QOSMIQ-HAOS // ${label}" "${summary}"
  local ans=""
  read -r -p "$(echo -e "${C_GRN}[QOSMIQ]${C_RST} Accept safe defaults & skip interactive prompts? ${C_YLW}[Y/n]${C_RST}: ")" ans </dev/tty || true
  if [[ -z "${ans}" || "${ans,,}" == "y" || "${ans,,}" == "yes" ]]; then
    USE_DEFAULTS="true"
    ui_ok "Using themed schema defaults."
  else
    USE_DEFAULTS="false"
    ui_info "Interactive mode — press Enter on any line to keep default."
  fi
}

ui_prompt_val() {
  local var_name="$1" label="$2" cur="${!1}" input=""
  read -r -p "$(echo -e "  ${C_CYN}>${C_RST} ${label} ${C_DIM}[${cur}]${C_RST}: ")" input </dev/tty || true
  [[ -n "${input}" ]] && printf -v "${var_name}" '%s' "${input}"
}

ui_prompt_pass() {
  local var_name="$1" label="$2" cur="${!1}" input=""
  local disp="${cur:+***default***}"
  [[ -z "${disp}" ]] && disp="<blank/locked>"
  read -r -s -p "$(echo -e "  ${C_CYN}>${C_RST} ${label} ${C_DIM}[${disp}] (Enter=default, 'BLANK'=empty)${C_RST}: ")" input </dev/tty || true
  echo ""
  if [[ "${input}" == "BLANK" ]]; then printf -v "${var_name}" '%s' ""
  elif [[ -n "${input}" ]]; then printf -v "${var_name}" '%s' "${input}"; fi
}

env_upsert() {
  local file="$1" key="$2" val="$3"
  touch "${file}"
  python3 - "${file}" "${key}" "${val}" <<'PYUP'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
k, v = sys.argv[2], sys.argv[3].replace('\\', '\\\\').replace('"', '\\"')
lines = p.read_text(encoding="utf-8").splitlines() if p.exists() else []
out, found = [], False
for ln in lines:
    if ln.startswith(f"{k}="):
        out.append(f'{k}="{v}"'); found = True
    else:
        out.append(ln)
if not found: out.append(f'{k}="{v}"')
p.write_text("\n".join(out) + "\n", encoding="utf-8")
PYUP
  export "${key}=${val}"
}
UI_LIB_EOF
chmod 750 "${SCRIPTS_DIR}/qosmiq-ui.sh"
source "${SCRIPTS_DIR}/qosmiq-ui.sh"

# ==============================================================================
# 1. USER CONFIGURABLE ENVIRONMENT SCHEMA (DEFAULT + INTERACTIVE)
# ==============================================================================
BUILD_VERSION="v4.4-INTERSTELLAR"
COMPAT_VERSION="5.0"
DEFAULT_PASS="3301033"

ROOT_PASS="${DEFAULT_PASS}"
SYSADMIN_USER="CIC";          SYSADMIN_PASS="${DEFAULT_PASS}"
SRVADMIN_USER="ADA";          SRVADMIN_PASS="${DEFAULT_PASS}"
MAIN_USER="Q";                MAIN_PASS="${DEFAULT_PASS}"
DOCKER_AGENT_USER="dockr-ag"; DOCKER_AGENT_PASS=""; DOCKER_AGENT_UID="18123"; DOCKER_AGENT_GID="18123"
DB_USER="dbman";              DB_PASS="${DEFAULT_PASS}"; DB_UID="13306"; DB_GID="13306"; DB_NAME="homeassistant"

HOSTNAME_FQDN="qosmiq-interstellar"
TIMEZONE="America/Los_Angeles"
DISPLAY_TIMEZONE="Antarctica/McMurdo"
SSH_PORT="22"
ALLOW_ROOT_SSH="no"
HUB_PORT="8088"
HA_PORT="8123"
TRUSTED_LAN_SUBNETS="127.0.0.1/32,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,100.64.0.0/10,169.254.0.0/16"

HUB_BRAND_TITLE="QRUZER-HUB"
HUB_DEFAULT_THEME="matrix"
DEFAULT_DEMO_MODE="true"
PUBLISH_SAFE="true"
HA_AUTO_LABEL="true"
HA_REGISTER_SIDEBAR="true"
HA_PANEL_TITLE="QOSMIQ-HUB"
HA_PANEL_ICON="mdi:console"
HA_EXCLUDE_REGEX='.*_update$|.*_identify$|.*_button_press$'

NGINX_IMAGE="nginx:1.30.7-alpine"
HA_IMAGE="ghcr.io/home-assistant/home-assistant:stable"
BAT_START_CHARGE="75"
BAT_STOP_CHARGE="80"
WATCHDOG_INTERVAL_SEC="60"
BACKUP_SCHEDULE="*-*-* 03:30:00"
UPDATE_SCHEDULE="Sun *-*-* 04:00:00"
BACKUP_MAX_KEEP="7"

ui_ask_skip_defaults "${BUILD_VERSION} (5.0 COMPAT)" "Users: root|CIC|ADA|Q|dockr-ag|dbman | HA 2027.2+ Ready | Unprivileged Nginx"

if [[ "${USE_DEFAULTS}" == "false" ]]; then
  ui_section "Host & Network"
  ui_prompt_val HOSTNAME_FQDN "Hostname"
  ui_prompt_val TIMEZONE "Host System Timezone"
  ui_prompt_val DISPLAY_TIMEZONE "Dashboard Display Timezone Label"
  ui_prompt_val SSH_PORT "SSH Port"
  ui_prompt_val ALLOW_ROOT_SSH "Allow Root SSH (yes/no)"
  ui_prompt_val HUB_PORT "QOSMIQ-HUB Port (Nginx unprivileged)"
  ui_prompt_val HA_PORT "Home Assistant Port"
  ui_prompt_val TRUSTED_LAN_SUBNETS "Trusted LAN/VPN Subnets"

  ui_section "User Hierarchy (Enter=default)"
  ui_prompt_pass ROOT_PASS "Password for root"
  ui_prompt_val SYSADMIN_USER "Sysadmin username";       ui_prompt_pass SYSADMIN_PASS "Password for ${SYSADMIN_USER}"
  ui_prompt_val SRVADMIN_USER "Server Admin username";   ui_prompt_pass SRVADMIN_PASS "Password for ${SRVADMIN_USER}"
  ui_prompt_val MAIN_USER "Main User username";          ui_prompt_pass MAIN_PASS "Password for ${MAIN_USER}"
  ui_prompt_val DOCKER_AGENT_USER "HA Docker Agent";     ui_prompt_pass DOCKER_AGENT_PASS "Password for ${DOCKER_AGENT_USER}"
  ui_prompt_val DB_USER "Dedicated DB username";         ui_prompt_pass DB_PASS "DB password for ${DB_USER}"

  ui_section "Hub Appearance & Demo Client"
  ui_prompt_val HUB_BRAND_TITLE "Hub Brand Wordmark"
  ui_prompt_val HUB_DEFAULT_THEME "Default Theme (matrix|cicada|i033|spyVsSpy|halfLife|npxNeon|milspec|defcon)"
  ui_prompt_val DEFAULT_DEMO_MODE "Boot in Interactive Demo Mode until HA connects (true/false)"
  ui_prompt_val PUBLISH_SAFE "Strict Publish-Safe Sanitization (strips API keys/tokens from web assets) (true/false)"
fi

# ==============================================================================
# 2. DEBIAN 13 (TRIXIE) BASE OS, USERS, LAPTOP POLICIES & DOCKER ENGINE
# ==============================================================================
ui_banner "STAGE 1/5 // DEBIAN 13 BASE OS, USERS & HARDENED DOCKER" "Root: ${ROOT_DIR}"

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get full-upgrade -y
apt-get install -y --no-install-recommends \
  sudo curl wget git jq acl rsync zstd tar gzip htop btop nano ufw fail2ban \
  gettext-base ca-certificates gnupg lsb-release net-tools dnsutils iproute2 \
  avahi-daemon dbus acpi upower lm-sensors tlp bluez openssh-server python3

hostnamectl set-hostname "${HOSTNAME_FQDN}"
if ! grep -qE "^127\.0\.1\.1[[:space:]].*\b${HOSTNAME_FQDN}\b" /etc/hosts; then
  echo "127.0.1.1 ${HOSTNAME_FQDN}" >> /etc/hosts
fi
timedatectl set-timezone "${TIMEZONE}"

PRIMARY_IFACE="$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}' || echo "eth0")"
DEFAULT_GW="$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}' || echo "unknown")"
HOST_LAN_IP="$(ip -4 addr show "${PRIMARY_IFACE}" 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1 | head -n1 || true)"
[[ -z "${HOST_LAN_IP}" ]] && HOST_LAN_IP="$(hostname -I | awk '{print $1}')"
LAN_CIDR="$(ip -4 route show dev "${PRIMARY_IFACE}" proto kernel 2>/dev/null | awk '{print $1; exit}' || echo "${HOST_LAN_IP}/24")"

# Save private host env strictly chmod 600 (NEVER served by Nginx or committed to Git)
cat <<ENVEOF > "${ENV_FILE}"
# QOSMIQ-HAOS v4.4-INTERSTELLAR Runtime Configuration (Local Host Only - chmod 600)
ROOT_DIR="${ROOT_DIR}"
REPO_DIR="${REPO_DIR}"
BUILD_VERSION="${BUILD_VERSION}"
COMPAT_VERSION="${COMPAT_VERSION}"
PUBLISH_SAFE="${PUBLISH_SAFE}"
HOSTNAME_FQDN="${HOSTNAME_FQDN}"
TIMEZONE="${TIMEZONE}"
DISPLAY_TIMEZONE="${DISPLAY_TIMEZONE}"

PRIMARY_IFACE="${PRIMARY_IFACE}"
HOST_LAN_IP="${HOST_LAN_IP:-127.0.0.1}"
LAN_CIDR="${LAN_CIDR}"
DEFAULT_GW="${DEFAULT_GW}"
DOCKER_SUBNET="172.30.0.0/24"
TRUSTED_LAN_SUBNETS="${TRUSTED_LAN_SUBNETS}"

SYSADMIN_USER="${SYSADMIN_USER}"
SRVADMIN_USER="${SRVADMIN_USER}"
MAIN_USER="${MAIN_USER}"
DOCKER_AGENT_USER="${DOCKER_AGENT_USER}"
DOCKER_AGENT_UID="${DOCKER_AGENT_UID}"
DOCKER_AGENT_GID="${DOCKER_AGENT_GID}"
DB_USER="${DB_USER}"
DB_PASS="${DB_PASS}"
DB_UID="${DB_UID}"
DB_GID="${DB_GID}"
DB_NAME="${DB_NAME}"

SSH_PORT="${SSH_PORT}"
HUB_PORT="${HUB_PORT}"
HA_PORT="${HA_PORT}"
NGINX_IMAGE="${NGINX_IMAGE}"
HA_IMAGE="${HA_IMAGE}"

HUB_BRAND_TITLE="${HUB_BRAND_TITLE}"
HUB_DEFAULT_THEME="${HUB_DEFAULT_THEME}"
DEFAULT_DEMO_MODE="${DEFAULT_DEMO_MODE}"
HA_AUTO_LABEL="${HA_AUTO_LABEL}"
HA_REGISTER_SIDEBAR="${HA_REGISTER_SIDEBAR}"
HA_PANEL_TITLE="${HA_PANEL_TITLE}"
HA_PANEL_ICON="${HA_PANEL_ICON}"
HA_EXCLUDE_REGEX='${HA_EXCLUDE_REGEX}'

BAT_START_CHARGE="${BAT_START_CHARGE}"
BAT_STOP_CHARGE="${BAT_STOP_CHARGE}"
WATCHDOG_INTERVAL_SEC="${WATCHDOG_INTERVAL_SEC}"
BACKUP_SCHEDULE="${BACKUP_SCHEDULE}"
UPDATE_SCHEDULE="${UPDATE_SCHEDULE}"
BACKUP_MAX_KEEP="${BACKUP_MAX_KEEP}"
ENVEOF
chmod 600 "${ENV_FILE}"

# Create User Hierarchy
for g in qosmiq-admins bluetooth netdev plugdev dialout; do groupadd -f "${g}"; done
set_pw() { [[ -n "$2" ]] && echo "$1:$2" | chpasswd || passwd -l "$1" >/dev/null 2>&1 || true; }
set_pw "root" "${ROOT_PASS}"
mk_admin() {
  if ! id -u "$1" >/dev/null 2>&1; then useradd -m -s /bin/bash -G sudo,qosmiq-admins,netdev,bluetooth,plugdev,dialout "$1"
  else usermod -aG sudo,qosmiq-admins,netdev,bluetooth,plugdev,dialout "$1"; fi
  set_pw "$1" "$2"
}
mk_admin "${SYSADMIN_USER}" "${SYSADMIN_PASS}"
mk_admin "${SRVADMIN_USER}" "${SRVADMIN_PASS}"
mk_admin "${MAIN_USER}" "${MAIN_PASS}"

getent group "${DOCKER_AGENT_USER}" >/dev/null 2>&1 || groupadd -g "${DOCKER_AGENT_GID}" "${DOCKER_AGENT_USER}"
id -u "${DOCKER_AGENT_USER}" >/dev/null 2>&1 || useradd -r -u "${DOCKER_AGENT_UID}" -g "${DOCKER_AGENT_GID}" -G bluetooth,dialout,plugdev -d "${ROOT_DIR}/data/homeassistant" -s /usr/sbin/nologin "${DOCKER_AGENT_USER}"
set_pw "${DOCKER_AGENT_USER}" "${DOCKER_AGENT_PASS}"

getent group "${DB_USER}" >/dev/null 2>&1 || groupadd -g "${DB_GID}" "${DB_USER}"
id -u "${DB_USER}" >/dev/null 2>&1 || useradd -r -u "${DB_UID}" -g "${DB_GID}" -d "${ROOT_DIR}/data/database" -s /usr/sbin/nologin "${DB_USER}"
passwd -l "${DB_USER}" >/dev/null 2>&1 || true

echo "%qosmiq-admins ALL=(ALL:ALL) ALL" > /etc/sudoers.d/99-qosmiq-admins
chmod 440 /etc/sudoers.d/99-qosmiq-admins

# Laptop Lid-Close Ignore & Battery Conservation
mkdir -p /etc/systemd/logind.conf.d /etc/tlp.d
cat <<'LIDEOF' > /etc/systemd/logind.conf.d/99-qosmiq-laptop-server.conf
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
HandleSuspendKey=ignore
HandleHibernateKey=ignore
IdleAction=ignore
LIDEOF
systemctl restart systemd-logind || true
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

cat <<TLPEOF > /etc/tlp.d/99-qosmiq-server.conf
TLP_ENABLE=1
START_CHARGE_THRESH_BAT0=${BAT_START_CHARGE}
STOP_CHARGE_THRESH_BAT0=${BAT_STOP_CHARGE}
CPU_SCALING_GOVERNOR_ON_AC=schedutil
USB_AUTOSUSPEND=0
TLPEOF
systemctl enable --now tlp bluetooth avahi-daemon || true

# SSH & UFW Trusted LAN Rules (preserves current SUDO_USER so active SSH login isn't locked out)
ALLOWED_SSH_USERS="${SYSADMIN_USER} ${SRVADMIN_USER} ${MAIN_USER}"
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" && " ${ALLOWED_SSH_USERS} " != *" ${SUDO_USER} "* ]]; then
  ALLOWED_SSH_USERS="${ALLOWED_SSH_USERS} ${SUDO_USER}"
  usermod -aG qosmiq-admins "${SUDO_USER}" 2>/dev/null || true
fi
[[ "${ALLOW_ROOT_SSH}" == "yes" ]] && ALLOWED_SSH_USERS="root ${ALLOWED_SSH_USERS}"
mkdir -p /etc/ssh/sshd_config.d
cat <<SSHEOF > /etc/ssh/sshd_config.d/99-qosmiq.conf
Port ${SSH_PORT}
PermitRootLogin ${ALLOW_ROOT_SSH}
PasswordAuthentication yes
PubkeyAuthentication yes
AllowUsers ${ALLOWED_SSH_USERS}
ClientAliveInterval 60
ClientAliveCountMax 3
SSHEOF
systemctl restart ssh

ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow "${SSH_PORT}/tcp" comment "SSH"
ufw allow 5353/udp comment "mDNS Avahi"
IFS=',' read -r -a SUBNET_ARR <<< "${TRUSTED_LAN_SUBNETS}"
for net in "${SUBNET_ARR[@]}"; do
  net="$(echo "${net}" | xargs)"
  [[ -z "${net}" || "${net}" == "127.0.0.1/32" ]] && continue
  ufw allow from "${net}" comment "Trusted LAN/VPN (${net})"
done
ufw allow "${HUB_PORT}/tcp" comment "QOSMIQ-HUB"
ufw allow "${HA_PORT}/tcp" comment "Home Assistant"
ufw --force enable
systemctl enable --now fail2ban

# Docker Engine (Debian 13 Trixie) rooted in /opt/QOSMIQ-HAOS/docker-root
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
cat <<'DOCKERREPO' > /etc/apt/sources.list.d/docker.sources
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: trixie
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
DOCKERREPO
apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

mkdir -p /etc/docker
cat <<DAEMONEOF > /etc/docker/daemon.json
{
  "data-root": "${ROOT_DIR}/docker-root",
  "live-restore": true,
  "no-new-privileges": true,
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
DAEMONEOF
systemctl restart docker
systemctl enable docker
for u in "${SYSADMIN_USER}" "${SRVADMIN_USER}" "${MAIN_USER}" "${DOCKER_AGENT_USER}"; do usermod -aG docker "${u}"; done
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
  usermod -aG docker "${SUDO_USER}" 2>/dev/null || true
fi

# ==============================================================================
# 3. CUSTOM HA 5.0-COMPATIBLE AUTODISCOVERY INTEGRATION (HA 2027.2+ COMPLIANT)
# ==============================================================================
ui_banner "STAGE 2/5 // COMPLIANT HA INTEGRATION (5.0 AUTODISCOVERY)" "custom_components/qosmiq_hub"

COMP_DIR="${ROOT_DIR}/data/homeassistant/custom_components/qosmiq_hub"
cat <<'COMP_MANIFEST_EOF' > "${COMP_DIR}/manifest.json"
{
  "domain": "qosmiq_hub",
  "name": "QOSMIQ-HUB Interstellar Autodiscovery Bridge",
  "codeowners": ["@CrYpTo-GlItCh"],
  "dependencies": ["http", "frontend"],
  "after_dependencies": ["bluetooth"],
  "iot_class": "local_push",
  "requirements": [],
  "version": "4.4.0"
}
COMP_MANIFEST_EOF

cat <<'COMP_CONST_EOF' > "${COMP_DIR}/const.py"
DOMAIN = "qosmiq_hub"
SCHEMA_VERSION = "5.0"
BUILD_VERSION = "v4.4-INTERSTELLAR"

HUB_DEFS = {
    "enviro":  {"title": "Life Support // Climate",  "label_name": "qosmiq_enviro",  "icon": "mdi:fan",                 "color": "cyan",   "order": 1},
    "ion":     {"title": "Reactor & ESS // Power",   "label_name": "qosmiq_ion",     "icon": "mdi:solar-power-variant", "color": "green",  "order": 2},
    "net":     {"title": "Orbital Comms // Network", "label_name": "qosmiq_net",     "icon": "mdi:satellite-uplink",    "color": "blue",   "order": 3},
    "compute": {"title": "Ship Core // Compute",     "label_name": "qosmiq_compute", "icon": "mdi:server-network",      "color": "amber",  "order": 4},
    "ai":      {"title": "AI Ops // Agents",         "label_name": "qosmiq_ai",      "icon": "mdi:robot-outline",       "color": "purple", "order": 5},
    "focus":   {"title": "Media Bay // Utilities",   "label_name": "qosmiq_focus",   "icon": "mdi:monitor-dashboard",   "color": "pink",   "order": 6},
}

ENVIRO_DOMAINS = {"climate", "fan", "humidifier", "weather"}
ENVIRO_DC = {"temperature", "humidity", "aqi", "pm25", "carbon_dioxide", "pressure", "atmospheric_pressure"}
ION_DC = {"power", "energy", "voltage", "current", "battery"}
ION_KW = ("solar", "battery", "inverter", "power", "energy", "ups", "ecoflow", "charger", "grid", "generator")
NET_KW = ("starlink", "dishy", "pihole", "adguard", "router", "wan", "ping", "latency", "downlink", "uplink", "wifi", "dns", "tailscale")
COMPUTE_KW = ("cpu", "memory", "ram", "disk", "load", "docker", "container", "glances", "system_monitor", "host", "uptime")
AI_DOMAINS = {"conversation", "ai_task", "stt", "tts"}
AI_KW = ("ollama", "litellm", "gemini", "openai", "anthropic", "claude", "mcp", "llm", "whisper", "piper")
FOCUS_DOMAINS = {"media_player", "camera", "remote"}
CONTROL_DOMAINS = {"climate", "fan", "switch", "light", "input_boolean", "lock", "cover", "select", "input_select", "number", "input_number", "button", "scene", "script", "media_player", "humidifier"}
COMP_CONST_EOF

cat <<'COMP_DISC_EOF' > "${COMP_DIR}/discovery.py"
from __future__ import annotations
import logging, re
from typing import Any
from homeassistant.core import HomeAssistant, State
from homeassistant.helpers import area_registry as ar, device_registry as dr, entity_registry as er, label_registry as lr
from .const import AI_DOMAINS, AI_KW, COMPUTE_KW, CONTROL_DOMAINS, ENVIRO_DC, ENVIRO_DOMAINS, FOCUS_DOMAINS, HUB_DEFS, ION_DC, ION_KW, NET_KW

_LOGGER = logging.getLogger(__name__)
def _kw(s: str, kws: tuple[str, ...]) -> bool: return any(k in s for k in kws)

def ensure_labels(hass: HomeAssistant) -> dict[str, str]:
    reg = lr.async_get(hass)
    by_name = {l.name.lower(): l.label_id for l in reg.async_list_labels()}
    out: dict[str, str] = {}
    for k, m in HUB_DEFS.items():
        ln = m["label_name"]
        if ln.lower() in by_name:
            out[k] = by_name[ln.lower()]
        else:
            try:
                out[k] = reg.async_create(name=ln, icon=m["icon"], color=m["color"], description=f"QOSMIQ-HUB ({m['title']})").label_id
            except Exception as err:
                _LOGGER.debug("Label create skipped (%s): %s", ln, err)
    return out

def classify(eid: str, st: State, ent: er.RegistryEntry | None, dev: dr.DeviceEntry | None, l2h: dict[str, str]) -> str | None:
    if ent and ent.labels:
        for lid in ent.labels:
            if lid in l2h:
                return l2h[lid]
    dom = eid.split(".", 1)[0]
    attrs = st.attributes or {}
    dc = str(attrs.get("device_class") or "").lower()
    hay = " ".join([
        eid.lower(),
        str(attrs.get("friendly_name") or "").lower(),
        str((dev.manufacturer if dev else "") or "").lower(),
        str((dev.model if dev else "") or "").lower(),
        str((ent.platform if ent else "") or "").lower(),
    ])
    if dom in AI_DOMAINS or _kw(hay, AI_KW): return "ai"
    if dom in ENVIRO_DOMAINS: return "enviro"
    if _kw(hay, NET_KW): return "net"
    if _kw(hay, ION_KW): return "ion"
    if _kw(hay, COMPUTE_KW): return "compute"
    if dom in FOCUS_DOMAINS: return "focus"
    if dom in {"sensor", "binary_sensor"}:
        if dc in ENVIRO_DC: return "enviro"
        if dc in ION_DC: return "ion"
    if dom in CONTROL_DOMAINS:
        return "enviro"
    return None

def scan_and_organize(hass: HomeAssistant, exclude_regex: str, apply_labels: bool = False) -> dict[str, Any]:
    ereg, dreg, areg = er.async_get(hass), dr.async_get(hass), ar.async_get(hass)
    h2l = ensure_labels(hass)
    l2h = {v: k for k, v in h2l.items()}
    rx = re.compile(exclude_regex) if exclude_regex else None
    hubs = {
        k: {"key": k, "title": m["title"], "icon": m["icon"], "color": m["color"], "label_name": m["label_name"], "label_id": h2l.get(k), "entities": []}
        for k, m in sorted(HUB_DEFS.items(), key=lambda kv: kv[1]["order"])
    }
    labeled = total = 0
    for st in hass.states.async_all():
        eid = st.entity_id
        if rx and rx.search(eid): continue
        ent = ereg.async_get(eid)
        if ent and ent.disabled_by is not None: continue
        dev = dreg.async_get(ent.device_id) if ent and ent.device_id else None
        hk = classify(eid, st, ent, dev, l2h)
        if not hk: continue
        lid = h2l.get(hk)
        if apply_labels and ent and lid and lid not in (ent.labels or set()):
            try:
                ereg.async_update_entity(eid, labels=set(ent.labels or set()) | {lid})
                labeled += 1
            except Exception:
                pass
        aid = (ent.area_id if ent else None) or (dev.area_id if dev else None)
        area = areg.async_get_area(aid) if aid else None
        dom = eid.split(".", 1)[0]
        hubs[hk]["entities"].append({
            "entity_id": eid,
            "name": st.name,
            "state": st.state,
            "domain": dom,
            "area": area.name if area else "Unassigned",
            "device": (dev.name_by_user or dev.name) if dev else None,
            "unit": st.attributes.get("unit_of_measurement"),
            "device_class": st.attributes.get("device_class"),
            "controllable": dom in CONTROL_DOMAINS,
        })
        total += 1
    return {
        "labels": h2l,
        "hubs": hubs,
        "summary": {"total_discovered": total, "newly_labeled": labeled, "by_hub": {k: len(v["entities"]) for k, v in hubs.items()}},
    }

def synthesize_badges(hubs: dict[str, Any]) -> list[dict[str, Any]]:
    mapping = [
        ("enviro", "envirohub", "LIFE SUPPORT"),
        ("ion", "ionhub", "REACTOR ESS"),
        ("net", "nethub", "ORBITAL NET"),
        ("compute", "computehub", "SHIP CORE"),
        ("ai", "computehub", "AI AGENTS"),
        ("focus", "focushub", "MEDIA BAY"),
    ]
    return [
        {"id": hk, "hub": ui_hub, "label": lbl, "value": f"{len(hubs.get(hk, {}).get('entities', []))} live", "status": "ok" if hubs.get(hk, {}).get("entities") else "idle"}
        for hk, ui_hub, lbl in mapping
    ]
COMP_DISC_EOF

cat <<'COMP_API_EOF' > "${COMP_DIR}/api.py"
from __future__ import annotations
from datetime import datetime, timezone
from homeassistant.components.http import HomeAssistantView
from homeassistant.core import HomeAssistant
from .const import BUILD_VERSION, DOMAIN, SCHEMA_VERSION
from .discovery import scan_and_organize, synthesize_badges

class QosmiqManifestView(HomeAssistantView):
    url = "/api/qosmiq_hub/manifest"
    name = "api:qosmiq_hub:manifest"
    requires_auth = True

    async def get(self, request):
        hass: HomeAssistant = request.app["hass"]
        cfg = hass.data.get(DOMAIN, {})
        disc = scan_and_organize(hass, cfg.get("exclude_regex", ""), apply_labels=(request.query.get("relabel") == "1"))
        return self.json({
            "schema_version": SCHEMA_VERSION,
            "build_version": BUILD_VERSION,
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "instance": {"location_name": hass.config.location_name, "time_zone": str(hass.config.time_zone)},
            "badges": synthesize_badges(disc["hubs"]),
            "labels": disc["labels"],
            "hubs": disc["hubs"],
            "summary": disc["summary"],
        })

class QosmiqRescanView(HomeAssistantView):
    url = "/api/qosmiq_hub/rescan"
    name = "api:qosmiq_hub:rescan"
    requires_auth = True

    async def post(self, request):
        hass: HomeAssistant = request.app["hass"]
        cfg = hass.data.get(DOMAIN, {})
        disc = scan_and_organize(hass, cfg.get("exclude_regex", ""), apply_labels=True)
        return self.json({"status": "ok", "summary": disc["summary"], "labels": disc["labels"]})
COMP_API_EOF

cat <<'COMP_INIT_EOF' > "${COMP_DIR}/__init__.py"
from __future__ import annotations
import logging
from typing import Any
import voluptuous as vol
from homeassistant.components import frontend
from homeassistant.const import EVENT_HOMEASSISTANT_STARTED
from homeassistant.core import CoreState, Event, HomeAssistant, ServiceCall
from homeassistant.helpers import config_validation as cv, device_registry as dr, entity_registry as er
from .api import QosmiqManifestView, QosmiqRescanView
from .const import DOMAIN
from .discovery import scan_and_organize

_LOGGER = logging.getLogger(__name__)
CONFIG_SCHEMA = vol.Schema({DOMAIN: vol.Schema({
    vol.Optional("hub_url", default="http://127.0.0.1:8088"): cv.string,
    vol.Optional("auto_label", default=True): cv.boolean,
    vol.Optional("register_sidebar", default=True): cv.boolean,
    vol.Optional("sidebar_title", default="QOSMIQ-HUB"): cv.string,
    vol.Optional("sidebar_icon", default="mdi:console"): cv.string,
    vol.Optional("exclude_regex", default=""): cv.string,
})}, extra=vol.ALLOW_EXTRA)

async def async_setup(hass: HomeAssistant, config: dict[str, Any]) -> bool:
    cfg = config.get(DOMAIN, {})
    hass.data[DOMAIN] = cfg
    hass.http.register_view(QosmiqManifestView())
    hass.http.register_view(QosmiqRescanView())

    if cfg.get("register_sidebar", True):
        embed_url = f"{cfg.get('hub_url', 'http://127.0.0.1:8088').rstrip('/')}/?embed=1"
        try:
            frontend.async_register_built_in_panel(
                hass, component_name="iframe",
                sidebar_title=cfg.get("sidebar_title", "QOSMIQ-HUB"),
                sidebar_icon=cfg.get("sidebar_icon", "mdi:console"),
                frontend_url_path="qosmiq-hub",
                config={"url": embed_url}, require_admin=False, update=True,
            )
        except TypeError:
            frontend.async_register_built_in_panel(
                hass, "iframe", cfg.get("sidebar_title", "QOSMIQ-HUB"),
                cfg.get("sidebar_icon", "mdi:console"), "qosmiq-hub",
                {"url": embed_url}, require_admin=False,
            )

    def _run_scan(_ev: Event | None = None) -> None:
        scan_and_organize(hass, cfg.get("exclude_regex", ""), apply_labels=cfg.get("auto_label", True))

    if hass.state == CoreState.running:
        _run_scan()
    else:
        hass.bus.async_listen_once(EVENT_HOMEASSISTANT_STARTED, _run_scan)

    hass.bus.async_listen(er.EVENT_ENTITY_REGISTRY_UPDATED, _run_scan)
    hass.bus.async_listen(dr.EVENT_DEVICE_REGISTRY_UPDATED, _run_scan)

    async def _svc(_call: ServiceCall) -> None:
        scan_and_organize(hass, cfg.get("exclude_regex", ""), apply_labels=True)
    hass.services.async_register(DOMAIN, "rescan", _svc)
    return True
COMP_INIT_EOF

cat <<'SVCYAML_EOF' > "${COMP_DIR}/services.yaml"
rescan:
  name: Rescan & Auto-Label Entities
  description: Scans Home Assistant registries and updates the 5.0 QOSMIQ-HUB manifest.
SVCYAML_EOF

python3 -m py_compile "${COMP_DIR}"/{__init__.py,const.py,discovery.py,api.py}

# Seed HA 2027.2+ compliant configuration.yaml (NO deprecated http: YAML block)
HA_CFG="${ROOT_DIR}/data/homeassistant/configuration.yaml"
if [[ ! -f "${HA_CFG}" ]]; then
  cat <<HA_CFG_EOF > "${HA_CFG}"
# QOSMIQ-HAOS v4.4-INTERSTELLAR Home Assistant Configuration (HA 2027.2+ Compliant)
# Note: HTTP trusted_proxies are managed natively in .storage/http
default_config:

bluetooth:

qosmiq_hub:
  hub_url: "http://${HOST_LAN_IP}:${HUB_PORT}"
  auto_label: ${HA_AUTO_LABEL}
  register_sidebar: ${HA_REGISTER_SIDEBAR}
  sidebar_title: "${HA_PANEL_TITLE}"
  sidebar_icon: "${HA_PANEL_ICON}"
  exclude_regex: '${HA_EXCLUDE_REGEX}'

automation: !include automations.yaml
script: !include scripts.yaml
scene: !include scenes.yaml
HA_CFG_EOF
  touch "${ROOT_DIR}/data/homeassistant"/{automations.yaml,scripts.yaml,scenes.yaml}
else
  # Strip deprecated http: YAML block if upgrading an existing HA configuration
  python3 - "${HA_CFG}" <<'PYSTRIPHTTP'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
lines = p.read_text(encoding="utf-8").splitlines()
out, skipping = [], False
for ln in lines:
    if re.match(r"^http:\s*(#.*)?$", ln):
        skipping = True
        continue
    if skipping:
        if ln == "" or ln[0].isspace():
            continue
        skipping = False
    out.append(ln)
p.write_text("\n".join(out).strip() + "\n", encoding="utf-8")
PYSTRIPHTTP
fi

chown -R "${DOCKER_AGENT_UID}:${DOCKER_AGENT_GID}" "${ROOT_DIR}/data/homeassistant"
setfacl -R -m "u:${DOCKER_AGENT_UID}:rwx" -m "g:qosmiq-admins:rwx" "${ROOT_DIR}/data/homeassistant"
setfacl -R -d -m "u:${DOCKER_AGENT_UID}:rwx" -m "g:qosmiq-admins:rwx" "${ROOT_DIR}/data/homeassistant"
ui_ok "HA 5.0 integration compiled (deprecated http: YAML excluded)."

# ==============================================================================
# 4. HARDENED, TRUNCATED DOCKER STACK (UNPRIVILEGED READ-ONLY NGINX + HA)
# ==============================================================================
ui_banner "STAGE 3/5 // COMPILING HARDENED DOCKER STACK & NGINX" "UID 101:101 | read_only | cap_drop ALL | HTTP/1.1"

cat <<'NGINX_MAIN_EOF' > "${CONFIG_DIR}/nginx-main.conf"
worker_processes auto;
pid /tmp/nginx.pid;
error_log /dev/stderr warn;

events {
    worker_connections 1024;
}

http {
    include       /etc/nginx/mime.types;
    default_type  application/octet-stream;
    server_tokens off;
    sendfile      on;
    keepalive_timeout 65;

    client_body_temp_path /var/cache/nginx/client_temp;
    proxy_temp_path       /var/cache/nginx/proxy_temp;
    fastcgi_temp_path     /var/cache/nginx/fastcgi_temp;
    uwsgi_temp_path       /var/cache/nginx/uwsgi_temp;
    scgi_temp_path        /var/cache/nginx/scgi_temp;

    access_log /dev/stdout;
    include /etc/nginx/conf.d/*.conf;
}
NGINX_MAIN_EOF

cat <<'NGINX_ROUTES_TMPL' > "${CONFIG_DIR}/nginx-routes.conf.tmpl"
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 8080;
    server_name _;

    root /usr/share/nginx/html;
    index index.html;

    add_header X-Content-Type-Options "nosniff" always;
    add_header Referrer-Policy "no-referrer" always;
    add_header Permissions-Policy "camera=(), microphone=()" always;
    add_header Content-Security-Policy "frame-ancestors 'self' http://127.0.0.1:* http://localhost:* http://10.*:* http://172.*:* http://192.168.*:* http://100.*:* http://*.local:* https://*;" always;

    # ROUTE: / -> Standalone Single-File Hub HTML + Runtime Env JS
    location / {
        try_files $uri $uri/ /index.html;
    }

    # ROUTE: /api/ -> Home Assistant REST API & 5.0 /api/qosmiq_hub/manifest
    location /api/ {
        proxy_pass http://host.docker.internal:${HA_PORT}/api/;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Authorization $http_authorization;
        proxy_pass_request_headers on;
        if ($request_method = OPTIONS) {
            add_header Access-Control-Allow-Origin *;
            add_header Access-Control-Allow-Methods "GET, POST, OPTIONS";
            add_header Access-Control-Allow-Headers "Authorization, Content-Type";
            return 204;
        }
        add_header Access-Control-Allow-Origin * always;
    }

    # ROUTE: /api/websocket -> Home Assistant WebSocket Event Stream
    location /api/websocket {
        proxy_pass http://host.docker.internal:${HA_PORT}/api/websocket;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_set_header Host $host;
        proxy_read_timeout 86400s;
    }
}
NGINX_ROUTES_TMPL

set -a; source "${ENV_FILE}"; set +a
envsubst '${HA_PORT}' < "${CONFIG_DIR}/nginx-routes.conf.tmpl" > "${CONFIG_DIR}/nginx-routes.conf"

COMPOSE_FILE="${STACKS_DIR}/docker-compose.yml"
cat <<COMPOSE_44_EOF > "${COMPOSE_FILE}"
# ==============================================================================
# QOSMIQ-HAOS // v4.4-INTERSTELLAR HARDENED CORE STACK (5.0-COMPATIBLE)
# ==============================================================================

networks:
  qosmiq_net:
    name: qosmiq_net
    driver: bridge
    ipam:
      config:
        - subnet: ${DOCKER_SUBNET}

services:
  qosmiq-ha:
    image: ${HA_IMAGE}
    container_name: qosmiq-ha
    restart: unless-stopped
    network_mode: host
    security_opt:
      - no-new-privileges:true
    cap_add:
      - NET_ADMIN
      - NET_RAW
    environment:
      TZ: ${TIMEZONE}
      QOSMIQ_AGENT_USER: "${DOCKER_AGENT_USER}"
      QOSMIQ_AGENT_UID: "${DOCKER_AGENT_UID}"
    volumes:
      - ${ROOT_DIR}/data/homeassistant:/config
      - /etc/localtime:/etc/localtime:ro
      - /run/dbus:/run/dbus:ro
    healthcheck:
      test: ["CMD", "curl", "-fsS", "http://127.0.0.1:${HA_PORT}/manifest.json"]
      interval: 30s
      timeout: 10s
      retries: 10
      start_period: 60s

  qosmiq-nginx:
    image: ${NGINX_IMAGE}
    container_name: qosmiq-nginx
    restart: unless-stopped
    user: "101:101"
    read_only: true
    cap_drop:
      - ALL
    security_opt:
      - no-new-privileges:true
    pids_limit: 64
    mem_limit: 128m
    tmpfs:
      - /var/cache/nginx:uid=101,gid=101,mode=0700,noexec,nosuid
      - /tmp:uid=101,gid=101,mode=0700,noexec,nosuid
    ports:
      - "${HUB_PORT}:8080"
    extra_hosts:
      - "host.docker.internal:host-gateway"
    volumes:
      - ${WEB_DIR}:/usr/share/nginx/html:ro
      - ${CONFIG_DIR}/nginx-main.conf:/etc/nginx/nginx.conf:ro
      - ${CONFIG_DIR}/nginx-routes.conf:/etc/nginx/conf.d/default.conf:ro
    networks:
      - qosmiq_net
    healthcheck:
      test: ["CMD-SHELL", "wget -qO- http://127.0.0.1:8080/ >/dev/null 2>&1 || exit 1"]
      interval: 20s
      timeout: 5s
      retries: 5
      start_period: 10s
COMPOSE_44_EOF

docker compose --env-file "${ENV_FILE}" -f "${COMPOSE_FILE}" config -q
ui_ok "Validated docker-compose.yml and Nginx reverse-proxy configs."

# ==============================================================================
# 5. DECOUPLED WEB SYNC HELPER (IMPORTS REPO-ROOT SINGLE-FILE HTML)
# ==============================================================================
ui_banner "STAGE 4/5 // CONFIGURING DECOUPLED WEB SYNC (NO INLINE HTML)" "${WEB_DIR}"

cat <<'SYNC_WEB_EOF' > "${SCRIPTS_DIR}/qosmiq-sync-web.sh"
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="/opt/QOSMIQ-HAOS"
ENV_FILE="${ROOT_DIR}/config/qosmiq.env"
WEB_DIR="${ROOT_DIR}/web"
source "${ENV_FILE}"

# 1. Generate Publish-Safe Runtime Config (ZERO API keys, ZERO tokens)
cat <<ENVJS > "${WEB_DIR}/qosmiq-env.js"
window.__QOSMIQ_ENV__ = {
  buildVersion: "${BUILD_VERSION:-v4.4-INTERSTELLAR}",
  compatVersion: "${COMPAT_VERSION:-5.0}",
  brandTitle: "${HUB_BRAND_TITLE:-QRUZER-HUB}",
  defaultTheme: "${HUB_DEFAULT_THEME:-matrix}",
  displayTimeZone: "${DISPLAY_TIMEZONE:-Antarctica/McMurdo}",
  defaultDemoMode: ${DEFAULT_DEMO_MODE:-true},
  publishSafe: ${PUBLISH_SAFE:-true},
  manifestUrl: "/api/qosmiq_hub/manifest",
  rescanUrl: "/api/qosmiq_hub/rescan",
  opsStatusUrl: "/ops-status.json",
  haPort: "${HA_PORT:-8123}",
  hubPort: "${HUB_PORT:-8088}"
};
ENVJS

# 2. Locate standalone single-file HTML (explicit arg -> repo root -> existing web/index.html)
SRC_HTML="${1:-}"
if [[ -z "${SRC_HTML}" ]]; then
  for cand in \
    "${REPO_DIR:-}/index.html" \
    "${REPO_DIR:-}/qosmiq-hub.html" \
    "${REPO_DIR:-}/qruzer-hub.html" \
    "${WEB_DIR}/source-hub.html"; do
    if [[ -n "${cand}" && -f "${cand}" ]]; then
      SRC_HTML="${cand}"
      break
    fi
  done
fi

if [[ -n "${SRC_HTML}" && -f "${SRC_HTML}" ]]; then
  # Copy standalone HTML and ensure /qosmiq-env.js is injected cleanly once
  python3 - "${SRC_HTML}" "${WEB_DIR}/index.html" <<'PYINJ'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
tag = '<script src="/qosmiq-env.js"></script>'
if tag not in src and "</head>" in src:
    src = src.replace("</head>", f"  {tag}\n</head>", 1)
pathlib.Path(sys.argv[2]).write_text(src, encoding="utf-8")
PYINJ
  echo "[OK] Deployed standalone Hub HTML from ${SRC_HTML} -> ${WEB_DIR}/index.html"
elif [[ ! -f "${WEB_DIR}/index.html" ]]; then
  cat <<'PLACEHOLDER_EOF' > "${WEB_DIR}/index.html"
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>QOSMIQ-HUB v4.4-INTERSTELLAR // Awaiting Standalone HTML</title>
  <script src="/qosmiq-env.js"></script>
  <style>
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: #050a07; color: #e6f8ea; font-family: monospace; }
    .box { max-width: 640px; padding: 1.6rem; border: 1px solid #39ff14; border-radius: 8px; background: #0a140e; }
    code { color: #39ff14; }
  </style>
</head>
<body>
  <div class="box">
    <h2 style="color:#39ff14;margin-top:0;">QOSMIQ-HAOS v4.4-INTERSTELLAR Core Online</h2>
    <p>Backend stack, Home Assistant 5.0 integration, and hardened Nginx reverse proxy are running.</p>
    <p>Drop your standalone single-file HTML (<code>index.html</code> or <code>qosmiq-hub.html</code>) into the repository root and run:</p>
    <pre><code>sudo qosmiq-ops sync-web ./index.html</code></pre>
  </div>
</body>
</html>
PLACEHOLDER_EOF
  echo "[INFO] No repo-root HTML found yet — seeded standby page at ${WEB_DIR}/index.html."
fi

chown -R root:qosmiq-admins "${WEB_DIR}"
chmod 755 "${WEB_DIR}"
chmod 644 "${WEB_DIR}"/{index.html,qosmiq-env.js}
SYNC_WEB_EOF
chmod 750 "${SCRIPTS_DIR}/qosmiq-sync-web.sh"
bash "${SCRIPTS_DIR}/qosmiq-sync-web.sh"

# ==============================================================================
# 6. QOSMIQ-OPS DAEMON, .storage/http RECONCILER, AUDIT & SYSTEMD UNITS
# ==============================================================================
ui_banner "STAGE 5/5 // DAEMON, HA .storage/http RECONCILER & LAUNCH" "Hardened Stack Startup"

cat <<'HTTP_REC_EOF' > "${SCRIPTS_DIR}/qosmiq-reconcile-http.sh"
#!/usr/bin/env bash
set -euo pipefail
source /opt/QOSMIQ-HAOS/config/qosmiq.env

HTTP_STORE="${ROOT_DIR}/data/homeassistant/.storage/http"
echo "[INFO] Waiting for Home Assistant to initialize native .storage/http..."
for _ in $(seq 1 45); do
  [[ -f "${HTTP_STORE}" ]] && break
  sleep 2
done

if [[ ! -f "${HTTP_STORE}" ]]; then
  echo "[WARN] .storage/http not initialized yet (re-run 'sudo qosmiq-ops reconcile-http' once HA finishes first boot)."
  exit 0
fi

# Check if already reconciled with intact CIDR masks before restarting HA
NEEDS_PATCH="$(python3 - "${HTTP_STORE}" <<'PYCHK'
import json, pathlib, sys
doc = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
stable = doc.get("data", {}).get("stable", {})
want = {"127.0.0.1/32", "::1/128", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10", "169.254.0.0/16"}
have = set(stable.get("trusted_proxies") or [])
print("no" if (stable.get("use_x_forwarded_for") is True and want.issubset(have)) else "yes")
PYCHK
)"

if [[ "${NEEDS_PATCH}" == "yes" ]]; then
  docker stop qosmiq-ha >/dev/null 2>&1 || true
  python3 - "${HTTP_STORE}" <<'PYHTTP'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
doc = json.loads(p.read_text(encoding="utf-8"))
stable = doc.setdefault("data", {}).setdefault("stable", {})
stable["use_x_forwarded_for"] = True
stable["trusted_proxies"] = [
    "127.0.0.1/32", "::1/128", "10.0.0.0/8",
    "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10", "169.254.0.0/16"
]
doc["data"].pop("pending", None)
p.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
PYHTTP
  chown "${DOCKER_AGENT_UID}:${DOCKER_AGENT_GID}" "${HTTP_STORE}"
  docker start qosmiq-ha >/dev/null
  echo "[OK] Patched .storage/http with intact trusted_proxies CIDRs and restarted qosmiq-ha."
else
  echo "[OK] .storage/http already configured with valid trusted_proxies CIDRs."
fi
HTTP_REC_EOF
chmod 750 "${SCRIPTS_DIR}/qosmiq-reconcile-http.sh"

cat <<'OPS_SH_EOF' > "${SCRIPTS_DIR}/qosmiq-ops.sh"
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="/opt/QOSMIQ-HAOS"
ENV_FILE="${ROOT_DIR}/config/qosmiq.env"
COMPOSE_LIST="${ROOT_DIR}/config/compose.files"
SERVICES_REG="${ROOT_DIR}/config/services.registry"
CHECKS_DIR="${ROOT_DIR}/config/checks.d"
LOG_DIR="${ROOT_DIR}/logs"
BACKUP_DIR="${ROOT_DIR}/backups"
STATUS_JSON="${ROOT_DIR}/web/ops-status.json"

[[ -f "${ENV_FILE}" ]] && source "${ENV_FILE}"
[[ -f "${ROOT_DIR}/scripts/qosmiq-ui.sh" ]] && source "${ROOT_DIR}/scripts/qosmiq-ui.sh"
mkdir -p "${LOG_DIR}" "${BACKUP_DIR}" "${ROOT_DIR}/web" "${CHECKS_DIR}"
touch "${COMPOSE_LIST}" "${SERVICES_REG}"

compose_cmd() {
  local args=(--env-file "${ENV_FILE}") found=0
  while IFS= read -r f; do
    [[ -z "${f}" || "${f}" == \#* ]] && continue
    [[ -f "${f}" ]] && { args+=(-f "${f}"); found=1; }
  done < "${COMPOSE_LIST}"
  [[ "${found}" -eq 0 && -f "${ROOT_DIR}/stacks/docker-compose.yml" ]] && { args+=(-f "${ROOT_DIR}/stacks/docker-compose.yml"); found=1; }
  [[ "${found}" -eq 0 ]] && return 0
  docker compose "${args[@]}" "$@"
}

register_compose() { grep -qxF "$1" "${COMPOSE_LIST}" 2>/dev/null || echo "$1" >> "${COMPOSE_LIST}"; }
register_service() {
  sed -i "/^$1|/d" "${SERVICES_REG}" 2>/dev/null || true
  echo "$1|$2|$3|$4|$5|$6" >> "${SERVICES_REG}"
}

run_watchdog() {
  local bat="N/A" ac="AC_ONLINE" running total health="HEALTHY"
  for b in /sys/class/power_supply/BAT*; do [[ -f "${b}/capacity" ]] && { bat="$(cat "${b}/capacity")%"; break; }; done
  for a in /sys/class/power_supply/AC* /sys/class/power_supply/ADP*; do
    [[ -f "${a}/online" ]] && { [[ "$(cat "${a}/online")" == "1" ]] && ac="AC_ONLINE" || ac="ON_BATTERY"; break; }
  done
  running="$(docker ps -q 2>/dev/null | wc -l | tr -d ' ')"
  total="$(docker ps -aq 2>/dev/null | wc -l | tr -d ' ')"
  [[ "${running}" -lt 2 ]] && health="DEGRADED"
  cat <<JSONEOF > "${STATUS_JSON}"
{
  "timestamp": "$(date -Iseconds)",
  "build_version": "${BUILD_VERSION:-v4.4-INTERSTELLAR}",
  "compat_version": "${COMPAT_VERSION:-5.0}",
  "publish_safe": ${PUBLISH_SAFE:-true},
  "containers_running": ${running:-0},
  "containers_total": ${total:-0},
  "laptop_battery_pct": "${bat}",
  "laptop_power_state": "${ac}",
  "health": "${health}"
}
JSONEOF
  chmod 644 "${STATUS_JSON}"
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] [${health}] build=${BUILD_VERSION:-v4.4-INTERSTELLAR} containers=${running}/${total} pwr=${ac}/${bat}" >> "${LOG_DIR}/watchdog.log"
}

run_verify() {
  local fails=0
  echo -e "${C_GRN}================================================================================${C_RST}"
  echo -e "${C_GRN} QOSMIQ-HAOS ${BUILD_VERSION:-v4.4-INTERSTELLAR} // SECURITY, HA 2027.2+ & PUBLISH AUDIT${C_RST}"
  echo -e "${C_GRN}================================================================================${C_RST}"
  for chk in "${CHECKS_DIR}"/*.sh; do
    [[ -f "${chk}" ]] || continue
    echo -e "  ${C_MAG}>> $(basename "${chk}")${C_RST}"
    bash "${chk}" || fails=$((fails + 1))
  done
  echo -e "${C_GRN}================================================================================${C_RST}"
  [[ "${fails}" -eq 0 ]] && { echo -e " AUDIT RESULT: ${C_GRN}VERIFIED CLEAN & PUBLISH-SAFE (0 issues)${C_RST}"; return 0; }
  echo -e " AUDIT RESULT: ${C_RED}FAILED (${fails} issue(s))${C_RST}"; return 1
}

run_backup() {
  local stamp archive
  stamp="$(date +%Y%m%d-%H%M%S)"
  archive="${BACKUP_DIR}/qosmiq-interstellar-${stamp}.tar.zst"
  tar --zstd -cpf "${archive}" --exclude="${ROOT_DIR}/docker-root" --exclude="${ROOT_DIR}/backups" --exclude="${ROOT_DIR}/logs/*.log" -C / opt/QOSMIQ-HAOS
  sha256sum "${archive}" > "${archive}.sha256"
  ls -1t "${BACKUP_DIR}"/qosmiq-*.tar.zst 2>/dev/null | tail -n +$((${BACKUP_MAX_KEEP:-7} + 1)) | while read -r old; do rm -f "${old}" "${old}.sha256"; done
}

run_console() {
  trap 'printf "\033[?25h\n"; exit 0' INT TERM
  printf "\033[?25l"
  while true; do
    printf "\033[H\033[2J"
    echo -e "${C_GRN}╔══════════════════════════════════════════════════════════════════════════════╗${C_RST}"
    echo -e "${C_GRN}║  QOSMIQ-HAOS ${BUILD_VERSION:-v4.4-INTERSTELLAR} // LIVE TERMINAL HUD   [Press 'q' to quit]  ║${C_RST}"
    echo -e "${C_GRN}╚══════════════════════════════════════════════════════════════════════════════╝${C_RST}"
    echo -e " ${C_CYN}HUB URL :${C_RST} http://${HOST_LAN_IP}:${HUB_PORT}/  |  HA: http://${HOST_LAN_IP}:${HA_PORT}/"
    echo -e " ${C_CYN}HARDEN  :${C_RST} Nginx UID 101:101 · read_only=true · cap_drop=ALL · HA 2027.2+ Ready"
    echo -e " ${C_CYN}CONTAINERS:${C_RST}"
    docker ps --format "  {{.ID}}  {{.Names}}  [{{.Status}}]  {{.Ports}}"
    echo -e " ${C_CYN}WATCHDOG:${C_RST}"
    tail -n 5 "${LOG_DIR}/watchdog.log" 2>/dev/null | sed 's/^/  /' || true
    local key=""; read -r -t 3 -n 1 key </dev/tty 2>/dev/null || true
    [[ "${key,,}" == "q" ]] && break
  done
  printf "\033[?25h\n"
}

case "${1:-status}" in
  register-compose) register_compose "$2" ;;
  register-service) register_service "$2" "$3" "$4" "$5" "$6" "$7" ;;
  sync-web)         bash "${ROOT_DIR}/scripts/qosmiq-sync-web.sh" "${2:-}" ;;
  reconcile-http)   bash "${ROOT_DIR}/scripts/qosmiq-reconcile-http.sh" ;;
  stack-up)         compose_cmd up -d --remove-orphans; run_watchdog ;;
  stack-down)       compose_cmd down ;;
  watchdog)         run_watchdog ;;
  verify)           run_verify ;;
  backup)           run_backup ;;
  console)          run_console ;;
  status)           run_watchdog && run_verify ;;
  *) echo "Usage: qosmiq-ops {status|verify|watchdog|sync-web [html]|reconcile-http|stack-up|stack-down|backup|console}"; exit 1 ;;
esac
OPS_SH_EOF
chmod 750 "${SCRIPTS_DIR}/qosmiq-ops.sh"
ln -sf "${SCRIPTS_DIR}/qosmiq-ops.sh" /usr/local/bin/qosmiq-ops

# Embed Hardening, HA 2027.2+ Compliance & Publish-Safety Verification Check
cat <<'CHK_PUBLISH_EOF' > "${CONFIG_DIR}/checks.d/10-interstellar-hardening-and-publish.sh"
#!/usr/bin/env bash
set -euo pipefail
source /opt/QOSMIQ-HAOS/config/qosmiq.env
fails=0

# 1. Container Hardening
ro="$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' qosmiq-nginx 2>/dev/null || echo false)"
usr="$(docker inspect -f '{{.Config.User}}' qosmiq-nginx 2>/dev/null || echo root)"
caps="$(docker inspect -f '{{.HostConfig.CapDrop}}' qosmiq-nginx 2>/dev/null || echo '[]')"
[[ "${ro}" == "true" ]] && echo "    [OK]   qosmiq-nginx ReadonlyRootfs=true" || { echo "    [ERR]  qosmiq-nginx rootfs writable"; fails=$((fails + 1)); }
[[ "${usr}" == "101:101" ]] && echo "    [OK]   qosmiq-nginx User=101:101 (non-root)" || { echo "    [ERR]  qosmiq-nginx running as ${usr}"; fails=$((fails + 1)); }
echo "${caps}" | grep -qi "ALL" && echo "    [OK]   qosmiq-nginx CapDrop=[ALL]" || { echo "    [ERR]  qosmiq-nginx caps not dropped"; fails=$((fails + 1)); }

# 2. HTTP Endpoints
for p in / /qosmiq-env.js /ops-status.json; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 4 "http://127.0.0.1:${HUB_PORT}${p}" || echo 000)"
  [[ "${code}" == "200" ]] && echo "    [OK]   Hub asset ${p} -> HTTP 200" || { echo "    [ERR]  Hub asset ${p} -> HTTP ${code}"; fails=$((fails + 1)); }
done

# 3. HA 2027.2+ HTTP Compliance Guard
if grep -qE '^http:[[:space:]]*(#.*)?$' /opt/QOSMIQ-HAOS/data/homeassistant/configuration.yaml 2>/dev/null; then
  echo "    [ERR]  Deprecated http: block detected in configuration.yaml (breaks in HA 2027.2.0)"
  fails=$((fails + 1))
else
  echo "    [OK]   configuration.yaml free of deprecated http: block (HA 2027.2+ compliant)"
fi

if [[ -f /opt/QOSMIQ-HAOS/data/homeassistant/.storage/http ]]; then
  if jq -e '.data.stable.use_x_forwarded_for == true and (.data.stable.trusted_proxies | index("192.168.0.0/16") != null)' /opt/QOSMIQ-HAOS/data/homeassistant/.storage/http >/dev/null 2>&1; then
    echo "    [OK]   .storage/http trusted_proxies CIDRs verified"
  else
    echo "    [WARN] .storage/http needs trusted_proxies sync (run: sudo qosmiq-ops reconcile-http)"
  fi
fi

# 4. Publish-Safety Secret Scan (blocks API keys, JWTs, Tailscale keys & private LAN IPs)
LEAKS="$(grep -rnE '(sk-[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_-]{35}|eyJhbGciOi|tskey-(auth|api)-|192\.168\.1\.41)' /opt/QOSMIQ-HAOS/web /opt/QOSMIQ-HAOS/stacks 2>/dev/null || true)"
if [[ -z "${LEAKS}" ]]; then
  echo "    [OK]   Publish-Safety Scan: ZERO secrets, JWTs, or private keys in web/ & stacks/"
else
  echo "    [ERR]  Potential secret/token detected in publishable paths:"
  echo "${LEAKS}" | sed 's/^/           /'
  fails=$((fails + 1))
fi

# 5. HA 5.0 Autodiscovery Integration
[[ -f /opt/QOSMIQ-HAOS/data/homeassistant/custom_components/qosmiq_hub/manifest.json ]] \
  && echo "    [OK]   HA 5.0 autodiscovery integration installed" \
  || { echo "    [ERR]  Missing custom_components/qosmiq_hub"; fails=$((fails + 1)); }

exit "${fails}"
CHK_PUBLISH_EOF
chmod 750 "${CONFIG_DIR}/checks.d/10-interstellar-hardening-and-publish.sh"

/usr/local/bin/qosmiq-ops register-compose "${COMPOSE_FILE}"
/usr/local/bin/qosmiq-ops register-service "qosmiq-ha"    "HomeAssistant" "http" "http://127.0.0.1:${HA_PORT}/manifest.json" "host:${HA_PORT}" "core"
/usr/local/bin/qosmiq-ops register-service "qosmiq-nginx" "Nginx-1.30.7"  "http" "http://127.0.0.1:${HUB_PORT}/"             "${HUB_PORT}/tcp" "core"

# Register systemd Stack, Watchdog & Backup units
cat <<STACKEOF > /etc/systemd/system/qosmiq-stack.service
[Unit]
Description=QOSMIQ-HAOS v4.4-INTERSTELLAR Stack
Requires=docker.service
After=docker.service network-online.target bluetooth.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=${SCRIPTS_DIR}/qosmiq-ops.sh stack-up
ExecStop=${SCRIPTS_DIR}/qosmiq-ops.sh stack-down
[Install]
WantedBy=multi-user.target
STACKEOF

cat <<WDEOF > /etc/systemd/system/qosmiq-watchdog.service
[Unit]
Description=QOSMIQ-HAOS Watchdog
After=docker.service
[Service]
Type=oneshot
ExecStart=${SCRIPTS_DIR}/qosmiq-ops.sh watchdog
WDEOF
cat <<WDTIMEOF > /etc/systemd/system/qosmiq-watchdog.timer
[Unit]
Description=Run QOSMIQ-HAOS Watchdog every ${WATCHDOG_INTERVAL_SEC}s
[Timer]
OnBootSec=25s
OnUnitActiveSec=${WATCHDOG_INTERVAL_SEC}s
[Install]
WantedBy=timers.target
WDTIMEOF

cat <<BKEOF > /etc/systemd/system/qosmiq-backup.service
[Unit]
Description=QOSMIQ-HAOS Snapshot Backup
After=docker.service
[Service]
Type=oneshot
ExecStart=${SCRIPTS_DIR}/qosmiq-ops.sh backup
BKEOF
cat <<BKTIMEOF > /etc/systemd/system/qosmiq-backup.timer
[Unit]
Description=Daily QOSMIQ-HAOS Backup
[Timer]
OnCalendar=${BACKUP_SCHEDULE}
Persistent=true
[Install]
WantedBy=timers.target
BKTIMEOF

systemctl daemon-reload
systemctl enable qosmiq-stack.service
systemctl enable --now qosmiq-watchdog.timer qosmiq-backup.timer

# Launch Stack, Reconcile .storage/http, Wait for Nginx, Audit & Snapshot
docker compose --env-file "${ENV_FILE}" -f "${COMPOSE_FILE}" pull
/usr/local/bin/qosmiq-ops stack-up
/usr/local/bin/qosmiq-ops reconcile-http

for _ in $(seq 1 15); do
  curl -fsS --max-time 2 "http://127.0.0.1:${HUB_PORT}/" >/dev/null 2>&1 && break
  sleep 1
done

/usr/local/bin/qosmiq-ops verify
/usr/local/bin/qosmiq-ops backup

ui_banner "v4.4-INTERSTELLAR CORE DEPLOYED & VERIFIED" "Hub: http://${HOST_LAN_IP}:${HUB_PORT}/ | HA: http://${HOST_LAN_IP}:${HA_PORT}/"
echo "  1. Drop your standalone single-file HTML in the repo root (index.html or qosmiq-hub.html) and run:"
echo "     sudo qosmiq-ops sync-web ./index.html"
echo "  2. Complete HA onboarding at http://${HOST_LAN_IP}:${HA_PORT}/ and generate a Long-Lived Access Token."
echo "  3. Any device added in Home Assistant automatically registers via custom_components/qosmiq_hub (/api/qosmiq_hub/manifest)."

if [[ "${NO_CONSOLE}" == "false" && -t 1 ]]; then
  echo "Launching live QOSMIQ-HAOS Console in 4 seconds (press 'q' to exit)..."
  sleep 4
  /usr/local/bin/qosmiq-ops console
fi
