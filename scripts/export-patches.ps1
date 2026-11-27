# 把 src\ 底下各 repo 的本機修改匯出成 patch，存到 patches\，讓上層 git 能記錄。
# 每次修改 src\ 的程式碼並 commit 後執行一次，再到上層 commit。
$Root = Split-Path -Parent $PSScriptRoot
$repos = @(
    @{ Name = 'eatastar';         Path = "$Root\src\eatastar" },
    @{ Name = 'pdfmathtranslate'; Path = "$Root\src\pdfmathtranslate" }
)
foreach ($repo in $repos) {
    $out = "$Root\patches\$($repo.Name)"
    if (Test-Path $out) { Remove-Item "$out\*.patch" -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force $out | Out-Null
    $base   = (git -C $repo.Path merge-base HEAD origin/HEAD).Trim()
    $branch = (git -C $repo.Path rev-parse --abbrev-ref HEAD).Trim()
    $url    = (git -C $repo.Path remote get-url origin).Trim()
    git -C $repo.Path format-patch --quiet --no-numbered "$base..HEAD" -o $out
    @"
upstream: $url
base:     $base
branch:   $branch

# 重新套用：
#   git clone $url
#   git -C <repo> remote set-url --push origin DISABLED-no-push   # 本機修改不推到上游
#   git -C <repo> checkout -b $branch $base
#   git -C <repo> am patches\$($repo.Name)\*.patch
"@ | Set-Content -Encoding utf8 "$out\BASE.txt"
    "{0}: {1} patch(es) on {2}" -f $repo.Name, (Get-ChildItem "$out\*.patch").Count, $base.Substring(0, 7)
}
