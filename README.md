# GitHub Artifact & Release Downloader

[[English](README.md) | [中文](README_zh.md)]

A powerful Bash script tool designed to automate the downloading of **Action Artifacts** and **Release Assets** from GitHub.

The main feature is the integration of **Aria2** for multi-threaded accelerated downloading, with support for resumable downloads and SHA256 verification.

## ✨ Key Features

*   **🚀 High-Speed Download**: Prioritizes `aria2c` with 16 concurrent connections for significantly faster speeds.
*   **🛡️ Smart Fallback**: Automatically downgrades to standard `curl` mode if `aria2c` encounters issues (e.g., network restrictions), ensuring download success.
*   **🔄 Resumable Downloads**: Supports resuming interrupted downloads in both modes, saving time and bandwidth.
*   **📦 Auto-Installation**: The `gh_download_universal.sh` script automatically detects Linux distributions (Ubuntu/CentOS/Arch/Alpine) and installs required packages.
*   **⚙️ Flexible Configuration**: Supports 4 configuration methods: **Flags**, **Environment Variables**, **.env file**, and **Script Variables**, adapting to various usage scenarios.
*   **🔐 Security Verification**: Automatically calculates and displays the SHA256 hash of the downloaded file for integrity checks.
*   **🆔 Auto-Resolution**: Just provide a Tag or Run ID, and the script automatically queries the API for the real file ID.

## 📂 File Description

| File Name                      | Description (Recommendation)                                                                 |
| :----------------------------- | :------------------------------------------------------------------------------------------- |
| **`gh_download_universal_en.sh`** | **⭐⭐⭐ (Recommended)**<br>Universal version. Integrates all features including environment detection, auto-install dependencies, Aria2 acceleration, and Curl fallback. |
| `gh_download_aria2.sh`         | **⭐⭐**<br>Aria2-only version. Suitable for users who confirm Aria2 is installed and want a lightweight script. |
| `gh_download_curl.sh`          | **⭐**<br>Pure Curl version. Does not rely on Aria2, suitable for highly restricted environments (e.g., embedded systems). |

---

## 🛠️ Prerequisites

Before using the script, you need to obtain GitHub access permissions (Token).

### 1. Generate GitHub Personal Access Token (PAT)

Since downloading Action Artifacts usually requires permissions and to avoid API Rate Limits, it is recommended to apply for a Token.

1.  Log in to GitHub, go to **Settings** -> **Developer settings**.
2.  Select **Personal access tokens** -> **Tokens (classic)**.
3.  Click **Generate new token (classic)**.
4.  **Select scopes**:
    *   **Must check `repo`** (Full control of private repositories).
    *   For public repositories, at least check `public_repo`.
5.  Generate and copy the Token (e.g., `ghp_...`).

---

## ⚙️ Configuration

This script supports multiple configuration methods. The system will automatically read them in the following **Priority Order**. Execution proceeds as long as one method is configured.

Priority: **1. Command Flags** > **2. Shell Env Vars** > **3. .env File** > **4. Script Defaults**

### Method 1: Command Flags [Recommended for one-off execution]
Pass parameters directly when running the command. Most flexible.

```bash
./gh_download_universal.sh --token="ghp_xxxx" --owner="MyUserName" release ...
# Or use short flags
./gh_download_universal.sh -t "ghp_xxxx" -o "MyUserName" release ...
```

### Method 2: Environment Variables [Recommended for CI/CD]
Suitable for CI/CD workflows or script automation.

```bash
export GITHUB_TOKEN="ghp_xxxx"
export OWNER="MyUserName"
./gh_download_universal.sh release ...

# Or inline execution
GITHUB_TOKEN="ghp_xxxx" OWNER="MyUserName" ./gh_download_universal.sh release ...
```

### Method 3: .env File [Recommended for long-term development]
Create a `.env` file in the same directory as the script with the following content:

```dotenv
GITHUB_TOKEN="ghp_xxxx"
OWNER="MyUserName"
```

The script will automatically load this file upon execution.

### Method 4: Script Defaults (Legacy)
Directly edit the script file (e.g., `gh_download_universal.sh`) and modify the variable block at the top.
*This value is used only if none of the above three methods are configured.*

---

## 💻 Usage

Grant execution permission to the script:
```bash
chmod +x gh_download_universal.sh
```

### 🅰️ Download Action Artifact (CI/CD Artifacts)

Used for downloading files generated after GitHub Actions runs (e.g., compiled binaries, logs).

**Syntax:**
```bash
./gh_download_universal.sh action <REPO> <RUN_ID> <ARTIFACT_NAME> <OUTPUT_FILENAME> [Flags...]
```

**Example:**
Download the artifact named `build-output` from Run ID `123456789` of the `my-project` repository and save it as `app.zip`.

```bash
# Assuming Token is configured via Env or .env
./gh_download_universal.sh action my-project 123456789 build-output app.zip
```

### 🅱️ Download Release Asset

Used for downloading official release files from the Releases page.

**Syntax:**
```bash
./gh_download_universal.sh release <REPO> <TAG/latest> <ASSET_NAME> <OUTPUT_FILENAME> [Flags...]
```

**Example: Download Latest Version**
Download `setup.exe` from the latest release of the `helper-tool` repository.

```bash
# Use Flags to specify Token and Owner (Overrides defaults)
./gh_download_universal.sh --owner="OtherUser" release helper-tool latest setup.exe installer.exe
```

---

## ❓ FAQ

**Q1: What if `errorCode=24 Authorization failed` appears?**
*   This is caused by S3 redirection authentication conflicts. Please ensure you are using the latest version of `gh_download_universal.sh` or `gh_download_aria2.sh`, as we have fixed this issue (changed to resolving URL before downloading).

**Q2: Script says `jq` or `aria2c` is missing?**
*   `gh_download_universal.sh` attempts to install them automatically. If installation fails, manually run:
    *   Ubuntu/Debian: `sudo apt install jq aria2`
    *   CentOS/RHEL: `sudo yum install jq aria2` (May need EPEL: `sudo yum install epel-release`)
    *   MacOS: `brew install jq aria2`

**Q3: If I define both .env and Environment Variables, which one takes effect?**
*   **Shell Environment Variables** take priority. This design allows you to temporarily override settings via command line without modifying `.env`.

## 📜 License

MIT License
