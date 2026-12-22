# github-quick-tools

Windows 命令列小工具，加快本機 GitHub repo 的日常操作。

| 指令 | 用途 |
|---|---|
| `repo_quickcd` | 在本機的 GitHub repo 之間快速切換，並顯示 branch、PR 與領先／落後進度 |
| `pull-pr` | 把 PR 拉到本機的 `pr-<編號>` 分支測試 |
| `approve-merge` | Approve 並合併 PR，再切回基底分支同步 |

## 需求

- Windows（`cmd.exe` 與內建的 PowerShell）
- [Git](https://git-scm.com/)
- [GitHub CLI](https://cli.github.com/)，並已執行 `gh auth login`
- 選用：[Clink](https://chrisant996.github.io/clink/)，提供 `repo_quickcd` 的 Tab 補全

## 安裝

```bat
git clone https://github.com/Arsene3939/github-quick-tools.git
```

把 `bin` 資料夾加進使用者 PATH。在 clone 下來的資料夾裡開啟 PowerShell 執行：

```powershell
$bin = (Resolve-Path .\bin).Path
$old = [Environment]::GetEnvironmentVariable('Path', 'User')
[Environment]::SetEnvironmentVariable('Path', "$($old.TrimEnd(';'));$bin", 'User')
```

重開終端機後生效。若要 Tab 補全，把 `clink\repo_quickcd.lua` 複製到 `%LOCALAPPDATA%\clink\`。

## repo_quickcd

```bat
repo_quickcd                    & rem 互動選單
repo_quickcd <名稱或關鍵字>     & rem 直接切換，或篩選符合的 repo
repo_quickcd --list             & rem 列出已抓到的 repo
repo_quickcd --refresh          & rem 重新掃描
repo_quickcd --roots            & rem 顯示掃描根目錄
repo_quickcd --add D:\Work 2    & rem 新增掃描根目錄，深度 2
repo_quickcd --remove D:\Work   & rem 移除掃描根目錄
```

切換後的輸出範例：

```
已切換至：D:\Work\my-project
狀態：Branch: feat/x | PR: #12 [OPEN] Add feature x
進度：與 origin/feat/x 同步 | 領先 origin/main 1、落後 2
```

- 每次切換會先執行 `git fetch` 取得最新進度，不會 pull，也不會更動工作區。
- 請在 `cmd.exe` 使用；從 PowerShell 執行時，子程序無法改變目前的資料夾。
- 設定與快取存放在 `%LOCALAPPDATA%\repo_quickcd\`。預設掃描根目錄是作者慣用的路徑，只會加入實際存在的，請用 `--add` 加入自己的資料夾。

## pull-pr

```bat
pull-pr              & rem 拉取最新開啟中的 PR
pull-pr 3            & rem 拉取 PR #3
pull-pr 3 -Force     & rem 忽略未提交變更或已關閉狀態
```

> `-Force` 會捨棄已追蹤檔案的未提交變更。

## approve-merge

```bat
approve-merge                                & rem 自動偵測 PR，確認後執行
approve-merge 3 -MergeMethod squash          & rem merge（預設）/ squash / rebase
approve-merge 3 -SkipApprove                 & rem 自己的 PR 無法自我 Approve 時使用
approve-merge 3 -DeleteLocalBranch -Yes      & rem 合併後刪除 pr-3，並略過確認
```

Draft PR 會先轉為 Ready。合併前會檢查工作區是否乾淨、是否有衝突，以及是否有尚未 push 的 commit。

各指令加上 `--help` 可查看完整說明。
