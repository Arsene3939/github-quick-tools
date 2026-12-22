@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul

set "DATA_DIR=%LOCALAPPDATA%\repo_quickcd"
set "ROOTS_FILE=%DATA_DIR%\roots.txt"
set "CACHE_FILE=%DATA_DIR%\cache.txt"
set "QUIET=0"

if "%~1"=="" goto :interactive_entry
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="--help" goto :usage
if "%~1"=="/?" goto :usage
if /i "%~1"=="-r" goto :cmd_refresh
if /i "%~1"=="--refresh" goto :cmd_refresh
if /i "%~1"=="-l" goto :cmd_list
if /i "%~1"=="--list" goto :cmd_list
if /i "%~1"=="--roots" goto :cmd_roots
if /i "%~1"=="--add" goto :cmd_add
if /i "%~1"=="--remove" goto :cmd_remove
if /i "%~1"=="--exclude" goto :cmd_exclude
if /i "%~1"=="--include" goto :cmd_include
if /i "%~1"=="--excludes" goto :cmd_excludes

set "QUERY=%~1"
goto :query_entry

:cmd_refresh
if /i "%~2"=="--quiet" set "QUIET=1"
if /i "%~2"=="-q" set "QUIET=1"
call :run_ps "refresh" "status" ""
if errorlevel 1 goto :fail
endlocal
exit /b 0

:cmd_list
call :ensure_cache
if errorlevel 1 goto :fail
call :load_cache
if "%COUNT%"=="0" (
    echo [提示] 目前沒有找到任何含 GitHub remote 的本機專案。
    echo        可用 %~n0 --roots 檢視掃描目錄，或 %~n0 --add ^<目錄^> 新增。
    endlocal
    exit /b 0
)
echo === 已抓到的本機 GitHub Repo（共 %COUNT% 個）===
call :print_all
endlocal
exit /b 0

:cmd_roots
call :run_ps "roots" "" ""
if errorlevel 1 goto :fail
endlocal
exit /b 0

:cmd_add
if "%~2"=="" (
    echo [錯誤] --add 需要指定資料夾路徑，例如：%~n0 --add D:\MyProjects [深度]
    goto :fail
)
call :run_ps "add" "%~2" "%~3"
if errorlevel 1 goto :fail
endlocal
exit /b 0

:cmd_remove
if "%~2"=="" (
    echo [錯誤] --remove 需要指定要移除的資料夾路徑。
    goto :fail
)
call :run_ps "remove" "%~2" ""
if errorlevel 1 goto :fail
endlocal
exit /b 0

rem --exclude / --include 可一次指定多個，以 | 串接後交給 PowerShell
:cmd_exclude
set "LIST_MODE=exclude"
goto :cmd_list_args
:cmd_include
set "LIST_MODE=include"
:cmd_list_args
if "%~2"=="" (
    echo [錯誤] --%LIST_MODE% 需要指定 repo 名稱、owner/repo 或資料夾路徑，可一次指定多個。
    goto :fail
)
set "LIST_ARGS="
:cmd_list_loop
if "%~2"=="" goto :cmd_list_run
set "LIST_ARGS=%LIST_ARGS%|%~2"
shift /2
goto :cmd_list_loop
:cmd_list_run
call :run_ps "%LIST_MODE%" "%LIST_ARGS%" ""
if errorlevel 1 goto :fail
endlocal
exit /b 0

:cmd_excludes
call :run_ps "excludes" "" ""
if errorlevel 1 goto :fail
endlocal
exit /b 0

:interactive_entry
call :ensure_cache
if errorlevel 1 goto :fail

:menu_loop
call :load_cache
if "%COUNT%"=="0" (
    echo [提示] 目前沒有找到任何含 GitHub remote 的本機專案。
    echo        可用 %~n0 --roots 檢視掃描目錄，或 %~n0 --add ^<目錄^> 新增。
    endlocal
    exit /b 1
)
echo.
echo === 本機 GitHub Repo 快速切換（共 %COUNT% 個）===
call :print_all
echo.
set "PICK="
set /p "PICK=請輸入編號或關鍵字（r 重掃 / Enter 取消）: "
if not defined PICK (
    endlocal
    exit /b 0
)
if /i "%PICK%"=="q" (
    endlocal
    exit /b 0
)
if /i "%PICK%"=="r" (
    call :run_ps "refresh" "status" ""
    goto :menu_loop
)
call :is_digits "%PICK%"
if not errorlevel 1 (
    call :pick_by_index "%PICK%"
    if not errorlevel 1 goto :do_cd
    echo [錯誤] 編號超出範圍（請輸入 1 到 %COUNT%）。
    goto :menu_loop
)
set "QUERY=%PICK%"
goto :match_query

:query_entry
call :ensure_cache
if errorlevel 1 goto :fail
call :load_cache
if "%COUNT%"=="0" (
    echo [錯誤] 目前沒有找到任何含 GitHub remote 的本機專案，請先執行 %~n0 --refresh。
    goto :fail
)

:match_query
set "TARGET_DIR="
set "QUERY_NORM=%QUERY%"
if "%QUERY_NORM:~-1%"=="\" set "QUERY_NORM=%QUERY_NORM:~0,-1%"

rem 1. 完全比對 key 或完整路徑
for /l %%I in (1,1,%COUNT%) do (
    call :check_exact %%I
    if defined TARGET_DIR goto :do_cd
)

rem 2. 前綴比對 key
call :strlen "%QUERY%" Q_LEN
set "M_COUNT=0"
for /l %%I in (1,1,%COUNT%) do (
    call :check_prefix %%I
)
if "%M_COUNT%"=="1" (
    call :set_target_from_match 1
    goto :do_cd
)
if not "%M_COUNT%"=="0" goto :filtered_menu

rem 3. 子字串比對 key 或路徑
set "M_COUNT=0"
for /l %%I in (1,1,%COUNT%) do (
    call :check_substr %%I
)
if "%M_COUNT%"=="1" (
    call :set_target_from_match 1
    goto :do_cd
)
if not "%M_COUNT%"=="0" goto :filtered_menu

