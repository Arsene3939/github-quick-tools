@echo off
rem --- UTF-8 relaunch wrapper (keep this section ASCII-only) ---
rem cmd.exe mis-reads multibyte lines (lines split mid-way, call/goto landing mid-line) when it
rem switches to code page 65001 after starting under another code page (e.g. 950). So switch
rem first, then run the real script in a child cmd that starts under 65001, and restore the
rem caller's code page afterwards. Double-click detection must happen here, in the parent.
if defined __AMR_UTF8 goto :amr_main
setlocal EnableExtensions EnableDelayedExpansion
set "__AMR_UTF8=1"
set "__AMR_DBLCLICK=0"
set "CCL=!cmdcmdline:"=!"
set "CCL_SUB=!CCL:%~f0=!"
if /i not "!CCL_SUB!"=="!CCL!" set "__AMR_DBLCLICK=1"
set "ORIG_CP="
for /f "tokens=2 delims=:" %%C in ('chcp') do set "ORIG_CP=%%C"
chcp 65001 >nul
setlocal DisableDelayedExpansion
rem Leading "call" keeps the first char unquoted, so cmd /c strips no quotes and the args keep the caller's quoting.
cmd /d /c call "%~f0" %*
set "AMR_RC=%ERRORLEVEL%"
if defined ORIG_CP chcp %ORIG_CP% >nul
endlocal & endlocal & exit /b %AMR_RC%

:amr_main
setlocal EnableExtensions DisableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
rem shift 會連 %%0 一起移動，參數解析後 %%~n0 會變成最後一個參數，故先保存腳本名稱
set "SELF_NAME=%~n0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
set "CUR_DIR=%CD%"
if "%CUR_DIR:~-1%"=="\" set "CUR_DIR=%CUR_DIR:~0,-1%"

set "PR_NUMBER="
set "MERGE_METHOD=merge"
set "REVIEW_COMMENT=LGTM"
set "BASE_BRANCH="
set "REMOTE_NAME=origin"
set "SKIP_APPROVE=0"
set "DELETE_LOCAL_BRANCH=0"
set "AUTO_YES=0"

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="--help" goto :usage
if /i "%~1"=="-Help" goto :usage
if "%~1"=="/?" goto :usage
if /i "%~1"=="-y" (
    set "AUTO_YES=1"
    shift
    goto :parse_args
)
if /i "%~1"=="-Yes" (
    set "AUTO_YES=1"
    shift
    goto :parse_args
)
if /i "%~1"=="--yes" (
    set "AUTO_YES=1"
    shift
    goto :parse_args
)
if /i "%~1"=="-SkipApprove" (
    set "SKIP_APPROVE=1"
    shift
    goto :parse_args
)
if /i "%~1"=="--skip-approve" (
    set "SKIP_APPROVE=1"
    shift
    goto :parse_args
)
if /i "%~1"=="-DeleteLocalBranch" (
    set "DELETE_LOCAL_BRANCH=1"
    shift
    goto :parse_args
)
if /i "%~1"=="--delete-local-branch" (
    set "DELETE_LOCAL_BRANCH=1"
    shift
    goto :parse_args
)
if /i "%~1"=="-PrNumber" goto :arg_pr
if /i "%~1"=="--pr" goto :arg_pr
if /i "%~1"=="-MergeMethod" goto :arg_merge
if /i "%~1"=="--merge-method" goto :arg_merge
if /i "%~1"=="-ReviewComment" goto :arg_comment
if /i "%~1"=="--review-comment" goto :arg_comment
if /i "%~1"=="-BaseBranch" goto :arg_base
if /i "%~1"=="--base-branch" goto :arg_base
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

:arg_merge
if "%~2"=="" (
    echo [錯誤] %~1 需要提供合併方式（merge / squash / rebase）。
    goto :usage_error
)
set "MERGE_METHOD=%~2"
shift
shift
goto :parse_args

:arg_comment
if "%~2"=="" (
    echo [錯誤] %~1 需要提供評論內容。
    goto :usage_error
)
set "REVIEW_COMMENT=%~2"
shift
shift
goto :parse_args

