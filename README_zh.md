# GitHub Artifact & Release Downloader

[[English](README.md) | [中文](README_zh.md)]

這是一套功能強大的 Bash 腳本工具，專為從 GitHub 自動化下載 **Action Artifacts (構建產物)** 與 **Release Assets (發布檔案)** 而設計。

主要特色是整合了 **Aria2** 進行多線程加速下載，並支援斷點續傳與 SHA256 校驗。

## ✨ 主要功能

*   **🚀 極速下載**：優先使用 `aria2c` 開啟 16 線程並發下載，顯著提升速度。
*   **🛡️ 智慧備援**：若 `aria2c` 遭遇問題 (如網路環境限制)，自動降級為標準 `curl` 模式確保下載成功。
*   **🔄 斷點續傳**：無論使用哪種模式，均支援中斷後繼續下載，節省時間與流量。
*   **📦 自動安裝**：`gh_download_universal.sh` 可自動檢測 Linux 發行版 (Ubuntu/CentOS/Arch/Alpine) 並安裝所需套件。
*   **⚙️ 靈活配置**：支援 **指令參數 (Flags)**、**環境變數 (Env)**、**.env 檔案** 與 **腳本變數** 四種配置方式，適應各種使用場景。
*   **🔐 安全校驗**：下載完成後自動計算並顯示檔案的 SHA256 雜湊值 (Hash)，確保檔案完整性。
*   **🆔 自動解析**：只需提供 Tag 或 Run ID，腳本會自動透過 API 查詢真實的檔案 ID。

## 📂 檔案說明

| 檔案名稱                       | 說明 (推薦程度)                                                                                |
| :----------------------------- | :--------------------------------------------------------------------------------------------- |
| **`gh_download_universal.sh`** | **⭐⭐⭐ (推薦)**<br>通用版。整合了所有功能，包含環境檢測、自動安裝依賴、Aria2 加速與 Curl 備援。 |
| `gh_download_aria2.sh`         | **⭐⭐**<br>僅使用 Aria2 下載的版本。適合確定環境已有 Aria2 且追求極簡的用戶。                   |
| `gh_download_curl.sh`           | **⭐**<br>純 Curl 版本。不依賴 Aria2，適合極度受限的環境 (如嵌入式系統)。                       |

---

## 🛠️ 事前準備 (Prerequisites)

在使用腳本前，您需要先取得 GitHub 的存取權限 (Token)。

### 1. 產生 GitHub Personal Access Token (PAT)

由於下載 Action Artifacts 通常需要權限，且為了避免 API 速率限制 (Rate Limit)，建議申請 Token。

1.  登入 GitHub，進入 **Settings** -> **Developer settings**。
2.  選擇 **Personal access tokens** -> **Tokens (classic)**。
3.  點擊 **Generate new token (classic)**。
4.  **Select scopes**：
    *   **必須勾選 `repo`** (Full control of private repositories)。
    *   若是公開庫，至少需勾選 `public_repo`。
5.  產生並複製 Token (例如 `ghp_...`)。

---

## ⚙️ 配置方式 (Configuration)

本腳本支援多種配置方式，系統將依下列 **優先順序 (Priority)** 自動讀取，只要有一種配置成功即可執行。

優先級： **1. 指令參數 (Flags)** > **2. Shell 環境變數** > **3. .env 檔案** > **4. 腳本內固定變數**

### 方式 1：指令參數 (Flags) [推薦用於單次執行]
直接在執行指令時帶入參數，最為靈活。

```bash
./gh_download_universal.sh --token="ghp_xxxx" --owner="MyUserName" release ...
# 或使用簡寫
./gh_download_universal.sh -t "ghp_xxxx" -o "MyUserName" release ...
```

### 方式 2：Shell 環境變數 (Environment Variables) [推薦用於 CI/CD]
適合在 CI/CD 流程或腳本自動化中使用。

```bash
export GITHUB_TOKEN="ghp_xxxx"
export OWNER="MyUserName"
./gh_download_universal.sh release ...

# 或一次性執行 (Inline)
GITHUB_TOKEN="ghp_xxxx" OWNER="MyUserName" ./gh_download_universal.sh release ...
```

### 方式 3：.env 設定檔 [推薦用於長期開發]
在腳本相同目錄下建立 `.env` 檔案，內容如下：

```dotenv
GITHUB_TOKEN="ghp_xxxx"
OWNER="MyUserName"
```

腳本執行時會自動載入此檔案。

### 方式 4：腳本內固定變數 (Legacy)
直接編輯腳本檔案 (如 `gh_download_universal.sh`)，修改頂部的變數區塊。
*若以上三種方式皆未設定，才會使用此處的數值。*

---

## 💻 使用方法 (Usage)

賦予腳本執行權限：
```bash
chmod +x gh_download_universal.sh
```

### 🅰️ 下載 Action Artifact (CI/CD 產物)

用於下載 GitHub Actions 執行後產生的檔案 (例如編譯好的執行檔、Log 等)。

**語法：**
```bash
./gh_download_universal.sh action <倉庫名> <Run ID> <Artifact名稱> <輸出檔名> [Flags...]
```

**範例：**
從 `my-project` 倉庫的 Run ID `123456789` 中，下載名為 `build-output` 的產物，存為 `app.zip`。

```bash
# 假設已透過環境變數或 .env 設定好 Token
./gh_download_universal.sh action my-project 123456789 build-output app.zip
```

### 🅱️ 下載 Release Asset (發布檔案)

用於下載 Releases 頁面中的正式發布檔。

**語法：**
```bash
./gh_download_universal.sh release <倉庫名> <Tag或latest> <Asset名稱> <輸出檔名> [Flags...]
```

**範例：下載最新版 (Latest)**
從 `helper-tool` 倉庫下載最新發布的 `setup.exe`。

```bash
# 使用 Flags 指定 Token 與 Owner (覆蓋預設值)
./gh_download_universal.sh --owner="OtherUser" release helper-tool latest setup.exe installer.exe
```

---

## ❓ 常見問題 (FAQ)

**Q1: 出現 `errorCode=24 Authorization failed` 怎麼辦？**
*   這是因為 S3 重定向驗證衝突導致的。請確保您使用的是最新版的 `gh_download_universal.sh` 或 `gh_download_aria2.sh`，我們已經修復了這個問題 (改為先解析 URL 再下載)。

**Q2: 腳本提示缺少 `jq` 或 `aria2c`？**
*   `gh_download_universal.sh` 會嘗試自動安裝。如果安裝失敗，請手動執行：
    *   Ubuntu/Debian: `sudo apt install jq aria2`
    *   CentOS/RHEL: `sudo yum install jq aria2` (可能需要 EPEL: `sudo yum install epel-release`)
    *   MacOS: `brew install jq aria2`

**Q3: 如果我同時設定了 .env 和環境變數，哪個生效？**
*   **Shell 環境變數** 優先。這設計是為了讓您在不修改 `.env` 的情況下，能透過指令臨時覆蓋設定。

## 📜 License

MIT License
