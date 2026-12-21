#!/bin/zsh
# 打包发布版到 dist/Type Left.app，并让系统只认这一个。用法：
#   Tools/make_dist.sh
#   SIGN_IDENTITY="Developer ID Application: ..." Tools/make_dist.sh
#
# 编译时 Xcode 会把构建目录里的 .app 也登记到系统里，右键“打开方式”可能挑中它们。
# 这里打完包后把构建目录里的副本从系统登记里撤掉，只留 dist 里的。
set -e
set -o pipefail
cd "$(dirname "$0")/.."
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

if pgrep -xq "Type Left"; then
  echo "Type Left 正在运行，先退出它再打包。"
  exit 1
fi

xcodegen generate >/dev/null
mkdir -p .build
# 编译失败就停下，不清空 dist、不拿旧产物充数
if ! xcodebuild -project TypeLeft.xcodeproj -scheme TypeLeft -configuration Release \
  -derivedDataPath .build -destination 'generic/platform=macOS' build > .build/make_dist.log 2>&1; then
  grep -E "error:" .build/make_dist.log | head -20
  echo "编译失败，dist 没有改动。完整日志：.build/make_dist.log"
  exit 1
fi
grep -E "BUILD SUCCEEDED" .build/make_dist.log
rm -rf dist && mkdir -p dist
cp -R ".build/Build/Products/Release/Type Left.app" dist/

if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "dist/Type Left.app"
  codesign --verify --deep --strict "dist/Type Left.app"
fi

for app in .build/Build/Products/*/*.app .build-test/Build/Products/*/*.app(N); do
  [ -d "$app" ] && "$LSREG" -u "$PWD/$app" 2>/dev/null || true
done
"$LSREG" -f "$PWD/dist/Type Left.app"
echo "已打包到 dist/Type Left.app"