:arg_base
if "%~2"=="" (
    echo [錯誤] %~1 需要提供目標基底分支名稱。
    goto :usage_error
)
set "BASE_BRANCH=%~2"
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
rem 0. 防呆：禁止直接在工具箱目錄執行（例如誤雙擊 .bat；僅雙擊時 pause，終端機 / agent 呼叫不會卡住）
if /i "%CUR_DIR%"=="%SCRIPT_DIR%" (
    echo [錯誤] 請勿直接在工具目錄（%SCRIPT_DIR%）中執行此腳本！
    echo        請先 cd 到目標 Git 專案目錄後，再於終端機輸入：%SELF_NAME%
    if "%__AMR_DBLCLICK%"=="1" pause
    goto :fail
)

rem 驗證 MergeMethod
if /i "%MERGE_METHOD%"=="merge" set "MERGE_METHOD=merge" & goto :merge_ok
if /i "%MERGE_METHOD%"=="squash" set "MERGE_METHOD=squash" & goto :merge_ok
if /i "%MERGE_METHOD%"=="rebase" set "MERGE_METHOD=rebase" & goto :merge_ok
echo [錯誤] MergeMethod 必須為 merge、squash 或 rebase，收到：%MERGE_METHOD%
goto :fail
:merge_ok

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

rem 4. 合併前先檢查本地工作區是否乾淨（避免遠端已合併卻切不回基底分支或 pull 失敗）
set "TMP_GIT=%TEMP%\stp_amr_git_%RANDOM%%RANDOM%.txt"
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
    echo [錯誤] 目前工作區有未提交的變更，已中止操作（避免合併後切換分支或同步失敗）。
    echo        請先 commit / stash 後再執行。
    goto :fail
)

rem 5. 若未指定 PR 編號，先嘗試由目前分支查詢，再辨識 pull-pr 建立的 pr-<編號> 分支，最後檢查 repo 是否僅有單一開啟中的 PR
if defined PR_NUMBER goto :pr_ready

set "DETECTED="
set "TMP_OUT=%TEMP%\stp_amr_pr_%RANDOM%%RANDOM%.txt"
gh pr view --json number -q ".number" > "%TMP_OUT%" 2>nul
if not errorlevel 1 (
    for /f "usebackq delims=" %%L in ("%TMP_OUT%") do set "DETECTED=%%L"
)
if exist "%TMP_OUT%" del /q "%TMP_OUT%" >nul 2>&1

if defined DETECTED (
    call :is_digits "%DETECTED%"
    if not errorlevel 1 (
        set "PR_NUMBER=%DETECTED%"
        echo 自動偵測到目前分支對應的 PR #%DETECTED%
        goto :pr_ready
    )
)

rem Fallback 1：若目前位於 pull-pr 建立的 pr-<編號> 分支
set "TMP_BR=%TEMP%\stp_amr_br_%RANDOM%%RANDOM%.txt"
git branch --show-current > "%TMP_BR%" 2>nul
set "CUR_BRANCH="
for /f "usebackq delims=" %%L in ("%TMP_BR%") do set "CUR_BRANCH=%%L"
if exist "%TMP_BR%" del /q "%TMP_BR%" >nul 2>&1

if not defined CUR_BRANCH goto :fallback_open_prs
set "BR_PREFIX=%CUR_BRANCH:~0,3%"
set "BR_REST=%CUR_BRANCH:~3%"
if /i not "%BR_PREFIX%"=="pr-" goto :fallback_open_prs
call :is_digits "%BR_REST%"
if errorlevel 1 goto :fallback_open_prs

set "PR_NUMBER=%BR_REST%"
echo 由目前分支（%CUR_BRANCH%）自動偵測到 PR #%PR_NUMBER%
goto :pr_ready

:fallback_open_prs
rem Fallback 2：查詢此 repo 開啟中的 PR（1 個直接採用；多個時互動挑選，-Yes 模式則中止）
set "TMP_OPEN=%TEMP%\stp_amr_open_%RANDOM%%RANDOM%.txt"
gh pr list --state open --limit 20 --json number -q ".[].number" > "%TMP_OPEN%" 2>nul
if errorlevel 1 (
    if exist "%TMP_OPEN%" del /q "%TMP_OPEN%" >nul 2>&1
    goto :cannot_detect_pr
)