echo [錯誤] 找不到符合「%QUERY%」的 GitHub repo（可執行 %~n0 --refresh 重新掃描）。
goto :fail

:filtered_menu
echo.
echo === 符合「%QUERY%」的 GitHub Repo（共 %M_COUNT% 個）===
for /l %%J in (1,1,%M_COUNT%) do (
    call :print_match_item %%J
)
echo.
set "SUB_PICK="
set /p "SUB_PICK=請輸入編號（Enter 取消）: "
if not defined SUB_PICK (
    endlocal
    exit /b 0
)
if /i "%SUB_PICK%"=="q" (
    endlocal
    exit /b 0
)
call :is_digits "%SUB_PICK%"
if errorlevel 1 (
    echo [錯誤] 請輸入有效編號。
    goto :filtered_menu
)
if %SUB_PICK% LSS 1 (
    echo [錯誤] 編號超出範圍（1 到 %M_COUNT%）。
    goto :filtered_menu
)
if %SUB_PICK% GTR %M_COUNT% (
    echo [錯誤] 編號超出範圍（1 到 %M_COUNT%）。
    goto :filtered_menu
)
call :set_target_from_match %SUB_PICK%
goto :do_cd

:do_cd
if not defined TARGET_DIR goto :fail
if exist "%TARGET_DIR%" goto :do_cd_go
echo [錯誤] 目錄已不存在：%TARGET_DIR%
echo        請執行 %~n0 --refresh 重新掃描。
goto :fail
:do_cd_go
echo 已切換至：%TARGET_DIR%
rem 切換目錄前先記下腳本完整路徑，供 :run_ps 使用
endlocal & set "RQCD_SELF=%~f0" & cd /d "%TARGET_DIR%"
call :show_repo_status
call :show_sync_status
set "RQCD_SELF="
exit /b 0

:show_repo_status
setlocal EnableExtensions DisableDelayedExpansion
set "CUR_BRANCH="
set "PR_INFO="
set "TMP_BR=%TEMP%\rqcd_br_%RANDOM%%RANDOM%.txt"
set "TMP_PR=%TEMP%\rqcd_pr_%RANDOM%%RANDOM%.txt"

where git >nul 2>&1
if errorlevel 1 (
    set "CUR_BRANCH=未安裝 git"
    goto :srs_check_gh
)

git branch --show-current > "%TMP_BR%" 2>nul
for /f "usebackq delims=" %%L in ("%TMP_BR%") do set "CUR_BRANCH=%%L"
if exist "%TMP_BR%" del /q "%TMP_BR%" >nul 2>&1

if not defined CUR_BRANCH (
    git rev-parse --short HEAD > "%TMP_BR%" 2>nul
    for /f "usebackq delims=" %%L in ("%TMP_BR%") do set "CUR_BRANCH=detached@%%L"
    if exist "%TMP_BR%" del /q "%TMP_BR%" >nul 2>&1
)
if not defined CUR_BRANCH set "CUR_BRANCH=(unknown)"

:srs_check_gh
where gh >nul 2>&1
if errorlevel 1 (
    set "PR_INFO=未安裝 gh"
    goto :srs_print
)

rem 1. 若目前分支為 pull-pr 建立的 pr-<編號>，直接查詢該 PR
set "BR_PR_NUM="
set "BR_PRE=%CUR_BRANCH:~0,3%"
set "BR_REST=%CUR_BRANCH:~3%"
if /i "%BR_PRE%"=="pr-" (
    call :is_digits "%BR_REST%"
    if not errorlevel 1 set "BR_PR_NUM=%BR_REST%"
)

if defined BR_PR_NUM (
    gh pr view %BR_PR_NUM% --json number,state,isDraft,title -q ".number, .state, .isDraft, .title" > "%TMP_PR%" 2>nul
    if not errorlevel 1 goto :srs_parse_view
    if exist "%TMP_PR%" del /q "%TMP_PR%" >nul 2>&1
    goto :srs_list_open
)

rem 2. 非 main/master/detached 分支，先查詢目前分支對應的 PR
if /i "%CUR_BRANCH%"=="main" goto :srs_list_open
if /i "%CUR_BRANCH%"=="master" goto :srs_list_open
if /i "%CUR_BRANCH:~0,9%"=="detached@" goto :srs_list_open

gh pr view --json number,state,isDraft,title -q ".number, .state, .isDraft, .title" > "%TMP_PR%" 2>nul
if not errorlevel 1 goto :srs_parse_view
if exist "%TMP_PR%" del /q "%TMP_PR%" >nul 2>&1
goto :srs_list_open

:srs_parse_view
set "V_NUM="
set "V_STATE="
set "V_DRAFT="
set "V_TITLE="
for /f "usebackq tokens=1* delims=:" %%A in (`findstr /n "^" "%TMP_PR%"`) do (
    if "%%A"=="1" set "V_NUM=%%B"
    if "%%A"=="2" set "V_STATE=%%B"
    if "%%A"=="3" set "V_DRAFT=%%B"
    if "%%A"=="4" set "V_TITLE=%%B"
)
if exist "%TMP_PR%" del /q "%TMP_PR%" >nul 2>&1
if not defined V_NUM goto :srs_list_open
set "V_TAG=%V_STATE%"
if /i "%V_DRAFT%"=="true" set "V_TAG=DRAFT"
setlocal EnableDelayedExpansion
set "T=!V_TITLE!"
if not "!T:~60,1!"=="" set "T=!T:~0,57!..."
echo 狀態：Branch: !CUR_BRANCH! ^| PR: #!V_NUM! [!V_TAG!] !T!
endlocal
endlocal
exit /b 0

