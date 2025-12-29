# GitHub Artifact & Release Downloader

這是一套功能強大的 Bash 腳本工具，專為從 GitHub 自動化下載 **Action Artifacts (構建產物)** 與 **Release Assets (發布檔案)** 而設計。

主要特色是整合了 **Aria2** 進行多線程加速下載，並支援斷點續傳與 SHA256 校驗。

## ✨ 主要功能

*   **🚀 極速下載**：優先使用 `aria2c` 開啟 16 線程並發下載，顯著提升速度。
*   **🛡️ 智慧備援**：若 `aria2c` 遭遇問題 (如網路環境限制)，自動降級為標準 `curl` 模式確保下載成功。
*   **🔄 斷點續傳**：無論使用哪種模式，均支援中斷後繼續下載，節省時間與流量。
*   **📦 自動安裝**：`universal` 腳本可自動檢測 Linux 發行版 (Ubuntu/CentOS/Arch/Alpine) 並安裝所需套件。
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

由於下載 Action Artifacts 通常需要權限，且為了避免 API 速率限制 (Rate Limit)，請務必申請 Token。

1.  登入 GitHub，進入 **Settings (設定)**。
2.  在左側選單最下方找到 **Developer settings**。
3.  選擇 **Personal access tokens** -> **Tokens (classic)**。
4.  點擊 **Generate new token** -> **Generate new token (classic)**。
5.  **Note** 欄位隨意填寫 (例如 `Downloader Script`)。
6.  **Expiration** (過期時間) 依需求設定 (建議設定期限以保安全)。
7.  🔥 **Select scopes (關鍵步驟)**：
    *   **必須勾選 `repo`** (Full control of private repositories)。
    *   如果是下載公開庫，至少需勾選 `public_repo` (但建議直接勾 `repo` 以免權限不足)。
8.  點擊底部的 **Generate token**。
9.  ⚠️ **複製您的 Token** (開頭通常是 `ghp_...`)，頁面關閉後就看不到了！

### 2. 設定腳本

使用文字編輯器 (如 `vim` 或 `nano`) 開啟您要使用的腳本 (推薦 `gh_download_universal.sh`)。

找到檔案最上方的設定區塊，填入您的資訊：

```bash
# --- ⬇️⬇️⬇️ 請在此處設定您的固定變數 ⬇️⬇️⬇️ ---

# 1. 填入剛才申請的 Token
GITHUB_TOKEN="ghp_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"

# 2. 填入您的 GitHub 帳號名稱 或 組織名稱 (Organization)
OWNER="YourUsername"

# --- ⬆️⬆️⬆️ 設定結束 ⬆️⬆️⬆️ ---
```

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
./gh_download_universal.sh action <倉庫名> <Run ID> <Artifact名稱> <輸出檔名>
```

**範例：**
從 `my-project` 倉庫的 Run ID `123456789` 中，下載名為 `build-output` 的產物，存為 `app.zip`。

```bash
./gh_download_universal.sh action my-project 123456789 build-output app.zip
```

### 🅱️ 下載 Release Asset (發布檔案)

用於下載 Releases 頁面中的正式發布檔。

**語法：**
```bash
./gh_download_universal.sh release <倉庫名> <Tag或latest> <Asset名稱> <輸出檔名>
```

**範例 1：下載最新版 (Latest)**
從 `helper-tool` 倉庫下載最新發布的 `setup.exe`。

```bash
./gh_download_universal.sh release helper-tool latest setup.exe installer.exe
```

**範例 2：下載指定版本**
下載 `v1.0.0` 版本的 `source.tar.gz`。

```bash
./gh_download_universal.sh release helper-tool v1.0.0 source.tar.gz src.tar.gz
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

**Q3: 下載後的 SHA256 不匹配？**
*   請檢查下載過程中是否有報錯。如果是 Action Artifact，GitHub 下載下來的通常是 ZIP 壓縮包，請確認您比對的是 ZIP 檔本身的 Hash，而不是解壓後的檔案。

## 📜 License

MIT License
