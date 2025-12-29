#!/bin/bash

# ==========================================================
# GitHub 通用 API 下載腳本 (Universal: Aria2 + Curl Fallback)
# ==========================================================
# 功能特色：
# 1. 自動環境檢測與套件安裝 (支援 apt, dnf, pacman, apk)
# 2. 優先使用 Aria2 多線程下載 (速度快，支援續傳)
# 3. 若 Aria2失敗，自動降級使用 Curl (相容性高)
# ==========================================================

# --- ⬇️⬇️⬇️ 請在此處設定您的固定變數 ⬇️⬇️⬇️ ---

# 您的 Personal Access Token (PAT)，必須具有 'repo' 權限
# 警告：請勿將帶有此 Token 的腳本上傳到公共儲存庫！
GITHUB_TOKEN="ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE"

# 您的 GitHub 使用者名稱或組織 (Organization) 名稱
OWNER="YourGitHubUsernameOrOrg"

# --- ⬆️⬆️⬆️ 設定結束 ⬆️⬆️⬆️ ---


# --- 函數：環境檢查與自動安裝 ---
check_and_install_dependencies() {
    local MISSING_TOOLS=()
    
    # 檢查必要工具
    if ! command -v curl &> /dev/null; then MISSING_TOOLS+=("curl"); fi
    if ! command -v jq &> /dev/null; then MISSING_TOOLS+=("jq"); fi
    if ! command -v aria2c &> /dev/null; then MISSING_TOOLS+=("aria2"); fi  # package name is usually aria2

    # 如果都已經安裝，直接返回
    if [[ ${#MISSING_TOOLS[@]} -eq 0 ]]; then
        return 0
    fi

    echo "⚠️  偵測到缺少必要工具: ${MISSING_TOOLS[*]}"
    
    # 詢問使用者是否安裝
    read -p "❓ 是否嘗試自動安裝這些工具？ (y/N): " choice
    if [[ "$choice" != "y" ]] && [[ "$choice" != "Y" ]]; then
        echo "❌ 使用者取消安裝。腳本可能無法正常運作 (尤其是 aria2 加速模式)。"
        # 這裡不強制退出，因為也許使用者只想用 curl 且 curl 已安裝
        # 但如果是 jq 沒裝，後面 API 解析會失敗，所以還是強制檢查 jq
        if ! command -v jq &> /dev/null; then
            echo "❌ 錯誤：'jq' 為核心組件，必須安裝才能解析 API。"
            exit 1
        fi
        return
    fi

    echo "📦 正在偵測作業系統並安裝..."

    # 檢測軟體包管理器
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
            echo "💡 提示：如果您使用 CentOS/RHEL，可能需要先安裝 epel-release"
            ;;
        arch|manjaro)
            INSTALL_CMD="sudo pacman -S --noconfirm"
            ;;
        alpine)
            INSTALL_CMD="sudo apk add"
            ;;
        *)
            echo "❌ 無法識別的作業系統: $OS_ID。請手動安裝: ${MISSING_TOOLS[*]}"
            exit 1
            ;;
    esac

    # 執行安裝
    echo "🔧 執行指令: $INSTALL_CMD ${MISSING_TOOLS[*]}"
    $INSTALL_CMD ${MISSING_TOOLS[*]}
    
    if [[ $? -eq 0 ]]; then
        echo "✅ 安裝完成！"
    else
        echo "❌ 安裝失敗，請檢查權限或網路。"
        exit 1
    fi
}

# --- 幫助與用法 ---
print_help() {
    echo "=========================================================="
    echo " GitHub API 下載工具 (通用版)"
    echo "=========================================================="
    echo "用法: $0 <mode> [parameters...]"
    echo ""
    echo "模式 (Modes):"
    echo "  action:  下載 Action Artifact"
    echo "    $0 action <REPO> <RUN_ID> <ARTIFACT_NAME> <OUTPUT_FILE>"
    echo ""
    echo "  release: 下載 Release Asset"
    echo "    $0 release <REPO> <TAG/latest> <ASSET_NAME> <OUTPUT_FILE>"
    echo "=========================================================="
}

# --- 執行環境檢查 ---
check_and_install_dependencies

# --- 基礎變數檢查 ---
if [[ "${GITHUB_TOKEN}" == "ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE" ]] || [[ -z "${GITHUB_TOKEN}" ]]; then
    echo "❌ 錯誤：請先編輯腳本設定有效的 GITHUB_TOKEN"
    exit 1
fi
if [[ "${OWNER}" == "YourGitHubUsernameOrOrg" ]] || [[ -z "${OWNER}" ]]; then
    echo "❌ 錯誤：請先編輯腳本設定正確的 OWNER"
    exit 1
fi

# --- 參數解析 ---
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
    echo "❌ 錯誤：參數數量不正確 (需要 4 個參數)"
    print_help
    exit 1
fi

REPO_NAME=$1
PARAM_ID_OR_TAG=$2
PARAM_NAME=$3
OUTPUT_FILENAME=$4

# --- API 設定 ---
AUTH_HEADER="Authorization: Bearer ${GITHUB_TOKEN}"
API_VERSION="X-GitHub-Api-Version: 2022-11-28"
API_BASE="https://api.github.com/repos/${OWNER}/${REPO_NAME}"

