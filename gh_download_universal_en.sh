#!/bin/bash

# ==========================================================
# GitHub Universal API Downloader (Universal: Aria2 + Curl Fallback)
# ==========================================================
# Features:
# 1. Automatic environment detection and package installation (Supports apt, dnf, pacman, apk)
# 2. Prefer Aria2 multi-threaded download (Fast speed, supports resume)
# 3. Auto fallback to Curl if Aria2 fails (High compatibility)
# ==========================================================

# --- ⬇️⬇️⬇️ Configuration Loading Logic (Priority: Flags > Env > .env > Script) ⬇️⬇️⬇️ ---

# 1. Save Shell Environment Variables (Prevent overwrite by .env)
SHELL_TOKEN="${GITHUB_TOKEN}"
SHELL_OWNER="${OWNER}"

# 2. Load .env file (If exists)
if [[ -f ".env" ]]; then
    # Silently load .env
    set -a
    source .env 2>/dev/null
    set +a
fi

# 3. Script Internal Default Variables (User Config)
# If you want to hardcode config in the script, modify here.
# Leave empty or keep default values to rely on Env/.env
SCRIPT_TOKEN="ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE"
SCRIPT_OWNER="YourGitHubUsernameOrOrg"

# 4. Integrate Variables
# Restore Shell variables (Shell > .env)
# Only restore if Shell variable is not empty, ensuring "one-line export" works
if [[ -n "${SHELL_TOKEN}" ]]; then GITHUB_TOKEN="${SHELL_TOKEN}"; fi
if [[ -n "${SHELL_OWNER}" ]]; then OWNER="${SHELL_OWNER}"; fi

# Check if fallback to script variables is needed
# Logic to determine if value is a placeholder
is_placeholder() {
    [[ -z "$1" ]] || [[ "$1" == "ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE" ]] || [[ "$1" == "YourGitHubUsernameOrOrg" ]]
}

# If GITHUB_TOKEN is invalid, try using SCRIPT_TOKEN
if is_placeholder "${GITHUB_TOKEN}"; then
    if ! is_placeholder "${SCRIPT_TOKEN}"; then
        GITHUB_TOKEN="${SCRIPT_TOKEN}"
    fi
fi

# If OWNER is invalid, try using SCRIPT_OWNER
if is_placeholder "${OWNER}"; then
    if ! is_placeholder "${SCRIPT_OWNER}"; then
        OWNER="${SCRIPT_OWNER}"
    fi
fi

# (Flags will override the above settings in the subsequent argument parsing stage)
# --- ⬆️⬆️⬆️ End of Configuration ⬆️⬆️⬆️ ---


# --- Function: Environment Check and Auto Install ---
check_and_install_dependencies() {
    local MISSING_TOOLS=()
    
    # Check for required tools
    if ! command -v curl &> /dev/null; then MISSING_TOOLS+=("curl"); fi
    if ! command -v jq &> /dev/null; then MISSING_TOOLS+=("jq"); fi
    if ! command -v aria2c &> /dev/null; then MISSING_TOOLS+=("aria2"); fi  # package name is usually aria2

    # If all installed, return
    if [[ ${#MISSING_TOOLS[@]} -eq 0 ]]; then
        return 0
    fi

    echo "⚠️  Detected missing required tools: ${MISSING_TOOLS[*]}"
    
    # Ask user to install
    read -p "❓ Attempt to automatically install these tools? (y/N): " choice
    if [[ "$choice" != "y" ]] && [[ "$choice" != "Y" ]]; then
        echo "❌ User cancelled installation. Script may not work properly (especially Aria2 acceleration mode)."
        # Do not force exit here, because user may only want to use curl and curl is installed
        # But if jq is missing, API parsing will fail later, so force check jq
        if ! command -v jq &> /dev/null; then
            echo "❌ Error: 'jq' is a core component and must be installed to parse API."
            exit 1
        fi
        return
    fi

    echo "📦 Detecting OS and installing..."

    # Detect Package Manager
    if [[ -f /etc/os-release ]]; then
        . /etc/os-release
        OS_ID=$ID
    else
        OS_ID="unknown"
    fi

    local INSTALL_CMD=""
    
    case "$OS_ID" in
        ubuntu|debian|kali|linuxmint)
            INSTALL_CMD="sudo apt-get update && sudo apt-get install -y"
            ;;
        centos|rhel|fedora|almalinux|rocky)
            if command -v dnf &> /dev/null; then
                INSTALL_CMD="sudo dnf install -y"
            else
                INSTALL_CMD="sudo yum install -y"
            fi
            # EPEL repo might be needed for aria2/jq on some RHEL-based systems
            echo "💡 Hint: If you are using CentOS/RHEL, you may need to install epel-release first"
            ;;
        arch|manjaro)
            INSTALL_CMD="sudo pacman -S --noconfirm"
            ;;
        alpine)
            INSTALL_CMD="sudo apk add"
            ;;
        *)
            echo "❌ Unrecognized OS: $OS_ID. Please manually install: ${MISSING_TOOLS[*]}"
            exit 1
            ;;
    esac

    # Execute Installation
    echo "🔧 Executing command: $INSTALL_CMD ${MISSING_TOOLS[*]}"
    $INSTALL_CMD ${MISSING_TOOLS[*]}
    
    if [[ $? -eq 0 ]]; then
        echo "✅ Installation complete!"
    else
        echo "❌ Installation failed. Please check permissions or network."
        exit 1
    fi
}