:srs_list_open
gh pr list --state open --limit 10 --json number,isDraft,title -q ".[] | [.number, .isDraft, .title] | @tsv" > "%TMP_PR%" 2>nul
if errorlevel 1 (
    if exist "%TMP_PR%" del /q "%TMP_PR%" >nul 2>&1
    set "PR_INFO=無法查詢（gh 未登入或無網路）"
    goto :srs_print
)
set "OPEN_CNT=0"
set "OPEN_NUMS="
set "FIRST_NUM="
set "FIRST_DRAFT="
set "FIRST_TITLE="
for /f "usebackq tokens=1,2* delims=	" %%A in ("%TMP_PR%") do (
    call :srs_accum_open "%%A" "%%B" "%%C"
)
if exist "%TMP_PR%" del /q "%TMP_PR%" >nul 2>&1
if "%OPEN_CNT%"=="0" (
    set "PR_INFO=無開啟中 PR"
    goto :srs_print
)
if "%OPEN_CNT%"=="1" goto :srs_print_one
setlocal EnableDelayedExpansion
echo 狀態：Branch: !CUR_BRANCH! ^| PR: 開啟中 !OPEN_CNT! 個 ^(!OPEN_NUMS!^)
endlocal
endlocal
exit /b 0

:srs_print_one
set "F_TAG=OPEN"
if /i "%FIRST_DRAFT%"=="true" set "F_TAG=DRAFT"
setlocal EnableDelayedExpansion
set "T=!FIRST_TITLE!"
if not "!T:~60,1!"=="" set "T=!T:~0,57!..."
echo 狀態：Branch: !CUR_BRANCH! ^| PR: 開啟中 1 個 (#!FIRST_NUM! [!F_TAG!] !T!)
endlocal
endlocal
exit /b 0

:srs_accum_open
set /a OPEN_CNT+=1
if not "%OPEN_CNT%"=="1" goto :srs_accum_more
set "FIRST_NUM=%~1"
set "FIRST_DRAFT=%~2"
set "FIRST_TITLE=%~3"
set "OPEN_NUMS=#%~1"
exit /b 0
:srs_accum_more
set "OPEN_NUMS=%OPEN_NUMS%, #%~1"
exit /b 0

:srs_print
setlocal EnableDelayedExpansion
echo 狀態：Branch: !CUR_BRANCH! ^| PR: !PR_INFO!
endlocal
endlocal
exit /b 0

rem 顯示目前分支相對上游，以及相對 origin 預設分支的領先／落後
:show_sync_status
setlocal EnableExtensions DisableDelayedExpansion
where git >nul 2>&1
if errorlevel 1 goto :sss_end
git rev-parse --verify -q HEAD >nul 2>&1
if errorlevel 1 goto :sss_end

set "TMP_SY=%TEMP%\rqcd_sy_%RANDOM%%RANDOM%.txt"
set "SY_BRANCH="
set "SY_UP="
set "SY_REMOTE="
set "SY_BASE="
set "SY_NOTE="
set "SY_LINE="

git symbolic-ref -q --short HEAD > "%TMP_SY%" 2>nul
for /f "usebackq delims=" %%L in ("%TMP_SY%") do set "SY_BRANCH=%%L"
if not defined SY_BRANCH goto :sss_fetch
git for-each-ref "--format=%%(upstream:short)" "refs/heads/%SY_BRANCH%" > "%TMP_SY%" 2>nul
for /f "usebackq delims=" %%L in ("%TMP_SY%") do set "SY_UP=%%L"
git for-each-ref "--format=%%(upstream:remotename)" "refs/heads/%SY_BRANCH%" > "%TMP_SY%" 2>nul
for /f "usebackq delims=" %%L in ("%TMP_SY%") do set "SY_REMOTE=%%L"

:sss_fetch
rem 只更新遠端追蹤分支，不動工作區；超過 8 秒則留在背景繼續下載，先顯示現有資料
set "ROOTS_FILE=%LOCALAPPDATA%\repo_quickcd\roots.txt"
set "CACHE_FILE=%LOCALAPPDATA%\repo_quickcd\cache.txt"
set "QUIET=1"
call :sss_fetch_remote origin
if not defined SY_REMOTE goto :sss_upstream
if "%SY_REMOTE%"=="origin" goto :sss_upstream
if "%SY_REMOTE%"=="." goto :sss_upstream
call :sss_fetch_remote "%SY_REMOTE%"

:sss_upstream
if not defined SY_BRANCH (
    set "SY_LINE=detached HEAD"
    goto :sss_base
)
if not defined SY_UP (
    set "SY_LINE=未設定上游分支"
    goto :sss_base
)
call :sss_compare "%SY_UP%"
if defined SY_TEXT (
    set "SY_LINE=%SY_TEXT%"
) else (
    set "SY_LINE=上游 %SY_UP% 已不存在"
)

:sss_base
git symbolic-ref -q --short refs/remotes/origin/HEAD > "%TMP_SY%" 2>nul
for /f "usebackq delims=" %%L in ("%TMP_SY%") do set "SY_BASE=%%L"
if defined SY_BASE goto :sss_base_compare
for %%B in (master main) do (
    git rev-parse --verify -q "refs/remotes/origin/%%B" >nul 2>&1
    if not errorlevel 1 set "SY_BASE=origin/%%B"
)
if not defined SY_BASE goto :sss_print
:sss_base_compare
if "%SY_BASE%"=="%SY_UP%" goto :sss_print
call :sss_compare "%SY_BASE%"
if defined SY_TEXT set "SY_LINE=%SY_LINE% | %SY_TEXT%"

:sss_print
setlocal EnableDelayedExpansion
echo 進度：!SY_LINE!!SY_NOTE!
endlocal
if exist "%TMP_SY%" del /q "%TMP_SY%" >nul 2>&1
:sss_end
endlocal
exit /b 0

:sss_fetch_remote
git remote get-url "%~1" >nul 2>&1
if errorlevel 1 exit /b 0
call :run_ps "fetch" "%CD%" "%~1" >nul 2>&1
if errorlevel 2 (
    set "SY_NOTE=（背景下載更新中，依上次抓取的資料）"
    exit /b 0
)
if errorlevel 1 set "SY_NOTE=（fetch 失敗，依上次抓取的資料）"
exit /b 0

rem 比較 HEAD 與指定 ref，結果放入 SY_TEXT；ref 不存在時為空
:sss_compare
set "SY_TEXT="
set "SY_AHEAD="
set "SY_BEHIND="
git rev-list --left-right --count "HEAD...refs/remotes/%~1" > "%TMP_SY%" 2>nul
if errorlevel 1 git rev-list --left-right --count "HEAD...refs/heads/%~1" > "%TMP_SY%" 2>nul
for /f "usebackq tokens=1,2" %%A in ("%TMP_SY%") do (
    set "SY_AHEAD=%%A"
    set "SY_BEHIND=%%B"
)
if not defined SY_BEHIND exit /b 0
set "SY_TEXT=領先 %~1 %SY_AHEAD%、落後 %SY_BEHIND%"
if "%SY_AHEAD%"=="0" set "SY_TEXT=落後 %~1 %SY_BEHIND% 個 commit"
if "%SY_BEHIND%"=="0" set "SY_TEXT=領先 %~1 %SY_AHEAD% 個 commit"
if "%SY_AHEAD%%SY_BEHIND%"=="00" set "SY_TEXT=與 %~1 同步"
exit /b 0

rem ======================== Helpers ========================

:ensure_cache
if exist "%CACHE_FILE%" exit /b 0
call :run_ps "refresh" "" ""
exit /b %ERRORLEVEL%

:load_cache
set "COUNT=0"
if not exist "%CACHE_FILE%" exit /b 0
for /f "usebackq tokens=1,2,3 delims=|" %%A in ("%CACHE_FILE%") do (
    call :add_entry "%%A" "%%B" "%%C"
)
exit /b 0

:add_entry
if "%~1"=="" exit /b 0
if not exist "%~2" exit /b 0
set /a COUNT+=1
set "REPO_KEY_%COUNT%=%~1"
set "REPO_PATH_%COUNT%=%~2"
set "REPO_GH_%COUNT%=%~3"
exit /b 0

:print_all
setlocal EnableDelayedExpansion
for /l %%I in (1,1,%COUNT%) do (
    set "IDX=  %%I"
    set "IDX=!IDX:~-2!"
    set "K=!REPO_KEY_%%I!                        "
    set "K=!K:~0,26!"
    set "P=!REPO_PATH_%%I!"
    echo   [!IDX!] !K! !P!
)
endlocal
exit /b 0

:print_match_item
setlocal EnableDelayedExpansion
set "IDX=  %~1"
set "IDX=!IDX:~-2!"
set "ORIG=!MATCH_IDX_%~1!"
for %%X in (!ORIG!) do (
    set "K=!REPO_KEY_%%X!                        "
    set "K=!K:~0,26!"
    set "P=!REPO_PATH_%%X!"
    echo   [!IDX!] !K! !P!
)
endlocal
exit /b 0

:pick_by_index
set "IDX=%~1"
if %IDX% LSS 1 exit /b 1
if %IDX% GTR %COUNT% exit /b 1
setlocal EnableDelayedExpansion
set "P=!REPO_PATH_%IDX%!"
for /f "delims=" %%D in ("!P!") do (
    endlocal
    set "TARGET_DIR=%%D"
)
exit /b 0

:set_target_from_match
setlocal EnableDelayedExpansion
set "ORIG=!MATCH_IDX_%~1!"
set "P=!REPO_PATH_%ORIG%!"
for /f "delims=" %%D in ("!P!") do (
    endlocal
    set "TARGET_DIR=%%D"
)
exit /b 0

:check_exact
setlocal EnableDelayedExpansion
set "K=!REPO_KEY_%~1!"
set "P=!REPO_PATH_%~1!"
set "HIT="
if /i "!K!"=="!QUERY!" set "HIT=!P!"
if /i "!P!"=="!QUERY_NORM!" set "HIT=!P!"
if defined HIT (
    for /f "delims=" %%D in ("!HIT!") do (
        endlocal
        set "TARGET_DIR=%%D"
    )
) else (
    endlocal
)
exit /b 0

:check_prefix
set "MATCHED=0"
setlocal EnableDelayedExpansion
set "K=!REPO_KEY_%~1!"
set "PRE=!K:~0,%Q_LEN%!"
if /i "!PRE!"=="!QUERY!" (
    endlocal
    set "MATCHED=1"
) else (
    endlocal
)
if "%MATCHED%"=="1" (
    set /a M_COUNT+=1
    call :record_match %~1
)
exit /b 0

:check_substr
set "MATCHED=0"
setlocal EnableDelayedExpansion
set "K=!REPO_KEY_%~1!"
set "P=!REPO_PATH_%~1!"
set "FOUND=0"
if /i not "!K:%QUERY%=!"=="!K!" set "FOUND=1"
if /i not "!P:%QUERY%=!"=="!P!" set "FOUND=1"
if "!FOUND!"=="1" (
    endlocal
    set "MATCHED=1"
) else (
    endlocal
)
if "%MATCHED%"=="1" (
    set /a M_COUNT+=1
    call :record_match %~1
)
exit /b 0

:record_match
set "MATCH_IDX_%M_COUNT%=%~1"
exit /b 0

:strlen
setlocal EnableDelayedExpansion
set "S=%~1"
set "LEN=0"
:strlen_loop
if defined S (
    set "S=!S:~1!"
    set /a LEN+=1
    goto :strlen_loop
)
endlocal & set "%~2=%LEN%"
exit /b 0

:is_digits
set "VAL=%~1"
if not defined VAL exit /b 1
for /f "delims=0123456789" %%A in ("%VAL%") do exit /b 1
exit /b 0

:run_ps
set "RQCD_MODE=%~1"
set "RQCD_ARG1=%~2"
set "RQCD_ARG2=%~3"
set "RQCD_ROOTS=%ROOTS_FILE%"
set "RQCD_CACHE=%CACHE_FILE%"
set "RQCD_QUIET=%QUIET%"
if not defined RQCD_SELF set "RQCD_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding=[Text.Encoding]::UTF8; $raw=Get-Content -LiteralPath $env:RQCD_SELF -Raw -Encoding UTF8; $parts=$raw -split '#__PS_SCANNER__\r?\n',2; & ([ScriptBlock]::Create($parts[1]))"
exit /b %ERRORLEVEL%

:usage
echo 用法：%~n0 [repo名稱或關鍵字] [選項]
echo.
echo 說明：
echo   快速切換至本機含有 GitHub remote 的專案資料夾。
echo   不加參數執行時會顯示互動選單；搭配 Clink 可按 Tab 自動補全合格的 repo 名稱。
echo.
echo 選項：
echo   -r, --refresh         重新掃描設定的根目錄並更新快取，並顯示所有 repo 的狀態
echo                         （加上 -q 或 --quiet 則只更新快取，不顯示）
echo   -l, --list            列出所有已抓到的合格 GitHub repo
echo       --roots           顯示掃描根目錄設定檔路徑與內容
echo       --add ^<目錄^> [深度]  新增掃描根目錄（預設深度 3）並重新掃描
echo       --remove ^<目錄^>   移除掃描根目錄並重新掃描
echo       --exclude ^<repo^>...  排除 repo，之後不掃描也不追蹤（可一次多個）
echo       --include ^<repo^>...  取消排除（可一次多個）
echo       --excludes        顯示排除清單
echo   -h, --help            顯示此說明
echo.
echo 範例：
echo   %~n0                  （開啟互動選單選擇要切換的 repo）
echo   %~n0 computer_use     （直接切換，或篩選符合的 repo）
echo   %~n0 --refresh        （重新掃描本機 GitHub repo）
echo   %~n0 --exclude open-webui  （不再掃描與追蹤 open-webui）
echo   %~n0 --add D:\Work 2  （新增 D:\Work 為掃描根目錄，最大深度 2）
endlocal
exit /b 0

:fail
endlocal
exit /b 1

#__PS_SCANNER__
$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$mode      = $env:RQCD_MODE
$rootsFile = $env:RQCD_ROOTS
$cacheFile = $env:RQCD_CACHE
$arg1      = $env:RQCD_ARG1
$arg2      = $env:RQCD_ARG2
$quiet     = ($env:RQCD_QUIET -eq '1')

$dataDir = Split-Path -Parent $rootsFile
if (-not (Test-Path -LiteralPath $dataDir)) {
    New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
}

function Initialize-RootsFile {
    if (Test-Path -LiteralPath $rootsFile) { return }
    $lines = @(
        '# 每行一個掃描根目錄，可選填掃描深度（預設 3）：路徑|深度'
        '# 以 # 開頭為註解；修改後請執行 repo_quickcd --refresh 更新快取'
    )
    $candidates = @(
        @('D:\Agent', 3),
        @((Join-Path $env:USERPROFILE 'Desktop'), 3),
        @((Join-Path $env:USERPROFILE 'source'), 3),
        @('D:\program_file', 2),
        @('F:\program_file', 2)
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c[0]) {
            if ($c[1] -ne 3) { $lines += "$($c[0])|$($c[1])" }
            else { $lines += $c[0] }
        }
    }
    [IO.File]::WriteAllLines($rootsFile, $lines, $utf8NoBom)
}