# ==========================================================
# 核心下載邏輯 (Aria2 -> Fallback Curl)
# ==========================================================
perform_download_smart() {
    local INITIAL_URL=$1
    local OUT_FILE=$2
    local ACCEPT_HEADER=$3

    # ------------------------------------------------------
    # 嘗試 1: Aria2 下載 (多線程優先)
    # ------------------------------------------------------
    if command -v aria2c &> /dev/null; then
        echo "🔄 [Aria2] 嘗試解析最終下載路徑..."
        
        # 解析 S3 真實連結
        local FINAL_URL=$(curl -s -L -I -o /dev/null -w '%{url_effective}' \
            -H "${AUTH_HEADER}" \
            -H "${API_VERSION}" \
            -H "${ACCEPT_HEADER}" \
            "${INITIAL_URL}")
        
        # 簡單驗證 URL 是否有效
        if [[ -n "${FINAL_URL}" ]] && [[ "${FINAL_URL}" != "${INITIAL_URL}" ]]; then
            echo "✅ [Aria2] 取得有效連結，啟動多線程下載..."
            
            local DIRNAME=$(dirname "${OUT_FILE}")
            local BASENAME=$(basename "${OUT_FILE}")
            mkdir -p "${DIRNAME}"

            aria2c -c -x 16 -s 16 \
                -d "${DIRNAME}" \
                -o "${BASENAME}" \
                --console-log-level=warn \
                --summary-interval=0 \
                "${FINAL_URL}"
            
            # 如果 aria2 成功 (exit code 0)，直接返回
            if [[ $? -eq 0 ]]; then
                echo "✨ [Aria2] 下載完成！"
                return 0
            else
                echo "⚠️ [Aria2] 下載中途發生錯誤。"
            fi
        else
            echo "⚠️ [Aria2] 無法解析重定向連結，準備切換至備援方案。"
        fi
    else
        echo "ℹ️ [Aria2] 未安裝 Aria2，直接使用 Curl。"
    fi

    # ------------------------------------------------------
    # 嘗試 2: Curl 下載 (Fallback / 備援)
    # ------------------------------------------------------
    echo "🔄 [Curl] 啟動備援下載模式 (單線程)..."
    
    local CURL_OPTS=""
    if [[ -f "${OUT_FILE}" ]]; then
         echo "   偵測到本地檔案，嘗試續傳..."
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
# 模式 A: Action Artifact
# ==========================================================
if [[ "${MODE}" == "action" ]]; then
    echo "🚀 [Action 模式] 儲存庫: ${OWNER}/${REPO_NAME}"
    echo "🔎 正在查詢 Artifact ID (Run ID: ${PARAM_ID_OR_TAG})..."

    LIST_URL="${API_BASE}/actions/runs/${PARAM_ID_OR_TAG}/artifacts"
    
    ARTIFACT_ID=$(curl -sL -H "${AUTH_HEADER}" -H "${API_VERSION}" "${LIST_URL}" \
        | jq -r --arg NAME "${PARAM_NAME}" '.artifacts[] | select(.name == $NAME) | .id')

    if [[ -z "${ARTIFACT_ID}" ]] || [[ "${ARTIFACT_ID}" == "null" ]]; then
        echo "❌ 錯誤：找不到名稱為 '${PARAM_NAME}' 的 Artifact"
        exit 1
    fi

    echo "✅ 找到 ID: ${ARTIFACT_ID}"
    DOWNLOAD_URL="${API_BASE}/actions/artifacts/${ARTIFACT_ID}/zip"
    
    perform_download_smart "${DOWNLOAD_URL}" "${OUTPUT_FILENAME}" "Accept: application/vnd.github+json"

# ==========================================================
# 模式 B: Release Asset
# ==========================================================
elif [[ "${MODE}" == "release" ]]; then
    echo "🚀 [Release 模式] 儲存庫: ${OWNER}/${REPO_NAME}"
    echo "🔎 正在查詢 Asset ID (Tag: ${PARAM_ID_OR_TAG})..."

    if [[ "${PARAM_ID_OR_TAG}" == "latest" ]]; then
        LIST_URL="${API_BASE}/releases/latest"
    else
        LIST_URL="${API_BASE}/releases/tags/${PARAM_ID_OR_TAG}"
    fi

    ASSET_ID=$(curl -sL -H "${AUTH_HEADER}" -H "${API_VERSION}" "${LIST_URL}" \
        | jq -r --arg NAME "${PARAM_NAME}" '.assets[] | select(.name == $NAME) | .id')

    if [[ -z "${ASSET_ID}" ]] || [[ "${ASSET_ID}" == "null" ]]; then
        echo "❌ 錯誤：找不到名稱為 '${PARAM_NAME}' 的 Asset"
        exit 1
    fi

    echo "✅ 找到 ID: ${ASSET_ID}"
    DOWNLOAD_URL="${API_BASE}/releases/assets/${ASSET_ID}"

    perform_download_smart "${DOWNLOAD_URL}" "${OUTPUT_FILENAME}" "Accept: application/octet-stream"

else
    echo "❌ 錯誤：未知模式 '${MODE}'"
    print_help
    exit 1
fi

if [[ $? -eq 0 ]]; then
    echo "🎉 所有程序執行完畢: ${OUTPUT_FILENAME}"

    # 計算並顯示 SHA256
    if command -v sha256sum &> /dev/null; then
        echo "🔐 SHA256 check: $(sha256sum "${OUTPUT_FILENAME}" | awk '{print $1}')"
    elif command -v shasum &> /dev/null; then
        echo "🔐 SHA256 check: $(shasum -a 256 "${OUTPUT_FILENAME}" | awk '{print $1}')"
    fi
else
    echo "💥 下載最終失敗，請檢查網路連接。"
    exit 1
fi
