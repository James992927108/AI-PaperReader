# 重新建置 Eatastar / pdf2zh 前先執行：. D:\AI-PaperReader\scripts\build-env.ps1
# 讓所有工具鏈的下載與快取都留在 toolchain\，不散落到 D:\ 根目錄或 C 槽。
$tc = Join-Path (Split-Path -Parent $PSScriptRoot) 'toolchain'

$env:PATH                   = "$tc\bin;$env:PATH"          # corepack 產生的 pnpm shim
$env:COREPACK_HOME          = "$tc\corepack"
$env:COREPACK_ENABLE_DOWNLOAD_PROMPT = '0'
$env:pnpm_config_store_dir  = "$tc\pnpm-store"             # pnpm 11+ 讀這個
$env:npm_config_store_dir   = "$tc\pnpm-store"
$env:npm_config_cache       = "$tc\npm-cache"
$env:ELECTRON_CACHE         = "$tc\electron-cache"
$env:electron_config_cache  = "$tc\electron-cache"
$env:ELECTRON_BUILDER_CACHE = "$tc\electron-builder-cache"
$env:UV_PYTHON_INSTALL_DIR  = "$tc\uv-python"
$env:UV_CACHE_DIR           = "$tc\uv-cache"
$env:UV_PYTHON_PREFERENCE   = 'only-managed'
