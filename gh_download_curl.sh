#!/bin/bash

# ==========================================================
# GitHub 通用 API 下載腳本 (支援自動斷點續傳)
# ==========================================================

# --- ⬇️⬇️⬇️ 設定讀取邏輯 (優先級: Flags > Env > .env > Script) ⬇️⬇️⬇️ ---

# 1. 保存 Shell 環境變數 (避免被 .env 覆蓋)
SHELL_TOKEN="${GITHUB_TOKEN}"
SHELL_OWNER="${OWNER}"

# 2. 載入 .env 檔案 (若存在)
if [[ -f ".env" ]]; then
    # 靜默載入 .env
    set -a
    source .env 2>/dev/null
    set +a
fi

# 3. 腳本內部預設變數 (User Config)
# 若您希望將配置寫死在腳本，請修改此處。留空或保留預設值則會依賴 Env/.env
SCRIPT_TOKEN="ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE"
SCRIPT_OWNER="YourGitHubUsernameOrOrg"

# 4. 變數整合
# 還原 Shell 變數 (Shell > .env)
# 只有當 Shell 變數非空時才還原，確保 "export一次行" 生效
if [[ -n "${SHELL_TOKEN}" ]]; then GITHUB_TOKEN="${SHELL_TOKEN}"; fi
if [[ -n "${SHELL_OWNER}" ]]; then OWNER="${SHELL_OWNER}"; fi

# 檢查是否需要 fallback 到腳本變數
# 定義判斷佔位符的邏輯
is_placeholder() {
    [[ -z "$1" ]] || [[ "$1" == "ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE" ]] || [[ "$1" == "YourGitHubUsernameOrOrg" ]]
}

# 若 GITHUB_TOKEN 無效，嘗試使用 SCRIPT_TOKEN
if is_placeholder "${GITHUB_TOKEN}"; then
    if ! is_placeholder "${SCRIPT_TOKEN}"; then
        GITHUB_TOKEN="${SCRIPT_TOKEN}"
    fi
fi

# 若 OWNER 無效，嘗試使用 SCRIPT_OWNER
if is_placeholder "${OWNER}"; then
    if ! is_placeholder "${SCRIPT_OWNER}"; then
        OWNER="${SCRIPT_OWNER}"
    fi
fi

# (Flags 將在後續參數解析階段覆蓋上述設定)
# --- ⬆️⬆️⬆️ 設定結束 ⬆️⬆️⬆️ ---


# --- 幫助與用法 ---
print_help() {
    echo "=========================================================="
    echo " GitHub API 下載工具 (Curl 斷點續傳版)"
    echo "=========================================================="
    echo "說明: 自動獲取新下載連結，並針對本地未完成的檔案進行續傳。"
    echo ""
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

# --- 基礎檢查 ---

if ! command -v jq &> /dev/null; then
    echo "❌ 錯誤：系統未安裝 'jq'，請執行 'sudo apt install jq'"
    exit 1
fi

# --- 參數解析 ---
# --- 參數解析 (支援 Flags) ---
# 支援格式: --token=xxx, --token xxx, -t xxx
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --token=*) GITHUB_TOKEN="${1#*=}"; shift ;;
        --token|-t) GITHUB_TOKEN="$2"; shift 2 ;;
        --owner=*) OWNER="${1#*=}"; shift ;;
        --owner|-o) OWNER="$2"; shift 2 ;;
        -*) echo "⚠️ 忽略未知選項: $1"; shift ;; 
        *) break ;; # 遇到非 Flag 參數，停止解析 (進入 Mode)
    esac
done

# --- 驗證設定 (Moved here to support Flags) ---
if is_placeholder "${GITHUB_TOKEN}"; then
    echo "❌ 錯誤：未設定 GITHUB_TOKEN (請透過 腳本變數/Env/.env/Flags 設定)"
    exit 1
fi
if is_placeholder "${OWNER}"; then
    echo "❌ 錯誤：未設定 OWNER (請透過 腳本變數/Env/.env/Flags 設定)"
    exit 1
fi

if [[ "$#" -lt 1 ]]; then
    print_help
    exit 0
fi

MODE=$1
shift # 移除 mode，剩餘參數位移

# 幫助選項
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

# --- API 通用 Header ---
AUTH_HEADER="Authorization: Bearer ${GITHUB_TOKEN}"
API_VERSION="X-GitHub-Api-Version: 2022-11-28"
API_BASE="https://api.github.com/repos/${OWNER}/${REPO_NAME}"
ACCEPT_JSON="Accept: application/vnd.github+json"

