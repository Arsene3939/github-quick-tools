@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul

set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
set "CUR_DIR=%CD%"
if "%CUR_DIR:~-1%"=="\" set "CUR_DIR=%CUR_DIR:~0,-1%"

set "PR_NUMBER="
set "REMOTE_NAME=origin"
set "FORCE=0"

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="--help" goto :usage
if /i "%~1"=="-Help" goto :usage
if "%~1"=="/?" goto :usage
if /i "%~1"=="-Force" (
    set "FORCE=1"
    shift
    goto :parse_args
)
if /i "%~1"=="--force" (
    set "FORCE=1"
    shift
    goto :parse_args
)
if /i "%~1"=="/Force" (
    set "FORCE=1"
    shift
    goto :parse_args
)
if /i "%~1"=="-PrNumber" goto :arg_pr
if /i "%~1"=="--pr" goto :arg_pr
if /i "%~1"=="-Remote" goto :arg_remote
if /i "%~1"=="--remote" goto :arg_remote

rem Positional PrNumber
if not defined PR_NUMBER (
    set "PR_NUMBER=%~1"
    shift
    goto :parse_args
)

echo [錯誤] 未知的參數：%~1
echo.
goto :usage_error

:arg_pr
if "%~2"=="" (
    echo [錯誤] %~1 需要提供 PR 編號。
    goto :usage_error
)
set "PR_NUMBER=%~2"
shift
shift
goto :parse_args

:arg_remote
if "%~2"=="" (
    echo [錯誤] %~1 需要提供遠端名稱（例如 origin）。
    goto :usage_error
)
set "REMOTE_NAME=%~2"
shift
shift
goto :parse_args

:args_done
rem 0. 防呆：禁止直接在工具箱目錄執行（例如誤雙擊 .bat）
if /i "%CUR_DIR%"=="%SCRIPT_DIR%" (
    echo [錯誤] 請勿直接在工具目錄（%SCRIPT_DIR%）中執行此腳本！
    echo        請先 cd 到目標 Git 專案目錄後，再於終端機輸入：%~n0
    pause
    goto :fail
)

rem 驗證 PR 編號格式（若有指定）
if defined PR_NUMBER (
    call :is_digits "%PR_NUMBER%"
    if errorlevel 1 (
        echo [錯誤] PR 編號必須為純數字，收到：%PR_NUMBER%
        goto :fail
    )
)

rem 1. 檢查相依工具
where git >nul 2>&1
if errorlevel 1 (
    echo [錯誤] 找不到 git，請確認 Git 已安裝並加入 PATH。
    goto :fail
)
where gh >nul 2>&1
if errorlevel 1 (
    echo [錯誤] 找不到 gh（GitHub CLI），請確認已安裝並加入 PATH。
    goto :fail
)

rem 2. 檢查目前目錄是否位於有效的 Git repo 內
set "TMP_ROOT=%TEMP%\stp_groot_%RANDOM%%RANDOM%.txt"
git rev-parse --show-toplevel > "%TMP_ROOT%" 2>nul
if errorlevel 1 (
    if exist "%TMP_ROOT%" del /q "%TMP_ROOT%" >nul 2>&1
    echo [錯誤] 目前目錄不是 Git 專案目錄：%CD%
    echo        請切換到目標 repo 目錄後再執行。
    goto :fail
)
set "REPO_ROOT="
for /f "usebackq delims=" %%L in ("%TMP_ROOT%") do set "REPO_ROOT=%%L"
del /q "%TMP_ROOT%" >nul 2>&1
if not defined REPO_ROOT (
    echo [錯誤] 無法判斷 Git 專案根目錄。
    goto :fail
)

set "REPO_ROOT_WIN=%REPO_ROOT:/=\%"
if "%REPO_ROOT_WIN:~-1%"=="\" set "REPO_ROOT_WIN=%REPO_ROOT_WIN:~0,-1%"
if /i "%REPO_ROOT_WIN%"=="%SCRIPT_DIR%" (
    echo [錯誤] 偵測到 Git 根目錄與工具目錄相同（%SCRIPT_DIR%），已中止以防誤操作。
    goto :fail
)