set "OPEN_COUNT=0"
set "ONLY_PR_NUM="
set "OPEN_NUMS= "
for /f "usebackq delims=" %%L in ("%TMP_OPEN%") do (
    set /a OPEN_COUNT+=1
    set "ONLY_PR_NUM=%%L"
    call :append_open_num "%%L"
)
if exist "%TMP_OPEN%" del /q "%TMP_OPEN%" >nul 2>&1

if "%OPEN_COUNT%"=="0" (
    echo [錯誤] 目前分支沒有對應的 PR，且此 repo 目前沒有任何開啟中的 PR。
    goto :fail
)

if not "%OPEN_COUNT%"=="1" goto :multiple_open_prs

call :is_digits "%ONLY_PR_NUM%"
if errorlevel 1 goto :cannot_detect_pr

set "PR_NUMBER=%ONLY_PR_NUM%"
echo 此 repo 目前僅有 1 個開啟中的 PR，自動偵測到 PR #%PR_NUMBER%
goto :pr_ready

:multiple_open_prs
if "%AUTO_YES%"=="1" (
    echo [錯誤] 目前分支沒有對應的 PR，且此 repo 有多個開啟中的 PR，非互動模式（-Yes）請明確指定 PR 編號（例如：%SELF_NAME% 3）：
    gh pr list --state open --limit 20 --json number,isDraft,title,headRefName,baseRefName --template "{{range .}}  #{{.number}}  {{if .isDraft}}[Draft] {{end}}{{.title}} ({{.headRefName}} -> {{.baseRefName}}){{println}}{{end}}"
    goto :fail
)
echo.
echo 目前分支沒有對應的 PR，此 repo 有多個開啟中的 PR：
echo.
gh pr list --state open --limit 20 --json number,isDraft,title,headRefName,baseRefName --template "{{range .}}  #{{.number}}  {{if .isDraft}}[Draft] {{end}}{{.title}} ({{.headRefName}} -> {{.baseRefName}}){{println}}{{end}}"
echo.

:select_pr_prompt
set "PR_CHOICE="
set /p "PR_CHOICE=請輸入要處理的 PR 編號（直接按 Enter 或輸入 q 取消）: "
if not defined PR_CHOICE goto :cancel_op
setlocal EnableDelayedExpansion
set "CLEAN=!PR_CHOICE: =!"
set "CLEAN=!CLEAN:"=!"
if not defined CLEAN (
    endlocal
    goto :cancel_op
)
if /i "!CLEAN!"=="q" (
    endlocal
    goto :cancel_op
)
if /i "!CLEAN!"=="quit" (
    endlocal
    goto :cancel_op
)
if "!CLEAN:~0,1!"=="#" set "CLEAN=!CLEAN:~1!"
if not defined CLEAN (
    endlocal
    echo [提示] 請輸入純數字的 PR 編號（或直接按 Enter 取消）。
    goto :select_pr_prompt
)
set "BAD_CHARS="
for /f "delims=0123456789" %%A in ("!CLEAN!") do set "BAD_CHARS=%%A"
if defined BAD_CHARS (
    endlocal
    echo [提示] 請輸入純數字的 PR 編號（或直接按 Enter 取消）。
    goto :select_pr_prompt
)
for /f "delims=" %%C in ("!CLEAN!") do (
    endlocal
    set "PR_CHOICE=%%C"
)
setlocal EnableDelayedExpansion
set "MATCH_CHECK=!OPEN_NUMS: %PR_CHOICE% =!"
if "!MATCH_CHECK!"=="!OPEN_NUMS!" (
    endlocal
    echo [提示] 清單中沒有 PR #%PR_CHOICE%，請重新輸入開啟中的 PR 編號（或直接按 Enter 取消）。
    goto :select_pr_prompt
)
endlocal
set "PR_NUMBER=%PR_CHOICE%"
echo 已選擇 PR #%PR_NUMBER%
goto :pr_ready

