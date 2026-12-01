# 檢查這台電腦能不能連到安裝與更新要用的下載來源（使用系統的 proxy 設定，不下載大檔）。
# 用法：powershell -ExecutionPolicy Bypass -File check-network.ps1
$ErrorActionPreference = 'Continue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$checks = @(
    @{ Name = 'GitHub API（查最新版本）';          Url = 'https://api.github.com/repos/ollama/ollama/releases/latest' }
    @{ Name = 'GitHub Release 下載（程式、Ollama）'; Url = 'https://github.com/astral-sh/python-build-standalone/releases/download/20261110/SHA256SUMS' }
    @{ Name = 'GitHub raw（版面模型、字型清單）';  Url = 'https://raw.githubusercontent.com/funstory-ai/BabelDOC-Assets/refs/heads/main/font_metadata.json' }
    @{ Name = 'Hugging Face（版面模型、字型）';     Url = 'https://huggingface.co/datasets/awwaawwa/BabelDOC-Assets/resolve/main/font_metadata.json' }
    @{ Name = 'Ollama registry（語言模型）';        Url = 'https://registry.ollama.ai/v2/library/qwen3.5/manifests/4b'; Headers = @{ Accept = 'application/vnd.docker.distribution.manifest.v2+json' } }
)
$failed = 0
foreach ($c in $checks) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $params = @{ Uri = $c.Url; UseBasicParsing = $true; TimeoutSec = 20; Method = 'Get'; MaximumRedirection = 5 }
        if ($c.Headers) { $params.Headers = $c.Headers }
        $r = Invoke-WebRequest @params
        '{0,-4} {1}（{2} ms）' -f 'OK', $c.Name, $sw.ElapsedMilliseconds
    } catch {
        $failed++
        '{0,-4} {1}：{2}' -f 'FAIL', $c.Name, $_.Exception.Message
    }
}
''
if ($failed) { "有 $failed 個來源連不到。把上面的結果截圖給作者，可以改用公司共用資料夾當下載來源。" }
else { '全部連得到，可以直接從網路安裝與更新。' }