rem 3. 檢查遠端與 GitHub CLI 登入狀態
git remote get-url "%REMOTE_NAME%" >nul 2>&1
if errorlevel 1 (
    echo [錯誤] 目前 repo 找不到遠端 "%REMOTE_NAME%"（可用 -Remote 指定）。
    goto :fail
)

gh auth status >nul 2>&1
if errorlevel 1 (
    echo [錯誤] GitHub CLI（gh）尚未登入，請先執行：gh auth login
    goto :fail
)

set "TMP_REPO=%TEMP%\stp_repo_%RANDOM%%RANDOM%.txt"
gh repo view --json nameWithOwner -q ".nameWithOwner" > "%TMP_REPO%" 2>nul
if errorlevel 1 (
    if exist "%TMP_REPO%" del /q "%TMP_REPO%" >nul 2>&1
    echo [錯誤] 無法辨識此目錄對應的 GitHub 專案，請確認遠端指向有效的 GitHub repo。
    goto :fail
)
set "REPO_NAME="
for /f "usebackq delims=" %%L in ("%TMP_REPO%") do set "REPO_NAME=%%L"
del /q "%TMP_REPO%" >nul 2>&1
echo 目標專案：%REPO_NAME%（%REPO_ROOT_WIN%）

rem 4. 檢查工作區是否有未提交的修改，避免切換分支時遺失變更
if "%FORCE%"=="1" goto :skip_dirty_check

set "TMP_GIT=%TEMP%\stp_pr_git_%RANDOM%%RANDOM%.txt"
git status --porcelain > "%TMP_GIT%"
if errorlevel 1 (
    if exist "%TMP_GIT%" del /q "%TMP_GIT%" >nul 2>&1
    echo [錯誤] 無法檢查 git 工作區狀態。
    goto :fail
)
set "GIT_SIZE=0"
for %%F in ("%TMP_GIT%") do set "GIT_SIZE=%%~zF"
del /q "%TMP_GIT%" >nul 2>&1
if not "%GIT_SIZE%"=="0" (
    echo [錯誤] 目前工作區有未提交的變更，請先 commit / stash，或加上 -Force 強制切換。
    goto :fail
)

:skip_dirty_check
rem 5. 取得目標 PR 資訊（未指定編號則自動抓取最新開啟中的 PR）
set "PR_STATE=OPEN"
set "PR_IS_DRAFT=false"
set "PR_BASE="
set "PR_HEAD="
set "PR_TITLE="

if defined PR_NUMBER goto :query_specific_pr

echo.
echo ==^> 查詢最新開啟中的 PR
set "TMP_PR=%TEMP%\stp_pr_list_%RANDOM%%RANDOM%.txt"
gh pr list --state open --limit 1 --json number,isDraft,baseRefName,headRefName,title -q ".[] | .number, .isDraft, .baseRefName, .headRefName, .title" > "%TMP_PR%"
if errorlevel 1 (
    if exist "%TMP_PR%" del /q "%TMP_PR%" >nul 2>&1
    echo [錯誤] 無法查詢 PR 清單，請確認目前目錄屬於有效的 GitHub repo 且具備讀取權限。
    goto :fail
)
set "PR_SIZE=0"
for %%F in ("%TMP_PR%") do set "PR_SIZE=%%~zF"
if "%PR_SIZE%"=="0" (
    del /q "%TMP_PR%" >nul 2>&1
    echo [錯誤] 此 repo 目前沒有開啟中的 PR。
    goto :fail
)

for /f "usebackq tokens=1* delims=:" %%A in (`findstr /n "^" "%TMP_PR%"`) do (
    if "%%A"=="1" set "PR_NUMBER=%%B"
    if "%%A"=="2" set "PR_IS_DRAFT=%%B"
    if "%%A"=="3" set "PR_BASE=%%B"
    if "%%A"=="4" set "PR_HEAD=%%B"
    if "%%A"=="5" set "PR_TITLE=%%B"
)
del /q "%TMP_PR%" >nul 2>&1

if not defined PR_NUMBER (
    echo [錯誤] 此 repo 目前沒有開啟中的 PR。
    goto :fail
)
goto :show_pr_info