:cannot_detect_pr
echo [錯誤] 無法自動偵測 PR 編號，請切換至 PR 分支或明確指定，例如：%SELF_NAME% 3
goto :fail

:pr_ready
rem 6. 取得 PR 詳細狀態並進行防錯檢查
set "TMP_META=%TEMP%\stp_amr_meta_%RANDOM%%RANDOM%.txt"
gh pr view %PR_NUMBER% --json state,isDraft,mergeable,baseRefName,headRefName,author,headRefOid,title -q ".state, .isDraft, .mergeable, .baseRefName, .headRefName, .author.login, .headRefOid, .title" > "%TMP_META%"
if errorlevel 1 (
    if exist "%TMP_META%" del /q "%TMP_META%" >nul 2>&1
    echo [錯誤] 無法取得 PR #%PR_NUMBER% 狀態，請確認 PR 編號正確且具備存取權限。
    goto :fail
)

set "PR_STATE="
set "IS_DRAFT="
set "PR_MERGEABLE="
set "PR_BASE="
set "PR_HEAD="
set "PR_AUTHOR="
set "PR_HEAD_OID="
set "PR_TITLE="
for /f "usebackq tokens=1* delims=:" %%A in (`findstr /n "^" "%TMP_META%"`) do (
    if "%%A"=="1" set "PR_STATE=%%B"
    if "%%A"=="2" set "IS_DRAFT=%%B"
    if "%%A"=="3" set "PR_MERGEABLE=%%B"
    if "%%A"=="4" set "PR_BASE=%%B"
    if "%%A"=="5" set "PR_HEAD=%%B"
    if "%%A"=="6" set "PR_AUTHOR=%%B"
    if "%%A"=="7" set "PR_HEAD_OID=%%B"
    if "%%A"=="8" set "PR_TITLE=%%B"
)
del /q "%TMP_META%" >nul 2>&1

if /i not "%PR_STATE%"=="OPEN" (
    echo [錯誤] PR #%PR_NUMBER% 目前狀態為 %PR_STATE%（非 OPEN），無法執行 Approve / Merge。
    goto :fail
)

rem mergeable 為 UNKNOWN 代表 GitHub 仍在背景計算，最多重查 5 次（約 10 秒）
set "MERGE_RETRY=0"
:mergeable_retry
if /i not "%PR_MERGEABLE%"=="UNKNOWN" goto :mergeable_known
if %MERGE_RETRY% GEQ 5 (
    echo [警告] GitHub 仍在計算 PR #%PR_NUMBER% 是否可合併（mergeable=UNKNOWN），將繼續；若實際無法合併，gh pr merge 會拒絕。
    goto :mergeable_known
)
set /a MERGE_RETRY+=1
echo GitHub 仍在計算 PR #%PR_NUMBER% 的可合併狀態，2 秒後重查（%MERGE_RETRY%/5）...
rem 用 ping 等待：timeout 在 stdin 被重導向時會直接失敗
ping -n 3 127.0.0.1 >nul
set "TMP_MG=%TEMP%\stp_amr_mg_%RANDOM%%RANDOM%.txt"
gh pr view %PR_NUMBER% --json mergeable -q ".mergeable" > "%TMP_MG%" 2>nul
for /f "usebackq delims=" %%L in ("%TMP_MG%") do set "PR_MERGEABLE=%%L"
if exist "%TMP_MG%" del /q "%TMP_MG%" >nul 2>&1
goto :mergeable_retry
:mergeable_known

if /i "%PR_MERGEABLE%"=="CONFLICTING" (
    echo [錯誤] PR #%PR_NUMBER% 與目標分支存在合併衝突（CONFLICTING），請先解決衝突後再合併。
    goto :fail
)

if not defined BASE_BRANCH set "BASE_BRANCH=%PR_BASE%"
if not defined BASE_BRANCH (
    echo [錯誤] 無法判斷 PR 的目標基底分支，請以 -BaseBranch 明確指定。
    goto :fail
)