# --- Help and Usage ---
print_help() {
    echo "=========================================================="
    echo " GitHub API Downloader (Universal Version)"
    echo "=========================================================="
    echo "Usage: $0 <mode> [parameters...]"
    echo ""
    echo "Modes:"
    echo "  action:  Download Action Artifact"
    echo "    $0 action <REPO> <RUN_ID> <ARTIFACT_NAME> <OUTPUT_FILE>"
    echo ""
    echo "  release: Download Release Asset"
    echo "    $0 release <REPO> <TAG/latest> <ASSET_NAME> <OUTPUT_FILE>"
    echo "=========================================================="
}

# --- Execute Environment Check ---
check_and_install_dependencies



# --- Argument Parsing (Supports Flags) ---
# Supported format: --token=xxx, --token xxx, -t xxx
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --token=*) GITHUB_TOKEN="${1#*=}"; shift ;;
        --token|-t) GITHUB_TOKEN="$2"; shift 2 ;;
        --owner=*) OWNER="${1#*=}"; shift ;;
        --owner|-o) OWNER="$2"; shift 2 ;;
        -*) echo "⚠️ Ignoring unknown option: $1"; shift ;; 
        *) break ;; # Stop parsing if non-flag argument encountered (Enter Mode)
    esac
done

# --- Verify Config (Moved here to support Flags) ---
if is_placeholder "${GITHUB_TOKEN}"; then
    echo "❌ Error: GITHUB_TOKEN not set (Please set via Script Vars/Env/.env/Flags)"
    exit 1
fi
if is_placeholder "${OWNER}"; then
    echo "❌ Error: OWNER not set (Please set via Script Vars/Env/.env/Flags)"
    exit 1
fi

if [[ "$#" -lt 1 ]]; then
    print_help
    exit 0
fi

MODE=$1
shift

if [[ "$MODE" == "h" ]] || [[ "$MODE" == "help" ]] || [[ "$MODE" == "-h" ]]; then
    print_help
    exit 0
fi

if [[ "$#" -ne 4 ]]; then
    echo "❌ Error: Incorrect number of arguments (Requires 4 arguments)"
    print_help
    exit 1
fi

REPO_NAME=$1
PARAM_ID_OR_TAG=$2
PARAM_NAME=$3
OUTPUT_FILENAME=$4

# --- API Settings ---
AUTH_HEADER="Authorization: Bearer ${GITHUB_TOKEN}"
API_VERSION="X-GitHub-Api-Version: 2022-11-28"
API_BASE="https://api.github.com/repos/${OWNER}/${REPO_NAME}"