function Read-Roots {
    Initialize-RootsFile
    $result = @()
    foreach ($raw in [IO.File]::ReadAllLines($rootsFile, $utf8NoBom)) {
        $line = $raw.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        $parts = $line -split '\|', 2
        $path = $parts[0].Trim().Trim('"').TrimEnd('\')
        if ($path -match '^[A-Za-z]:$') { $path = "$path\" }
        $depth = 3
        if ($parts.Count -ge 2 -and $parts[1].Trim() -match '^\d+$') {
            $depth = [int]$parts[1].Trim()
        }
        if ($path) {
            $result += [PSCustomObject]@{ Path = $path; Depth = $depth }
        }
    }
    return $result
}

$excludeFile = Join-Path $dataDir 'exclude.txt'

function Read-Excludes {
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    if (Test-Path -LiteralPath $excludeFile) {
        foreach ($raw in [IO.File]::ReadAllLines($excludeFile, $utf8NoBom)) {
            $line = $raw.Trim().Trim('"').TrimEnd('\')
            if ($line -and -not $line.StartsWith('#')) { [void]$set.Add($line) }
        }
    }
    return ,$set
}

function Add-Excludes([string[]]$names) {
    $cached = @(if (Test-Path -LiteralPath $cacheFile) {
        foreach ($line in [IO.File]::ReadAllLines($cacheFile, $utf8NoBom)) {
            $k, $p, $g = $line -split '\|', 3
            if ($g) { [PSCustomObject]@{ Key = $k; Path = $p; Slug = $g } }
        }
    })
    $set = Read-Excludes
    $new = @(); $ok = $true
    foreach ($name in $names) {
        $n = $name.Trim().TrimEnd('\')
        $hit = @($cached | Where-Object { $n -in @($_.Key, $_.Path, $_.Slug, (Split-Path -Leaf $_.Path)) })
        if ($hit.Count -gt 1) {
            Write-Output "[錯誤] 「$name」符合多個 repo，請改用完整路徑："
            $hit | ForEach-Object { Write-Output "         $($_.Path)" }
            $ok = $false; continue
        }
        if ($hit.Count -eq 1) { $path = $hit[0].Path }
        elseif (@($set | Where-Object { $n -in @($_, (Split-Path -Leaf $_)) }).Count -gt 0) {
            Write-Output "[提示] 已在排除清單中：$name"; continue
        }
        elseif (Test-Path -LiteralPath $n -PathType Container) { $path = [IO.Path]::GetFullPath($n).TrimEnd('\') }
        else { Write-Output "[錯誤] 找不到 repo：$name"; $ok = $false; continue }
        if ($set.Add($path)) { $new += $path; Write-Output "已排除：$path" }
        else { Write-Output "[提示] 已在排除清單中：$path" }
    }
    if ($new.Count -gt 0) {
        $lines = @()
        if (Test-Path -LiteralPath $excludeFile) { $lines += [IO.File]::ReadAllLines($excludeFile, $utf8NoBom) }
        else {
            $lines += '# 每行一個要排除的 repo：完整路徑、資料夾名稱或 owner/repo'
            $lines += '# 以 # 開頭為註解；修改後請執行 repo_quickcd --refresh 更新快取'
        }
        [IO.File]::WriteAllLines($excludeFile, [string[]]($lines + $new), $utf8NoBom)
    }
    $script:listOk = $ok
}

function Remove-Excludes([string[]]$names) {
    $lines = @(if (Test-Path -LiteralPath $excludeFile) { [IO.File]::ReadAllLines($excludeFile, $utf8NoBom) })
    $ok = $true
    foreach ($name in $names) {
        $n = $name.Trim().TrimEnd('\')
        $drop = @($lines | Where-Object {
            $e = $_.Trim().Trim('"').TrimEnd('\')
            $e -and -not $e.StartsWith('#') -and ($n -eq $e -or $n -eq (Split-Path -Leaf $e))
        })
        if ($drop.Count -eq 0) { Write-Output "[錯誤] 排除清單中找不到：$name"; $ok = $false; continue }
        $lines = @($lines | Where-Object { $drop -notcontains $_ })
        $drop | ForEach-Object { Write-Output "已取消排除：$_" }
    }
    if (Test-Path -LiteralPath $excludeFile) { [IO.File]::WriteAllLines($excludeFile, [string[]]$lines, $utf8NoBom) }
    $script:listOk = $ok
}

function Get-GitHubSlug([string]$repoDir) {
    $gitPath = Join-Path $repoDir '.git'
    $cfgPath = $null
    if (Test-Path -LiteralPath $gitPath -PathType Container) {
        $cfgPath = Join-Path $gitPath 'config'
    } elseif (Test-Path -LiteralPath $gitPath -PathType Leaf) {
        $first = (Get-Content -LiteralPath $gitPath -TotalCount 1 -ErrorAction SilentlyContinue)
        if ($first -match '^\s*gitdir:\s*(.+)$') {
            $gd = $Matches[1].Trim()
            if (-not [IO.Path]::IsPathRooted($gd)) {
                $gd = [IO.Path]::GetFullPath((Join-Path $repoDir $gd))
            }
            $commondir = Join-Path $gd 'commondir'
            if (Test-Path -LiteralPath $commondir -PathType Leaf) {
                $cd = (Get-Content -LiteralPath $commondir -TotalCount 1 -ErrorAction SilentlyContinue).Trim()
                if (-not [IO.Path]::IsPathRooted($cd)) {
                    $cd = [IO.Path]::GetFullPath((Join-Path $gd $cd))
                }
                $cfgPath = Join-Path $cd 'config'
            } else {
                $cfgPath = Join-Path $gd 'config'
            }
        }
    }
    if (-not $cfgPath -or -not (Test-Path -LiteralPath $cfgPath -PathType Leaf)) { return $null }
    $txt = [IO.File]::ReadAllText($cfgPath)
    if ($txt -match '(?im)^\s*url\s*=\s*(?:https?://(?:[^@\s]+@)?|ssh://git@|git@)github\.com[:/]([^/\s]+/[^/\s]+?)(?:\.git)?\s*$') {
        return $Matches[1]
    }
    return $null
}

function Invoke-Refresh {
    $roots = Read-Roots
    $excludes = Read-Excludes
    $excluded = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $skip = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($n in @(
        '.git','node_modules','.venv','venv','__pycache__','target','dist','build',
        '.cache','.vs','bin','obj','AppData','Windows','Program Files','Program Files (x86)',
        'LDPlayer','Comfy_models','stable difussion','VC_model','$RECYCLE.BIN','System Volume Information'
    )) { [void]$skip.Add($n) }

    $seenPaths = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $found = New-Object 'System.Collections.Generic.List[object]'

    foreach ($r in $roots) {
        if (-not (Test-Path -LiteralPath $r.Path -PathType Container)) { continue }
        $queue = New-Object System.Collections.Queue
        $queue.Enqueue(@($r.Path, 0))
        while ($queue.Count -gt 0) {
            $item = $queue.Dequeue()
            $dir = $item[0]; $dep = $item[1]
            if ($excludes.Contains($dir.TrimEnd('\'))) { [void]$excluded.Add($dir); continue }
            $gitEntry = Join-Path $dir '.git'
            if (Test-Path -LiteralPath $gitEntry) {
                if ($excludes.Contains((Split-Path -Leaf $dir))) { [void]$excluded.Add($dir); continue }
                $slug = Get-GitHubSlug $dir
                if ($slug -and $excludes.Contains($slug)) { [void]$excluded.Add($dir); continue }
                if ($slug) {
                    $full = [IO.Path]::GetFullPath($dir).TrimEnd('\')
                    if ($seenPaths.Add($full)) {
                        $found.Add([PSCustomObject]@{
                            Name   = (Split-Path -Leaf $full)
                            Parent = (Split-Path -Leaf (Split-Path -Parent $full))
                            Path   = $full
                            Slug   = $slug
                        })
                    }
                }
                continue
            }
            if ($dep -ge $r.Depth) { continue }
            try {
                $subs = [IO.Directory]::EnumerateDirectories($dir)
            } catch {
                continue
            }
            foreach ($sub in $subs) {
                try {
                    $di = New-Object IO.DirectoryInfo($sub)
                    if (($di.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                    if ($skip.Contains($di.Name) -or $di.Name.StartsWith('.')) { continue }
                    $queue.Enqueue(@($di.FullName, ($dep + 1)))
                } catch { continue }
            }
        }
    }

    # 若有多個同名資料夾，改用 父資料夾/資料夾名 區分
    $nameCounts = @{}
    foreach ($f in $found) {
        $k = $f.Name.ToLowerInvariant()
        if ($nameCounts.ContainsKey($k)) { $nameCounts[$k]++ } else { $nameCounts[$k] = 1 }
    }
    $entries = foreach ($f in $found) {
        $key = if ($nameCounts[$f.Name.ToLowerInvariant()] -gt 1 -and $f.Parent) {
            "$($f.Parent)/$($f.Name)"
        } else {
            $f.Name
        }
        [PSCustomObject]@{ Key = $key; Path = $f.Path; Slug = $f.Slug }
    }
    $sorted = $entries | Sort-Object Key, Path
    $outLines = @()
    foreach ($e in $sorted) {
        $outLines += "$($e.Key)|$($e.Path)|$($e.Slug)"
    }
    [IO.File]::WriteAllLines($cacheFile, $outLines, $utf8NoBom)
    if (-not $quiet) {
        $exText = if ($excluded.Count -gt 0) { "（另排除 $($excluded.Count) 個）" } else { '' }
        Write-Output "掃描完成，共找到 $($outLines.Count) 個合格的 GitHub repo$exText。"
    }
}

# 抓取遠端更新並限時等待，回傳 ok / fail / busy；逾時不中斷，留在背景下載完
$fetchCode = @'
function Invoke-Fetch([string]$path, [string]$remote, [int]$ms) {
    $tail = "fetch --quiet `"$remote`""
    $running = Get-CimInstance Win32_Process -Filter "Name='git.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -and $_.CommandLine.Contains($tail) -and
            $_.CommandLine.IndexOf("-C `"$path`" ", [StringComparison]::OrdinalIgnoreCase) -ge 0 }
    if ($running) { return 'busy' }
    $opt = '-c http.lowSpeedLimit=1 -c http.lowSpeedTime=5'
    # 視窗是隱藏的，SSH 不能停下來等輸入；使用者自訂過 ssh 指令時則不覆寫
    if (-not $env:GIT_SSH_COMMAND -and -not (git -C $path config core.sshCommand 2>$null)) {
        $opt += ' -c core.sshCommand="ssh -o BatchMode=yes"'
    }
    try {
        $p = Start-Process git -ArgumentList "-C `"$path`" $opt $tail" -WindowStyle Hidden -PassThru
        $null = $p.Handle
    } catch { return 'fail' }
    if (-not $p.WaitForExit($ms)) { return 'busy' }
    if ($p.ExitCode -eq 0) { return 'ok' }
    return 'fail'
}
'@

# 在獨立 runspace 執行：查詢單一 repo 的 branch、進度、未提交變更與開啟中 PR
$statusWorker = {
    param([string]$path, [string]$slug, [bool]$hasGh, [string]$fetchCode)
    . ([ScriptBlock]::Create($fetchCode))
    function Compare-Ref([string]$name) {
        $n = git -C $path rev-list --left-right --count "HEAD...refs/remotes/$name" 2>$null
        if ($LASTEXITCODE -ne 0) {
            $n = git -C $path rev-list --left-right --count "HEAD...refs/heads/$name" 2>$null
        }
        if ($LASTEXITCODE -ne 0 -or -not $n) { return $null }
        $a, $b = "$n".Trim() -split '\s+'
        if ($a -eq '0' -and $b -eq '0') { return "與 $name 同步" }
        if ($b -eq '0') { return "領先 $name $a 個 commit" }
        if ($a -eq '0') { return "落後 $name $b 個 commit" }
        return "領先 $name $a、落後 $b"
    }
    $r = @{ Branch = ''; Sync = ''; Extra = @() }
    $branch = git -C $path symbolic-ref -q --short HEAD 2>$null
    $sha = git -C $path rev-parse --verify -q --short HEAD 2>$null
    if (-not $branch -and -not $sha) {
        $r.Branch = '(unknown)'; $r.Sync = '無法讀取 git 狀態'
        return $r
    }
    $r.Branch = if ($branch) { $branch } else { "detached@$sha" }

    $up = $null; $remote = $null
    if ($branch) {
        $up = git -C $path for-each-ref '--format=%(upstream:short)' "refs/heads/$branch" 2>$null
        $remote = git -C $path for-each-ref '--format=%(upstream:remotename)' "refs/heads/$branch" 2>$null
    }
    $known = @(git -C $path remote 2>$null)
    $fetchNote = ''
    foreach ($rm in (@('origin', $remote) | Select-Object -Unique)) {
        if (-not $rm -or $known -notcontains $rm) { continue }
        switch (Invoke-Fetch $path $rm 15000) {
            'fail' { $fetchNote = '（fetch 失敗，依上次抓取的資料）' }
            'busy' { $fetchNote = '（背景下載更新中，依上次抓取的資料）' }
        }
    }

    if (-not $sha) {
        $r.Sync = '尚無 commit'
    } else {
        $parts = @()
        if (-not $branch) { $parts += 'detached HEAD' }
        elseif (-not $up) { $parts += '未設定上游分支' }
        else {
            $t = Compare-Ref $up
            $parts += $(if ($t) { $t } else { "上游 $up 已不存在" })
        }
        $base = git -C $path symbolic-ref -q --short refs/remotes/origin/HEAD 2>$null
        if (-not $base) {
            foreach ($b in 'main', 'master') {
                git -C $path rev-parse --verify -q "refs/remotes/origin/$b" 2>$null | Out-Null
                if ($LASTEXITCODE -eq 0) { $base = "origin/$b"; break }
            }
        }
        if ($base -and $base -ne $up) {
            $t = Compare-Ref $base
            if ($t) { $parts += $t }
        }
        $r.Sync = $parts -join ' | '
    }
    $r.Sync += $fetchNote

    $dirty = @(git -C $path status --porcelain 2>$null).Count
    if ($dirty -gt 0) { $r.Extra += "未提交變更 $dirty 個" }
    if ($hasGh) {
        $prs = @(gh pr list -R $slug --state open --limit 100 --json number -q '.[].number' 2>$null)
        if ($LASTEXITCODE -ne 0) { $r.Extra += 'PR 無法查詢' }
        elseif ($prs.Count -gt 3) {
            $cnt = if ($prs.Count -ge 100) { '100+' } else { $prs.Count }
            $r.Extra += "PR 開啟中 $cnt 個"
        }
        elseif ($prs.Count -gt 0) { $r.Extra += 'PR ' + (($prs | ForEach-Object { "#$_" }) -join ', ') }
    }
    return $r
}

function Show-AllStatus {
    $repos = @(foreach ($line in [IO.File]::ReadAllLines($cacheFile, $utf8NoBom)) {
        $k, $p, $g = $line -split '\|', 3
        if ($g) { [PSCustomObject]@{ Key = $k; Path = $p; Slug = $g } }
    })
    if ($repos.Count -eq 0) { return }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Write-Output '[提示] 未安裝 git，略過狀態查詢。'
        return
    }
    $hasGh = [bool](Get-Command gh -ErrorAction SilentlyContinue)
    # 同時最多查詢 8 個 repo
    Write-Output '正在查詢各 repo 狀態...'
    $pool = [RunspaceFactory]::CreateRunspacePool(1, 8)
    $pool.Open()
    $jobs = @(foreach ($repo in $repos) {
        $ps = [PowerShell]::Create()
        $ps.RunspacePool = $pool
        [void]$ps.AddScript($statusWorker.ToString()).AddArgument($repo.Path).AddArgument($repo.Slug).AddArgument($hasGh).AddArgument($fetchCode)
        [PSCustomObject]@{ Repo = $repo; PS = $ps; Handle = $ps.BeginInvoke() }
    })
    $rows = @(foreach ($j in $jobs) {
        try { $res = @($j.PS.EndInvoke($j.Handle))[-1] } catch { $res = $null }
        if (-not $res) { $res = @{ Branch = '?'; Sync = '查詢失敗'; Extra = @() } }
        $j.PS.Dispose()
        $br = $res.Branch
        if ($br.Length -gt 30) { $br = $br.Substring(0, 27) + '...' }
        [PSCustomObject]@{ Key = $j.Repo.Key; Branch = $br; Text = (@($res.Sync) + $res.Extra) -join ' | ' }
    })
    $pool.Dispose()
    $w1 = ($rows | ForEach-Object { $_.Key.Length } | Measure-Object -Maximum).Maximum
    $w2 = ($rows | ForEach-Object { $_.Branch.Length } | Measure-Object -Maximum).Maximum
    Write-Output ''
    Write-Output "=== 所有 Repo 狀態（共 $($rows.Count) 個）==="
    foreach ($row in $rows) {
        Write-Output "  $($row.Key.PadRight($w1))  $($row.Branch.PadRight($w2))  $($row.Text)"
    }
}

# 禁止 git / gh 跳出登入提示
$env:GIT_TERMINAL_PROMPT = '0'
$env:GCM_INTERACTIVE = 'never'
$env:GH_PROMPT_DISABLED = '1'

switch ($mode) {
    'fetch' {
        . ([ScriptBlock]::Create($fetchCode))
        $ErrorActionPreference = 'Continue'
        switch (Invoke-Fetch $arg1 $arg2 8000) {
            'ok'    { exit 0 }
            'busy'  { exit 2 }
            default { exit 1 }
        }
    }
    'refresh' {
        Invoke-Refresh
        if ($arg1 -eq 'status' -and -not $quiet) { Show-AllStatus }
    }
    'roots' {
        $roots = Read-Roots
        Write-Output "設定檔：$rootsFile"
        Write-Output "快取檔：$cacheFile"
        Write-Output ""
        Write-Output "目前掃描根目錄："
        foreach ($r in $roots) {
            $existsTag = if (Test-Path -LiteralPath $r.Path -PathType Container) { '' } else { ' [不存在]' }
            Write-Output "  - $($r.Path) （深度 $($r.Depth)）$existsTag"
        }
    }
    'add' {
        Initialize-RootsFile
        if (-not (Test-Path -LiteralPath $arg1 -PathType Container)) {
            Write-Output "[錯誤] 找不到資料夾：$arg1"
            exit 1
        }
        $full = [IO.Path]::GetFullPath($arg1).TrimEnd('\')
        if ($full -match '^[A-Za-z]:$') { $full = "$full\" }
        $depth = 3
        if ($arg2 -and $arg2 -match '^\d+$') { $depth = [int]$arg2 }
        $existing = Read-Roots
        foreach ($r in $existing) {
            if ($r.Path.Equals($full, [StringComparison]::OrdinalIgnoreCase)) {
                Write-Output "[提示] 此目錄已在掃描清單中：$full"
                Invoke-Refresh
                exit 0
            }
        }
        $entry = if ($depth -ne 3) { "$full|$depth" } else { $full }
        $all = [System.Collections.Generic.List[string]]([IO.File]::ReadAllLines($rootsFile, $utf8NoBom))
        $all.Add($entry)
        [IO.File]::WriteAllLines($rootsFile, $all, $utf8NoBom)
        Write-Output "已新增掃描根目錄：$full（深度 $depth）"
        Invoke-Refresh
    }
    'remove' {
        Initialize-RootsFile
        $target = $arg1.Trim().Trim('"').TrimEnd('\')
        try { $targetFull = [IO.Path]::GetFullPath($target).TrimEnd('\') } catch { $targetFull = $target }
        $all = [IO.File]::ReadAllLines($rootsFile, $utf8NoBom)
        $kept = New-Object 'System.Collections.Generic.List[string]'
        $removed = $false
        foreach ($raw in $all) {
            $t = $raw.Trim()
            if ($t -and -not $t.StartsWith('#')) {
                $p = ($t -split '\|', 2)[0].Trim().Trim('"').TrimEnd('\')
                if ($p.Equals($target, [StringComparison]::OrdinalIgnoreCase) -or $p.Equals($targetFull, [StringComparison]::OrdinalIgnoreCase)) {
                    $removed = $true
                    continue
                }
            }
            $kept.Add($raw)
        }
        if (-not $removed) {
            Write-Output "[錯誤] 掃描清單中找不到：$arg1"
            exit 1
        }
        [IO.File]::WriteAllLines($rootsFile, $kept, $utf8NoBom)
        Write-Output "已移除掃描根目錄：$target"
        Invoke-Refresh
    }
    { $_ -in 'exclude', 'include' } {
        $names = @($arg1 -split '\|' | Where-Object { $_.Trim() })
        if ($mode -eq 'exclude') { Add-Excludes $names } else { Remove-Excludes $names }
        Invoke-Refresh
        if (-not $listOk) { exit 1 }
        exit 0
    }
    'excludes' {
        Write-Output "設定檔：$excludeFile"
        $set = Read-Excludes
        if ($set.Count -eq 0) { Write-Output '目前沒有排除任何 repo。' }
        else {
            Write-Output "目前排除的 repo（共 $($set.Count) 個）："
            foreach ($e in $set) { Write-Output "  - $e" }
        }
    }
    default {
        Write-Output "[錯誤] 未知模式：$mode"
        exit 1
    }
}