rem 合併前確認本地基底分支沒有未 push 的 commit
rem （否則遠端合併後本地無法 fast-forward 同步；工作區乾淨檢查看不到「已 commit 未 push」）
git fetch "%REMOTE_NAME%" "%BASE_BRANCH%"
if errorlevel 1 (
    echo [錯誤] 無法拉取 %REMOTE_NAME%/%BASE_BRANCH%，請確認遠端與分支名稱。
    goto :fail
)
git show-ref --verify --quiet "refs/heads/%BASE_BRANCH%"
if errorlevel 1 goto :base_check_done
call :count_commits "%REMOTE_NAME%/%BASE_BRANCH%" "%BASE_BRANCH%"
if not defined COUNT (
    echo [錯誤] 無法比對本地 %BASE_BRANCH% 與 %REMOTE_NAME%/%BASE_BRANCH%。
    goto :fail
)
if not "%COUNT%"=="0" (
    echo [錯誤] 本地 %BASE_BRANCH% 有 %COUNT% 個尚未 push 的 commit，已中止（避免遠端合併後本地無法同步）：
    git log --oneline "%REMOTE_NAME%/%BASE_BRANCH%..%BASE_BRANCH%"
    echo        請先 push（或 rebase / reset）本地 %BASE_BRANCH% 後再執行。
    goto :fail
)
:base_check_done

rem 確認本地 PR 分支（pull-pr 的 pr-<編號>，或目前所在的同名 head 分支）沒有不在 PR head 的 commit
rem （否則 GitHub 合併的是舊版本，本地修改不會進去）
if not defined PR_HEAD_OID goto :head_check_done
git cat-file -e "%PR_HEAD_OID%^{commit}" >nul 2>&1
if errorlevel 1 git fetch -q "%REMOTE_NAME%" "pull/%PR_NUMBER%/head" >nul 2>&1
git cat-file -e "%PR_HEAD_OID%^{commit}" >nul 2>&1
if errorlevel 1 (
    echo [警告] 本地取不到 PR #%PR_NUMBER% 的 head commit，略過本地 PR 分支檢查。
    goto :head_check_done
)
git show-ref --verify --quiet "refs/heads/pr-%PR_NUMBER%"
if errorlevel 1 goto :head_check_current
call :check_head_branch "pr-%PR_NUMBER%"
if errorlevel 1 goto :fail
:head_check_current
set "CUR_BRANCH="
for /f "delims=" %%L in ('git branch --show-current 2^>nul') do set "CUR_BRANCH=%%L"
if not defined CUR_BRANCH goto :head_check_done
if /i "%CUR_BRANCH%"=="pr-%PR_NUMBER%" goto :head_check_done
if /i "%CUR_BRANCH%"=="%BASE_BRANCH%" goto :head_check_done
if /i not "%CUR_BRANCH%"=="%PR_HEAD%" goto :head_check_done
call :check_head_branch "%CUR_BRANCH%"
if errorlevel 1 goto :fail
:head_check_done

rem 7. 顯示完整摘要並二次確認（避免在錯的 repo 或錯的 PR 誤合併）
set "DRAFT_TAG="
if /i "%IS_DRAFT%"=="true" set "DRAFT_TAG=[Draft] "
set "ACTION_DESC="
if /i "%IS_DRAFT%"=="true" set "ACTION_DESC=轉為 Ready -> "
if "%SKIP_APPROVE%"=="0" (
    set "ACTION_DESC=%ACTION_DESC%Approve -> "
) else (
    set "ACTION_DESC=%ACTION_DESC%跳過 Approve -> "
)
set "ACTION_DESC=%ACTION_DESC%%MERGE_METHOD% 合併 -> 同步 %BASE_BRANCH%"

echo.
echo ============================================================
setlocal EnableDelayedExpansion
echo   專案：!REPO_NAME!
echo   路徑：!REPO_ROOT_WIN!
echo   PR  ：#!PR_NUMBER! !DRAFT_TAG!!PR_TITLE!
echo   作者：!PR_AUTHOR!
echo   分支：!PR_HEAD! -^> !BASE_BRANCH!
echo   動作：!ACTION_DESC!
endlocal
echo ============================================================

