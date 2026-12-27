#!/usr/bin/env bash
# 一键本地开发：自动安装依赖并启动 Vite 开发服务器（默认 http://localhost:5173）。
set -euo pipefail

cd "$(dirname "$0")/.."

if [ ! -d "node_modules" ]; then
  if command -v pnpm >/dev/null 2>&1; then
    pnpm install --frozen-lockfile
  else
    npm install
  fi
fi

if command -v pnpm >/dev/null 2>&1; then
  exec pnpm dev "$@"
else
  exec npm run dev -- "$@"
fi