# ==========================================================
# 通用函數：執行 Curl 下載 (含續傳邏輯)
# ==========================================================
perform_download() {
    local URL=$1
    local OUT_FILE=$2
    local EXTRA_HEADER=$3

    # 檢查本地是否已有檔案，決定是否啟用續傳 (-C -)
    local CURL_OPTS=""
    if [[ -f "${OUT_FILE}" ]]; then
        echo "🔄 偵測到本地檔案 '${OUT_FILE}'，嘗試斷點續傳..."
        CURL_OPTS="-C -"
    fi

    # 執行下載
    # --fail: 遇到 HTTP 錯誤不輸出內容
    # -L: 跟隨重定向
    curl -L --fail ${CURL_OPTS} \
        -H "${AUTH_HEADER}" \
        -H "${API_VERSION}" \
        -H "${EXTRA_HEADER}" \
        -o "${OUT_FILE}" \
        "${URL}"
    
    return $?
}

# ==========================================================
# 模式 A: Action Artifact
# ==========================================================
if [[ "${MODE}" == "action" ]]; then
    echo "🚀 [Action 模式] 儲存庫: ${OWNER}/${REPO_NAME}"
    echo "🔎 步驟 1: 查詢 Artifact ID (Run ID: ${PARAM_ID_OR_TAG})..."

    LIST_URL="${API_BASE}/actions/runs/${PARAM_ID_OR_TAG}/artifacts"
    ARTIFACT_ID=$(curl -sL -H "${AUTH_HEADER}" -H "${API_VERSION}" "${LIST_URL}" \
        | jq -r --arg NAME "${PARAM_NAME}" '.artifacts[] | select(.name == $NAME) | .id')

    if [[ -z "${ARTIFACT_ID}" ]] || [[ "${ARTIFACT_ID}" == "null" ]]; then
        echo "❌ 錯誤：找不到名稱為 '${PARAM_NAME}' 的 Artifact"
        exit 1
    fi

    echo "✅ 找到 ID: ${ARTIFACT_ID}"
    echo "📥 步驟 2: 開始下載..."

    DOWNLOAD_URL="${API_BASE}/actions/artifacts/${ARTIFACT_ID}/zip"
    
    # 呼叫下載函數 (Action 不需要額外特殊 Header，用 JSON 即可)
    perform_download "${DOWNLOAD_URL}" "${OUTPUT_FILENAME}" "${ACCEPT_JSON}"

# ==========================================================
# 模式 B: Release Asset
# ==========================================================
elif [[ "${MODE}" == "release" ]]; then
    echo "🚀 [Release 模式] 儲存庫: ${OWNER}/${REPO_NAME}"
    echo "🔎 步驟 1: 查詢 Asset ID (Tag: ${PARAM_ID_OR_TAG})..."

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
    echo "📥 步驟 2: 開始下載..."

    DOWNLOAD_URL="${API_BASE}/releases/assets/${ASSET_ID}"

    # 呼叫下載函數 (Release Asset 需要 octet-stream Header)
    perform_download "${DOWNLOAD_URL}" "${OUTPUT_FILENAME}" "Accept: application/octet-stream"

else
    echo "❌ 錯誤：未知模式 '${MODE}'"
    print_help
    exit 1
fi

# --- 結果檢查 ---
if [[ $? -eq 0 ]]; then
    echo "✨ 下載完成: ${OUTPUT_FILENAME}"
    
    # 計算並顯示 SHA256
    if command -v sha256sum &> /dev/null; then
        echo "🔐 SHA256 check: $(sha256sum "${OUTPUT_FILENAME}" | awk '{print $1}')"
    elif command -v shasum &> /dev/null; then
        echo "🔐 SHA256 check: $(shasum -a 256 "${OUTPUT_FILENAME}" | awk '{print $1}')"
    fi
else
    echo "💥 下載失敗"
    # 如果是續傳失敗（例如 416 Range Not Satisfiable），可能需要提示用戶刪除重試
    if [[ -f "${OUTPUT_FILENAME}" ]]; then
        echo "💡 提示：如果續傳持續失敗，請嘗試刪除 '${OUTPUT_FILENAME}' 後重新執行腳本。"
    fi
    exit 1
fi