if "%AUTO_YES%"=="1" goto :confirmed
set "CONFIRM="
set /p "CONFIRM=確認執行以上操作？(y/N): "
if /i "%CONFIRM%"=="y" goto :confirmed
if /i "%CONFIRM%"=="yes" goto :confirmed
goto :cancel_op

:cancel_op
echo 已取消操作。
endlocal
exit /b 0

:confirmed
rem 8. 若 PR 為 Draft，先轉為 Ready for review
if /i not "%IS_DRAFT%"=="true" goto :skip_ready
echo.
echo ==^> 將 Draft PR #%PR_NUMBER% 轉為 Ready
gh pr ready %PR_NUMBER%
if errorlevel 1 (
    echo [錯誤] 步驟失敗（ExitCode=%ERRORLEVEL%）：將 Draft PR #%PR_NUMBER% 轉為 Ready
    goto :fail
)

:skip_ready
rem 9. Approve PR（除非指定 -SkipApprove）
if "%SKIP_APPROVE%"=="1" goto :skip_approve
echo.
echo ==^> Approve PR #%PR_NUMBER%
rem 評論內容經暫存檔傳給 gh（--body-file），避免內含 " 或 & 等字元破壞命令列引號
set "TMP_BODY=%TEMP%\stp_amr_body_%RANDOM%%RANDOM%.txt"
setlocal EnableDelayedExpansion
> "%TMP_BODY%" echo(!REVIEW_COMMENT!
endlocal
gh pr review %PR_NUMBER% --approve --body-file "%TMP_BODY%"
set "REVIEW_RC=%ERRORLEVEL%"
if exist "%TMP_BODY%" del /q "%TMP_BODY%" >nul 2>&1
if not "%REVIEW_RC%"=="0" (
    echo [錯誤] 步驟失敗（ExitCode=%REVIEW_RC%）：Approve PR #%PR_NUMBER%
    echo        （若為自己發起的 PR，GitHub 不允許自我 Approve，可改用 -SkipApprove）
    goto :fail
)

:skip_approve
rem 10. Merge PR
echo.
echo ==^> 合併 PR #%PR_NUMBER%（%MERGE_METHOD%）
gh pr merge %PR_NUMBER% --%MERGE_METHOD%
if errorlevel 1 (
    echo [錯誤] 步驟失敗（ExitCode=%ERRORLEVEL%）：合併 PR #%PR_NUMBER%（%MERGE_METHOD%）
    goto :fail
)

rem 11. 切回目標基底分支並拉取最新提交（此後失敗均不影響已完成的遠端合併）
echo.
echo ==^> 切換到 %BASE_BRANCH% 並同步最新提交
git fetch "%REMOTE_NAME%" "%BASE_BRANCH%"
if errorlevel 1 (
    echo [錯誤] 步驟失敗（ExitCode=%ERRORLEVEL%）：拉取 %REMOTE_NAME%/%BASE_BRANCH%
    goto :post_merge_fail
)
git checkout "%BASE_BRANCH%"
if errorlevel 1 (
    echo [錯誤] 步驟失敗（ExitCode=%ERRORLEVEL%）：切換到 %BASE_BRANCH%
    goto :post_merge_fail
)
rem 只允許 fast-forward：不受 pull.rebase 設定影響，失敗時也不會把 repo 留在衝突的 merge 狀態
git pull --ff-only "%REMOTE_NAME%" "%BASE_BRANCH%"
if errorlevel 1 (
    echo [錯誤] 步驟失敗（ExitCode=%ERRORLEVEL%）：以 fast-forward 同步 %REMOTE_NAME%/%BASE_BRANCH%（本地 %BASE_BRANCH% 可能與遠端分岔）
    goto :post_merge_fail
)

rem 12. 選用：清理本地 pr-<編號> 測試分支
if "%DELETE_LOCAL_BRANCH%"=="1" (
    if /i not "%BASE_BRANCH%"=="pr-%PR_NUMBER%" (
        git show-ref --verify --quiet "refs/heads/pr-%PR_NUMBER%"
        if not errorlevel 1 (
            git branch -D "pr-%PR_NUMBER%"
        )
    )
)

set "TMP_COMMIT=%TEMP%\stp_amr_commit_%RANDOM%%RANDOM%.txt"
git log -1 --oneline > "%TMP_COMMIT%"
set "HEAD_COMMIT="
for /f "usebackq delims=" %%L in ("%TMP_COMMIT%") do set "HEAD_COMMIT=%%L"
del /q "%TMP_COMMIT%" >nul 2>&1

setlocal EnableDelayedExpansion
echo 目前分支：!BASE_BRANCH!
echo 最新提交：!HEAD_COMMIT!
endlocal
echo 完成！

endlocal
exit /b 0

:post_merge_fail
echo.
echo [注意] PR #%PR_NUMBER% 已在 GitHub 合併成功，只有本地同步失敗；請勿重新執行合併。
echo        請手動處理後同步：git checkout %BASE_BRANCH% ^&^& git pull --ff-only %REMOTE_NAME% %BASE_BRANCH%
goto :fail

:count_commits
rem 用法：call :count_commits <from> <to>，將 <from>..<to> 的 commit 數存入 COUNT（失敗時為空）
set "COUNT="
for /f "delims=" %%N in ('git rev-list --count "%~1..%~2" 2^>nul') do set "COUNT=%%N"
exit /b 0

:check_head_branch
rem 用法：call :check_head_branch <本地分支>，若該分支有不在 PR head 的 commit 則回傳 1
call :count_commits "%PR_HEAD_OID%" "%~1"
if not defined COUNT (
    echo [警告] 無法比對本地分支 %~1 與 PR head，略過此檢查。
    exit /b 0
)
if "%COUNT%"=="0" exit /b 0
echo [錯誤] 本地分支 %~1 有 %COUNT% 個 commit 不在 PR #%PR_NUMBER% 的 head（%PR_HEAD_OID:~0,7%），已中止（避免合併到舊版本）：
git log --oneline "%PR_HEAD_OID%..%~1"
echo        請先 push 到 PR 分支；若是 PR 被 force-push 而本地分支過期，請重新 pull-pr 或刪除本地分支。
exit /b 1

:append_open_num
set "OPEN_NUMS=%OPEN_NUMS%%~1 "
exit /b 0

:is_digits
set "VAL=%~1"
if not defined VAL exit /b 1
for /f "delims=0123456789" %%A in ("%VAL%") do exit /b 1
exit /b 0

:usage
echo 用法：%SELF_NAME% [PrNumber] [-MergeMethod merge^|squash^|rebase] [-ReviewComment text] [-BaseBranch branch] [-Remote origin] [-SkipApprove] [-DeleteLocalBranch] [-Yes]
echo.
echo 說明：
echo   在目前工作目錄所在的 GitHub repo 執行 PR 轉 Ready（若為 Draft）、Approve、Merge，並切回目標基底分支同步最新提交。
echo   未指定 PR 編號時，會依序從目前分支（含 pull-pr 建立的 pr-^<編號^> 分支）偵測；若不在 PR 分支上，僅有 1 個開啟中的 PR 時自動採用，有多個時會顯示互動式選單供選擇（-Yes 模式則要求明確指定）。
echo   未指定 -BaseBranch 時，自動使用該 PR 的目標基底分支（main / master / develop 等）。
echo.
echo 範例：
echo   %SELF_NAME%
echo   %SELF_NAME% 3
echo   %SELF_NAME% 3 -MergeMethod squash -Yes
echo   %SELF_NAME% 3 -SkipApprove -DeleteLocalBranch
endlocal
exit /b 0

:usage_error
echo 用法：%SELF_NAME% [PrNumber] [-MergeMethod merge^|squash^|rebase] [-ReviewComment text] [-BaseBranch branch] [-Remote origin] [-SkipApprove] [-DeleteLocalBranch] [-Yes]
goto :fail

:fail
endlocal
exit /b 1
