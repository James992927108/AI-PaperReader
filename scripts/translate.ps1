# 用本機 llama-server 把 PDF 翻成台灣繁體中文，輸出 -mono.pdf（只有譯文）與 -dual.pdf（雙語對照）。
# 用法：.\translate.ps1 paper.pdf [-Pages 1-3,5] [-Model qwen3.5-9b]（模型名稱見 config\llama-models.ini）
param(
    [Parameter(Mandatory = $true, Position = 0, ValueFromRemainingArguments = $true)][string[]]$Pdf,
    [string]$Pages,
    [string]$Model = 'qwen3.5-9b'
)
. "$PSScriptRoot\env.ps1"
Start-LlamaIfNeeded

$out = "$Root\papers\translated"
foreach ($file in $Pdf) {
    $args2 = @($file, '-s', "openailiked:$Model", '-li', 'en', '-lo', 'zh-TW',
               '--prompt', "$PSScriptRoot\prompt-zh-TW.txt", '-o', $out)
    if ($Pages) { $args2 += @('-p', $Pages) }
    & $Pdf2zhExe @args2
}
"輸出位置：$out"
