#!/usr/bin/env bash
#
# setup_host.sh - One-shot setup script for the Host side of usb-rsync-remote
# Target: Debian / Debian-based Linux
# Run with: sudo bash setup_host.sh
#

set -euo pipefail

# ── Colour helpers ──────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Colour

info()    { echo -e "${CYAN}[INFO]${NC}  $*"; }
ok()      { echo -e "${GREEN}[ OK ]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
fail()    { echo -e "${RED}[FAIL]${NC}  $*"; }

# ── 0. Pre-flight: must be root ────────────────────────────────────────────
if [[ $EUID -ne 0 ]]; then
    fail "This script must be run as root (use sudo)"
    exit 1
fi

DEPLOY_DIR="/srv/usb-rsync-remote"
HOST_DIR="${DEPLOY_DIR}/Host"
CONFIG_FILE="${HOST_DIR}/config.yaml"
RSCRIPT_NAME="rsync-script.sh"
RSCRIPT_PATH="${DEPLOY_DIR}/${RSCRIPT_NAME}"
SERVICE_FILE="/etc/systemd/system/usb-rsync-remote.service"

# ── 2. Install or Uninstall ────────────────────────────────────────────────
echo ""
echo "--- Install / Uninstall ---"
echo ""
read -rp "Do you want to install or uninstall? (i/u) " MODE
MODE=$(echo "${MODE}" | tr '[:upper:]' '[:lower:]')

case "${MODE}" in
    i) MODE="install" ;;
    u) MODE="uninstall" ;;
    *)
        fail "Invalid choice '${MODE}'. Please use 'i' or 'u'."
        exit 1
        ;;
esac

