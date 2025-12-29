#!/bin/bash

# ==========================================================
# GitHub 通用 API 下載腳本 (Aria2 多線程加速版)
# ==========================================================

# --- ⬇️⬇️⬇️ 請在此處設定您的固定變數 ⬇️⬇️⬇️ ---

# 您的 Personal Access Token (PAT)，必須具有 'repo' 權限
# 警告：請勿將帶有此 Token 的腳本上傳到公共儲存庫！
GITHUB_TOKEN="ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE"

# 您的 GitHub 使用者名稱或組織 (Organization) 名稱
OWNER="YourGitHubUsernameOrOrg"

# --- ⬆️⬆️⬆️ 設定結束 ⬆️⬆️⬆️ ---


# --- 幫助與用法 ---
print_help() {
    echo "=========================================================="
    echo " GitHub API 下載工具 (Aria2 加速版)"
    echo "=========================================================="
    echo "說明: 使用 curl 獲取連結，並使用 aria2c 進行多線程加速下載。"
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
if [[ "${GITHUB_TOKEN}" == "ghp_YOUR_PERSONAL_ACCESS_TOKEN_HERE" ]] || [[ -z "${GITHUB_TOKEN}" ]]; then
    echo "❌ 錯誤：請先編輯腳本設定有效的 GITHUB_TOKEN"
    exit 1
fi
if [[ "${OWNER}" == "YourGitHubUsernameOrOrg" ]] || [[ -z "${OWNER}" ]]; then
    echo "❌ 錯誤：請先編輯腳本設定正確的 OWNER"
    exit 1
fi
if ! command -v jq &> /dev/null; then
    echo "❌ 錯誤：系統未安裝 'jq'，請執行 'sudo apt install jq'"
    exit 1
fi
if ! command -v aria2c &> /dev/null; then
    echo "❌ 錯誤：系統未安裝 'aria2c'，請執行 'sudo apt install aria2'"
    exit 1
fi

# --- 參數解析 ---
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

# --- API 通用 Header (Curl 用) ---
AUTH_HEADER="Authorization: Bearer ${GITHUB_TOKEN}"
API_VERSION="X-GitHub-Api-Version: 2022-11-28"
API_BASE="https://api.github.com/repos/${OWNER}/${REPO_NAME}"
ACCEPT_JSON="Accept: application/vnd.github+json"

# ==========================================================
# 通用函數：執行 Aria2 下載 (修正重定向問題)
# ==========================================================
perform_download() {
    local INITIAL_URL=$1
    local OUT_FILE=$2
    local ACCEPT_HEADER=$3

    echo "🔄 正在解析最終下載路徑 (防止 S3 驗證錯誤)..."
    
    # 步驟 1: 使用 curl 獲取重定向後的真實 URL (S3 Signed URL)
    # -I: 僅抓取 Header
    # -w %{url_effective}: 顯示最終 URL
    # -L: 跟隨重定向 (GitHub API -> S3)
    # -o /dev/null: 不輸出內容
    # -s: 靜默模式
    
    # 注意：這裡我們需要確保 curl 跟隨了重定向並抓到了最後的 URL
    # GitHub API 回傳 302 Found，Location 是 S3 URL。
    # 為了安全，我們讓 curl 去 "試探" 一次重定向，但不傳送內容。
    
    # 方法 A: 抓取 Location Header (無須下載)
    # 只有當 curl 版本夠新才支援 %{redirect_url}，保守起見我們用 grep Location
    
    # 更穩定的方法：直接請求並讓 curl 告訴我們最終去哪了
    # 但我們只想知道 URL，不想下載。
    
    echo "   原始連結: ${INITIAL_URL}"
    
    # 取得最終下載連結
    # 我們使用 curl -w %{redirect_url} 來抓取第一層重定向 (通常 GitHub API 就只轉一次)
    # 如果是舊版 curl，可能需要用 -I 解析 Header。
    
    FINAL_URL=$(curl -s -L -I -o /dev/null -w '%{url_effective}' \
        -H "${AUTH_HEADER}" \
        -H "${API_VERSION}" \
        -H "${ACCEPT_HEADER}" \
        "${INITIAL_URL}")
        
    if [[ -z "${FINAL_URL}" ]] || [[ "${FINAL_URL}" == "${INITIAL_URL}" ]]; then
        # 如果網址沒變，可能是因為沒有重定向 (也就是失敗了?) 或者 curl 沒跟隨
        # 嘗試直接從 Header 抓 Location (針對某些 API 回應 302 的情況)
        FINAL_URL=$(curl -s -I \
            -H "${AUTH_HEADER}" \
            -H "${API_VERSION}" \
            -H "${ACCEPT_HEADER}" \
            "${INITIAL_URL}" | grep -i "location:" | awk '{print $2}' | tr -d '\r')
    fi

    # 如果還是空的，表示有問題
    if [[ -z "${FINAL_URL}" ]]; then
        echo "❌ 解析下載連結失敗，請檢查 Token 或網路。"
        return 1
    fi

    echo "✅ 取得最終連結 (S3 Signed URL)"
    
    # 步驟 2: 使用 Aria2 下載最終連結
    # 重要：這裡 **不需要** 再帶 Authorization Header，因為 S3 URL 已經包含簽名
    # 帶了反而會導致 AWS 報錯 (ErrorCode=24 Authorization failed)
    
    echo "⚡ 啟動 Aria2 下載..."
    local DIRNAME=$(dirname "${OUT_FILE}")
    local BASENAME=$(basename "${OUT_FILE}")

    # 確保目錄存在
    mkdir -p "${DIRNAME}"

    aria2c -c -x 16 -s 16 \
        -d "${DIRNAME}" \
        -o "${BASENAME}" \
        --console-log-level=warn \
        --summary-interval=0 \
        "${FINAL_URL}"
    
    return $?
}

# ==========================================================
# 模式 A: Action Artifact
# ==========================================================
if [[ "${MODE}" == "action" ]]; then
    echo "🚀 [Action 模式] 儲存庫: ${OWNER}/${REPO_NAME}"
    echo "🔎 步驟 1: 查詢 Artifact ID (Run ID: ${PARAM_ID_OR_TAG})..."

    LIST_URL="${API_BASE}/actions/runs/${PARAM_ID_OR_TAG}/artifacts"
    
    # 使用 curl 獲取元數據
    ARTIFACT_ID=$(curl -sL -H "${AUTH_HEADER}" -H "${API_VERSION}" "${LIST_URL}" \
        | jq -r --arg NAME "${PARAM_NAME}" '.artifacts[] | select(.name == $NAME) | .id')

    if [[ -z "${ARTIFACT_ID}" ]] || [[ "${ARTIFACT_ID}" == "null" ]]; then
        echo "❌ 錯誤：找不到名稱為 '${PARAM_NAME}' 的 Artifact"
        exit 1
    fi

    echo "✅ 找到 ID: ${ARTIFACT_ID}"
    echo "📥 步驟 2: 開始下載..."

    DOWNLOAD_URL="${API_BASE}/actions/artifacts/${ARTIFACT_ID}/zip"
    
    # 呼叫下載函數 (Action 的 Accept Header)
    perform_download "${DOWNLOAD_URL}" "${OUTPUT_FILENAME}" "Accept: application/vnd.github+json"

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

    # 使用 curl 獲取元數據
    ASSET_ID=$(curl -sL -H "${AUTH_HEADER}" -H "${API_VERSION}" "${LIST_URL}" \
        | jq -r --arg NAME "${PARAM_NAME}" '.assets[] | select(.name == $NAME) | .id')

    if [[ -z "${ASSET_ID}" ]] || [[ "${ASSET_ID}" == "null" ]]; then
        echo "❌ 錯誤：找不到名稱為 '${PARAM_NAME}' 的 Asset"
        exit 1
    fi

    echo "✅ 找到 ID: ${ASSET_ID}"
    echo "📥 步驟 2: 開始下載..."

    DOWNLOAD_URL="${API_BASE}/releases/assets/${ASSET_ID}"

    # 呼叫下載函數 (Release Asset 需要 octet-stream)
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
    exit 1
fi