:query_specific_pr
echo.
echo ==^> 查詢 PR #%PR_NUMBER% 資訊
set "TMP_PR=%TEMP%\stp_pr_view_%RANDOM%%RANDOM%.txt"
gh pr view %PR_NUMBER% --json state,isDraft,baseRefName,headRefName,title -q ".state, .isDraft, .baseRefName, .headRefName, .title" > "%TMP_PR%"
if errorlevel 1 (
    if exist "%TMP_PR%" del /q "%TMP_PR%" >nul 2>&1
    echo [錯誤] 找不到 PR #%PR_NUMBER%，請確認 PR 編號正確。
    goto :fail
)
for /f "usebackq tokens=1* delims=:" %%A in (`findstr /n "^" "%TMP_PR%"`) do (
    if "%%A"=="1" set "PR_STATE=%%B"
    if "%%A"=="2" set "PR_IS_DRAFT=%%B"
    if "%%A"=="3" set "PR_BASE=%%B"
    if "%%A"=="4" set "PR_HEAD=%%B"
    if "%%A"=="5" set "PR_TITLE=%%B"
)
del /q "%TMP_PR%" >nul 2>&1

if /i not "%PR_STATE%"=="OPEN" (
    if "%FORCE%"=="0" (
        echo [錯誤] PR #%PR_NUMBER% 目前狀態為 %PR_STATE%（非 OPEN）。若仍要拉取請加上 -Force。
        goto :fail
    )
    echo [警告] PR #%PR_NUMBER% 目前狀態為 %PR_STATE%，因指定 -Force 繼續拉取。
)

:show_pr_info
set "DRAFT_TAG="
if /i "%PR_IS_DRAFT%"=="true" set "DRAFT_TAG=[Draft] "
setlocal EnableDelayedExpansion
echo 鎖定 PR #!PR_NUMBER!：!DRAFT_TAG!!PR_TITLE!
echo 分支流向：!PR_HEAD! -^> !PR_BASE!
endlocal

rem 6. 拉取 PR 最新提交並切到本地測試分支
set "LOCAL_BRANCH=pr-%PR_NUMBER%"
echo.
echo ==^> 拉取 PR #%PR_NUMBER% 最新提交並切換到 %LOCAL_BRANCH%
git fetch "%REMOTE_NAME%" "pull/%PR_NUMBER%/head"
if errorlevel 1 (
    echo [錯誤] 步驟失敗（ExitCode=%ERRORLEVEL%）：拉取 PR #%PR_NUMBER%
    goto :fail
)

if "%FORCE%"=="1" (
    git checkout -f -B "%LOCAL_BRANCH%" FETCH_HEAD
) else (
    git checkout -B "%LOCAL_BRANCH%" FETCH_HEAD
)
if errorlevel 1 (
    echo [錯誤] 步驟失敗（ExitCode=%ERRORLEVEL%）：切換到 %LOCAL_BRANCH%
    goto :fail
)

set "TMP_COMMIT=%TEMP%\stp_pr_commit_%RANDOM%%RANDOM%.txt"
git log -1 --oneline > "%TMP_COMMIT%"
set "HEAD_COMMIT="
for /f "usebackq delims=" %%L in ("%TMP_COMMIT%") do set "HEAD_COMMIT=%%L"
del /q "%TMP_COMMIT%" >nul 2>&1

setlocal EnableDelayedExpansion
echo 目前分支：!LOCAL_BRANCH!
echo 目前提交：!HEAD_COMMIT!
endlocal
echo 完成！

endlocal
exit /b 0

:is_digits
set "VAL=%~1"
if not defined VAL exit /b 1
for /f "delims=0123456789" %%A in ("%VAL%") do exit /b 1
exit /b 0

:usage
echo 用法：%~n0 [PrNumber] [-Remote origin] [-Force]
echo.
echo 說明：
echo   在目前工作目錄所在的 GitHub repo 拉取最新（或指定）PR 的提交並切換至 pr-^<編號^> 分支。
echo.
echo 範例：
echo   %~n0              （自動拉取最新開啟中的 PR）
echo   %~n0 3            （拉取 PR #3）
echo   %~n0 3 -Force     （忽略未提交變更或已關閉狀態強制切換）
endlocal
exit /b 0

:usage_error
echo 用法：%~n0 [PrNumber] [-Remote origin] [-Force]
goto :fail

:fail
endlocal
exit /b 1
