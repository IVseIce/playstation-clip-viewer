#!/usr/bin/env bash
#
# check.sh — 一条命令完成「代码生成 → 静态检查 → 单元测试」。
#
# 默认跑「生成 → 静态检查 → 单元测试」，这三步不需要任何平台工具链。
# --build-linux 会额外编译一次 Linux 桌面产物（这台机器上靠 ~/apps/psclips-build-env
# 里的自包含依赖前缀，因为系统没有 GTK 开发包且没有 root）。
# Windows 产物请在 Windows 侧构建，或推到 GitHub 让 .github/workflows 跑。
#
# 用法:
#   ./check.sh              # 生成 + analyze + test
#   ./check.sh --no-gen     # 跳过 build_runner（只改了测试/文档时更快）
#   ./check.sh --build-web  # 额外做一次 web 编译，验证所有 Dart 代码可编译
#   ./check.sh --build-linux # 额外编译 Linux 桌面产物（自动 source 构建环境）
#
set -euo pipefail

cd "$(dirname "$0")"

RUN_GEN=1
BUILD_WEB=0
BUILD_LINUX=0
for arg in "$@"; do
  case "$arg" in
    --no-gen) RUN_GEN=0 ;;
    --build-web) BUILD_WEB=1 ;;
    --build-linux) BUILD_LINUX=1 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

if ! command -v flutter >/dev/null 2>&1; then
  echo "找不到 flutter。请确认 ~/apps/flutter/bin 在 PATH 中：" >&2
  echo '  source ~/.profile   # 或重新打开终端' >&2
  exit 1
fi

echo "==> Flutter: $(flutter --version | head -1)"

echo "==> flutter pub get"
flutter pub get

if [ "$RUN_GEN" -eq 1 ]; then
  echo "==> build_runner（freezed / riverpod / json / mockito 代码生成）"
  dart run build_runner build --delete-conflicting-outputs
fi

echo "==> flutter analyze"
# 仓库里原本就有 4 条 info 级提示（avoid_print ×3、use_build_context_synchronously ×1）。
# 这里只把 error / warning 当作失败，info 仅打印，避免无关噪音让脚本永远红。
analyze_out="$(flutter analyze 2>&1 || true)"
echo "$analyze_out" | grep -E "•|issues found|No issues" || true
if echo "$analyze_out" | grep -qE "^\s+(error|warning) •"; then
  echo "静态检查未通过（存在 error / warning）" >&2
  exit 1
fi

echo "==> flutter test"
flutter test

if [ "$BUILD_LINUX" -eq 1 ]; then
  BUILD_ENV="$HOME/apps/psclips-build-env/env.sh"
  if [ ! -f "$BUILD_ENV" ]; then
    echo "找不到 $BUILD_ENV，跳过 Linux 构建" >&2
  else
    echo "==> flutter build linux --debug"
    # shellcheck disable=SC1090
    ( source "$BUILD_ENV" && flutter build linux --debug )
  fi
fi

if [ "$BUILD_WEB" -eq 1 ]; then
  echo "==> flutter build web --release（验证全部 Dart 代码可编译）"
  flutter build web --release
  rm -rf build/web
fi

echo
echo "✅ 全部通过"