# ── Install path ───────────────────────────────────────────────────────────
if [[ "${MODE}" == "install" ]]; then

    # ── 3. Inform user about rsync script ──────────────────────────────────
    echo ""
    echo "============================================================"
    echo "  usb-rsync-remote  --  Host Install"
    echo "============================================================"
    echo ""
    info "Your rsync launch script should be placed at:"
    info "  ${RSCRIPT_PATH}"
    info "It must be named '${RSCRIPT_NAME}'."
    info "It must contain the rsync command with --info=progress2."
    echo ""

    # ── 4. Install git ─────────────────────────────────────────────────────
    echo ""
    echo "--- Package checks ---"
    echo ""

    read -rp "Install git? (y/N) " RESP
    RESP=$(echo "${RESP}" | tr '[:upper:]' '[:lower:]')
    if [[ "${RESP}" == "y" ]]; then
        info "Installing git ..."
        apt-get update -qq
        apt-get install -y git
        ok "git installed."
    else
        warn "Skipping git installation."
    fi

    # ── 5. Install Python 3 + python-is-python3 ────────────────────────────
    read -rp "Install python3 and python-is-python3? (y/N) " RESP
    RESP=$(echo "${RESP}" | tr '[:upper:]' '[:lower:]')
    if [[ "${RESP}" == "y" ]]; then
        info "Installing python3 and python-is-python3 ..."
        apt-get update -qq
        apt-get install -y python3 python-is-python3
        ok "Python 3 installed."
    else
        warn "Skipping Python 3 installation."
    fi

    # ── 6. Clone the repository ────────────────────────────────────────────
    echo ""
    echo "--- Repository clone ---"
    echo ""

    if [[ -d "${DEPLOY_DIR}" ]]; then
        warn "${DEPLOY_DIR} already exists."
        read -rp "Re-clone from origin? (y/N) " RESP
        RESP=$(echo "${RESP}" | tr '[:upper:]' '[:lower:]')
        if [[ "${RESP}" == "y" ]]; then
            rm -rf "${DEPLOY_DIR}"
        else
            info "Keeping existing directory."
        fi
    fi

    if [[ ! -d "${DEPLOY_DIR}" ]]; then
        info "Cloning https://github.com/limemane/usb-rsync-remote.git into ${DEPLOY_DIR} ..."
        git clone https://github.com/limemane/usb-rsync-remote.git "${DEPLOY_DIR}"
        ok "Repository cloned."
    fi

    # ── 7. List /dev serial devices (potential ESP32s) ─────────────────────
    echo ""
    echo "--- ESP32 device selection ---"
    echo ""

    mapfile -t DEV_DEVICES < <(ls -1 /dev/ttyUSB* /dev/ttyACM* 2>/dev/null || true)

    if [[ ${#DEV_DEVICES[@]} -eq 0 ]]; then
        fail "No serial devices found in /dev (no ttyUSB* or ttyACM*)."
        fail "Plug in your ESP32 and run this script again."
        exit 1
    else
        echo "Found the following serial device(s) in /dev:"
        echo ""
        for i in "${!DEV_DEVICES[@]}"; do
            DEV="${DEV_DEVICES[$i]}"
            DEV_INFO=""
            if command -v udevadm &>/dev/null; then
                DEV_INFO=$(udevadm info --query=all --name="${DEV}" 2>/dev/null | grep -iE "ID_MODEL|ID_VENDOR|ID_SERIAL" | head -3 || true)
            fi
            echo "  $(( i + 1 )). ${DEV}"
            if [[ -n "${DEV_INFO}" ]]; then
                echo "       ${DEV_INFO}"
            fi
            if command -v lsusb &>/dev/null; then
                BUS_DEV=$(udevadm info --query=property --name="${DEV}" 2>/dev/null | grep -E "^BUSNUM|^DEVNUM" || true)
                if [[ -n "${BUS_DEV}" ]]; then
                    BUS=$(echo "${BUS_DEV}" | grep "^BUSNUM" | cut -d= -f2)
                    DEVN=$(echo "${BUS_DEV}" | grep "^DEVNUM" | cut -d= -f2)
                    if [[ -n "${BUS}" && -n "${DEVN}" ]]; then
                        LSUSB_INFO=$(lsusb -s "${BUS}:${DEVN}" 2>/dev/null || true)
                        if [[ -n "${LSUSB_INFO}" ]]; then
                            echo "       ${LSUSB_INFO}"
                        fi
                    fi
                fi
            fi
        done
        echo ""

        DEV_NUM=""
        while true; do
            read -rp "Enter the number of your ESP32 device: " DEV_NUM
            DEV_NUM=$(( DEV_NUM ))

            if [[ ${DEV_NUM} -ge 1 && ${DEV_NUM} -le ${#DEV_DEVICES[@]} ]]; then
                break
            fi
            fail "Invalid number. Please enter a number between 1 and ${#DEV_DEVICES[@]}."
        done

        DEV_SELECTED="${DEV_DEVICES[$(( DEV_NUM - 1 ))]}"
        # Get VID/PID directly from udev properties on the ttyUSB device
        VID_ID=$(udevadm info --query=property --name="${DEV_SELECTED}" 2>/dev/null | grep "^ID_VENDOR_ID=" | cut -d= -f2 || true)
        PID_ID=$(udevadm info --query=property --name="${DEV_SELECTED}" 2>/dev/null | grep "^ID_MODEL_ID=" | cut -d= -f2 || true)

        if [[ -n "${VID_ID}" && -n "${PID_ID}" ]]; then
            VID="0x${VID_ID}"
            PID="0x${PID_ID}"
            ok "Selected ${DEV_SELECTED} -> VID=${VID} PID=${PID}"
        else
            warn "Could not get VID/PID from udev for ${DEV_SELECTED}."
            warn "Falling back to lsusb scan for any ESP32-like device."
            LSUSB_OUT=$(lsusb 2>/dev/null || true)
            if [[ -n "${LSUSB_OUT}" ]]; then
                echo ""
                echo "Available USB devices:"
                echo "${LSUSB_OUT}" | grep -iE "1a86|0403|2341" | while read -r line; do
                    echo "  $line"
                done
                echo ""
                read -rp "Enter the VID:PID (e.g. 1a86:7523) of your ESP32: " VID_PID
                VID=$(echo "${VID_PID}" | cut -d: -f1)
                PID=$(echo "${VID_PID}" | cut -d: -f2)
                VID="0x${VID}"
                PID="0x${PID}"
                ok "VID=${VID} PID=${PID}"
            else
                VID=""
                PID=""
            fi
        fi
    fi

    # ── 8. Populate Host/config.yaml ───────────────────────────────────────
    echo ""
    echo "--- Configuring ${CONFIG_FILE} ---"
    echo ""

    # Write config using sed to avoid PyYAML quoting hex values like 0x1a86
    if [[ -f "${CONFIG_FILE}" ]]; then
        sed -i "s|^script_to_run:.*|script_to_run: ${RSCRIPT_PATH}|" "${CONFIG_FILE}"
    else
        echo "script_to_run: ${RSCRIPT_PATH}" > "${CONFIG_FILE}"
    fi

    if [[ -n "${VID}" ]]; then
        sed -i "s|^esp32_vendor_id:.*|esp32_vendor_id: ${VID}|" "${CONFIG_FILE}"
    fi

    if [[ -n "${PID}" ]]; then
        sed -i "s|^esp32_product_id:.*|esp32_product_id: ${PID}|" "${CONFIG_FILE}"
    fi

    echo "  Script path  : ${RSCRIPT_PATH}"
    if [[ -n "${VID}" ]]; then
        echo "  Vendor ID    : ${VID}"
    fi
    if [[ -n "${PID}" ]]; then
        echo "  Product ID   : ${PID}"
    fi

    ok "Config written to ${CONFIG_FILE}."

    # ── 9. Create/refresh Python virtual environment ───────────────────────
    echo ""
    echo "--- Python virtual environment ---"
    echo ""

    VENV_EXISTS=false
    if [[ -d "${HOST_DIR}/.venv" ]]; then
        VENV_EXISTS=true
        warn "Virtual environment already exists at ${HOST_DIR}/.venv"
        read -rp "Re-create it? (y/N) " RESP
        RESP=$(echo "${RESP}" | tr '[:upper:]' '[:lower:]')
    fi

    if [[ "${VENV_EXISTS}" == "true" && "${RESP}" != "y" ]]; then
        info "Keeping existing virtual environment."
    else
        # Remove old venv if re-creating
        if [[ "${VENV_EXISTS}" == "true" ]]; then
            rm -rf "${HOST_DIR}/.venv"
        fi

        info "Creating virtual environment in ${HOST_DIR} ..."
        python3 -m venv "${HOST_DIR}/.venv"
        ok "Virtual environment created."

        # ── 10. Activate virtual environment and install requirements ────────
        echo ""
        info "Activating virtual environment ..."
        source "${HOST_DIR}/.venv/bin/activate"
        ok "Virtual environment activated."

        echo ""
        info "Installing Python requirements ..."
        pip3 install -r "${HOST_DIR}/requirements.txt"
        ok "Python requirements installed."
    fi

    # ── 11. Create systemd service ─────────────────────────────────────────
    echo ""
    echo "--- Systemd service ---"
    echo ""

    VENV_PYTHON="${HOST_DIR}/.venv/bin/python"

    cat > "${SERVICE_FILE}" <<EOF
[Unit]
Description=USB rsync remote
After=network.target network-online.target

[Service]
ExecStart=${VENV_PYTHON} ${HOST_DIR}/usb_remote_listener.py
WorkingDirectory=${HOST_DIR}
StandardOutput=inherit
StandardError=inherit
Restart=always
User=root

[Install]
WantedBy=multi-user.target
EOF

    ok "Service file written to ${SERVICE_FILE}."

    # ── 12. Reload systemd and start the service ───────────────────────────
    echo ""
    info "Reloading systemd daemon ..."
    systemctl daemon-reload

    info "Starting usb-rsync-remote.service ..."
    systemctl start usb-rsync-remote.service

    systemctl enable usb-rsync-remote.service

    ok "Service started and enabled."
    echo ""

    # ── 13. Final summary ──────────────────────────────────────────────────
    echo "============================================================"
    echo "  Setup complete!"
    echo "============================================================"
    echo ""
    info "  Deploy dir     : ${DEPLOY_DIR}"
    info "  Config file    : ${CONFIG_FILE}"
    info "  Rsync script   : ${RSCRIPT_PATH}"
    info "  Virtual env    : ${HOST_DIR}/.venv"
    info "  Service file   : ${SERVICE_FILE}"
    echo ""
    echo ""
    info "Service status:"
    systemctl status usb-rsync-remote.service --no-pager || true
    echo ""
    info "To start a backup, press the button on your ESP32 remote."
    echo ""

# ── Uninstall path ─────────────────────────────────────────────────────────
elif [[ "${MODE}" == "uninstall" ]]; then

    echo ""
    echo "============================================================"
    echo "  usb-rsync-remote  --  Host Uninstall"
    echo "============================================================"
    echo ""

    # ── Remove systemd service ─────────────────────────────────────────────
    echo "--- Systemd service ---"
    echo ""

    if [[ -f "${SERVICE_FILE}" ]]; then
        read -rp "Remove the systemd service? (y/N) " RESP
        RESP=$(echo "${RESP}" | tr '[:upper:]' '[:lower:]')
        if [[ "${RESP}" == "y" ]]; then
            info "Stopping usb-rsync-remote.service ..."
            systemctl stop usb-rsync-remote.service 2>/dev/null || true
            systemctl disable usb-rsync-remote.service 2>/dev/null || true
            rm -f "${SERVICE_FILE}"
            systemctl daemon-reload
            ok "Systemd service removed."
        else
            warn "Keeping systemd service."
        fi
    else
        warn "No systemd service file found at ${SERVICE_FILE}."
    fi

    # ── Remove cloned repository ───────────────────────────────────────────
    echo ""
    echo "--- Repository ---"
    echo ""

    if [[ -d "${DEPLOY_DIR}" ]]; then
        read -rp "Remove the cloned repository at ${DEPLOY_DIR}? (y/N) " RESP
        RESP=$(echo "${RESP}" | tr '[:upper:]' '[:lower:]')
        if [[ "${RESP}" == "y" ]]; then
            rm -rf "${DEPLOY_DIR}"
            ok "Repository removed."
        else
            warn "Keeping repository at ${DEPLOY_DIR}."
        fi
    else
        warn "No repository found at ${DEPLOY_DIR}."
    fi

    echo ""
    echo "============================================================"
    echo "  Uninstall complete!"
    echo "============================================================"
    echo ""
fi