# ==========================================================
# Core Download Logic (Aria2 -> Fallback Curl)
# ==========================================================
perform_download_smart() {
    local INITIAL_URL=$1
    local OUT_FILE=$2
    local ACCEPT_HEADER=$3

    # ------------------------------------------------------
    # Attempt 1: Aria2 Download (Multi-thread Priority)
    # ------------------------------------------------------
    if command -v aria2c &> /dev/null; then
        echo "🔄 [Aria2] Attempting to resolve final download URL..."
        
        # Resolve S3 Real URL
        local FINAL_URL=$(curl -s -L -I -o /dev/null -w '%{url_effective}' \
            -H "${AUTH_HEADER}" \
            -H "${API_VERSION}" \
            -H "${ACCEPT_HEADER}" \
            "${INITIAL_URL}")
        
        # Simple Validation of URL
        if [[ -n "${FINAL_URL}" ]] && [[ "${FINAL_URL}" != "${INITIAL_URL}" ]]; then
            echo "✅ [Aria2] Valid URL retrieved, starting multi-thread download..."
            
            local DIRNAME=$(dirname "${OUT_FILE}")
            local BASENAME=$(basename "${OUT_FILE}")
            mkdir -p "${DIRNAME}"

            aria2c -c -x 16 -s 16 \
                -d "${DIRNAME}" \
                -o "${BASENAME}" \
                --console-log-level=warn \
                --summary-interval=0 \
                "${FINAL_URL}"
            
            # If aria2 successful (exit code 0), return
            if [[ $? -eq 0 ]]; then
                echo "✨ [Aria2] Download complete!"
                return 0
            else
                echo "⚠️ [Aria2] Error occurred during download."
            fi
        else
            echo "⚠️ [Aria2] Unable to resolve redirect URL, preparing fallback to backup method."
        fi
    else
        echo "ℹ️ [Aria2] Aria2 not installed, using Curl directly."
    fi

    # ------------------------------------------------------
    # Attempt 2: Curl Download (Fallback)
    # ------------------------------------------------------
    echo "🔄 [Curl] Starting backup download mode (Single thread)..."
    
    local CURL_OPTS=""
    if [[ -f "${OUT_FILE}" ]]; then
         echo "   Detected local file, attempting resume..."
         CURL_OPTS="-C -"
    fi

    curl -L --fail ${CURL_OPTS} \
        -H "${AUTH_HEADER}" \
        -H "${API_VERSION}" \
        -H "${ACCEPT_HEADER}" \
        -o "${OUT_FILE}" \
        "${INITIAL_URL}"
    
    return $?
}


# ==========================================================
# Mode A: Action Artifact
# ==========================================================
if [[ "${MODE}" == "action" ]]; then
    echo "🚀 [Action Mode] Repository: ${OWNER}/${REPO_NAME}"
    echo "🔎 Querying Artifact ID (Run ID: ${PARAM_ID_OR_TAG})..."

    LIST_URL="${API_BASE}/actions/runs/${PARAM_ID_OR_TAG}/artifacts"
    
    ARTIFACT_ID=$(curl -sL -H "${AUTH_HEADER}" -H "${API_VERSION}" "${LIST_URL}" \
        | jq -r --arg NAME "${PARAM_NAME}" '.artifacts[] | select(.name == $NAME) | .id')

    if [[ -z "${ARTIFACT_ID}" ]] || [[ "${ARTIFACT_ID}" == "null" ]]; then
        echo "❌ Error: Artifact named '${PARAM_NAME}' not found"
        exit 1
    fi

    echo "✅ Found ID: ${ARTIFACT_ID}"
    DOWNLOAD_URL="${API_BASE}/actions/artifacts/${ARTIFACT_ID}/zip"
    
    perform_download_smart "${DOWNLOAD_URL}" "${OUTPUT_FILENAME}" "Accept: application/vnd.github+json"

# ==========================================================
# Mode B: Release Asset
# ==========================================================
elif [[ "${MODE}" == "release" ]]; then
    echo "🚀 [Release Mode] Repository: ${OWNER}/${REPO_NAME}"
    echo "🔎 Querying Asset ID (Tag: ${PARAM_ID_OR_TAG})..."

    if [[ "${PARAM_ID_OR_TAG}" == "latest" ]]; then
        LIST_URL="${API_BASE}/releases/latest"
    else
        LIST_URL="${API_BASE}/releases/tags/${PARAM_ID_OR_TAG}"
    fi

    ASSET_ID=$(curl -sL -H "${AUTH_HEADER}" -H "${API_VERSION}" "${LIST_URL}" \
        | jq -r --arg NAME "${PARAM_NAME}" '.assets[] | select(.name == $NAME) | .id')

    if [[ -z "${ASSET_ID}" ]] || [[ "${ASSET_ID}" == "null" ]]; then
        echo "❌ Error: Asset named '${PARAM_NAME}' not found"
        exit 1
    fi

    echo "✅ Found ID: ${ASSET_ID}"
    DOWNLOAD_URL="${API_BASE}/releases/assets/${ASSET_ID}"

    perform_download_smart "${DOWNLOAD_URL}" "${OUTPUT_FILENAME}" "Accept: application/octet-stream"

else
    echo "❌ Error: Unknown mode '${MODE}'"
    print_help
    exit 1
fi

if [[ $? -eq 0 ]]; then
    echo "🎉 All processes completed: ${OUTPUT_FILENAME}"

    # Calculate and show SHA256
    if command -v sha256sum &> /dev/null; then
        echo "🔐 SHA256 check: $(sha256sum "${OUTPUT_FILENAME}" | awk '{print $1}')"
    elif command -v shasum &> /dev/null; then
        echo "🔐 SHA256 check: $(shasum -a 256 "${OUTPUT_FILENAME}" | awk '{print $1}')"
    fi
else
    echo "💥 Download ultimately failed, please check network connection."
    exit 1
fi
