#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DD="$ROOT/build/DerivedDataRelease"
APP="$DD/Build/Products/Release/玫枫五笔.app"
IME_SRC="$APP/Contents/Resources/MeifengWubiIME.payload"
# 装到系统目录才会 IsSecure=1（豆包/鼠须管同款）；用户目录会被 Secure Input 灰掉。
IME_DEST="/Library/Input Methods/MeifengWubiIME.app"
IME_USER="$HOME/Library/Input Methods/MeifengWubiIME.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

cd "$ROOT"
if [[ ! -d MeifengWubi.xcodeproj ]]; then
  echo "缺少 xcodeproj，请先 xcodegen generate"
  exit 1
fi

# Release：避免 Debug 的 .debug.dylib 结构
xcodebuild -project MeifengWubi.xcodeproj -scheme MeifengWubi \
  -configuration Release -derivedDataPath "$DD" build

killall MeifengWubiIME 2>/dev/null || true
# 旧的主 App 进程仍在运行时，末尾 open 只会激活旧进程，界面看不到新改动
killall "玫枫五笔" 2>/dev/null || true
# 兼容旧产物进程名
killall MeifengWubi 2>/dev/null || true

# 注销工程目录里误注册的构建产物，避免列表出现多个同名输入法
for p in \
  "$DD/Build/Products/Release/MeifengWubiIME.app" \
  "$ROOT/build/DerivedData/Build/Products/Debug/MeifengWubiIME.app"
do
  [[ -e "$p" ]] && "$LSREG" -u "$p" 2>/dev/null || true
done

# 清掉用户目录旧副本，避免 IsSecure=0 的进程抢先启动
if [[ -e "$IME_USER" ]]; then
  "$LSREG" -u "$IME_USER" 2>/dev/null || true
  rm -rf "$IME_USER"
  echo "已移除用户目录旧安装: $IME_USER"
fi

echo "正在安装到系统目录（需管理员密码，与豆包相同）…"
if ! osascript -e "do shell script \"/bin/rm -rf \\\"$IME_DEST\\\" && /bin/mkdir -p \\\"/Library/Input Methods\\\" && /bin/cp -R \\\"$IME_SRC\\\" \\\"$IME_DEST\\\" && /usr/sbin/chown -R root:wheel \\\"$IME_DEST\\\"\" with administrator privileges" >/dev/null; then
  echo "安装到 $IME_DEST 失败（未授权或拷贝出错）"
  exit 1
fi
echo "已安装: $IME_DEST"

# 预编译词库（缺 build 时输入法无候选）
if [[ ! -f "$HOME/Library/Application Support/MeifengWubi/rime/build/wubi86_jidian.table.bin" ]]; then
  echo "正在编译词库…"
  if [[ -x /tmp/rime_deploy_test ]]; then
    /tmp/rime_deploy_test >/tmp/rime_deploy_out.txt 2>&1 || true
  fi
fi

# 系统设置开着时改输入源容易叠出幽灵行
osascript -e 'tell application "System Settings" to quit' >/dev/null 2>&1 || true

# refresh 会先注销幽灵路径，再登记系统目录副本。已启用时不再 disable / enable，避免多弹允许窗口。
xcrun swiftc "$ROOT/scripts/check_tis.swift" -o /tmp/check_tis_meifeng \
  -framework Foundation -framework Carbon
/tmp/check_tis_meifeng refresh
open "$APP"
sleep 1
for p in \
  "$APP/Contents/Resources/MeifengWubiIME.payload" \
  "/Applications/MeifengWubi.app/Contents/Resources/MeifengWubiIME.payload" \
  "/Applications/玫枫五笔.app/Contents/Resources/MeifengWubiIME.payload" \
  "$DD/Build/Products/Release/MeifengWubiIME.app" \
  "$IME_USER"
do
  "$LSREG" -u "$p" 2>/dev/null || true
done
/tmp/check_tis_meifeng refresh
# 只结束输入法自己。菜单进程继续跑，下次切换时会拉起刚换上的二进制。
killall MeifengWubiIME 2>/dev/null || true

echo "已安装到: $IME_DEST"
echo "菜单栏应显示「玫枫」；设置里名称为「玫枫五笔」。请在文本框试打 gw（瓜）等。"
echo "若仍看不到，关掉系统设置后重跑本脚本；重复项请在「键盘 → 输入法 → 编辑…」用「-」删到一条。"
# 确认没有用户目录进程
if pgrep -lf "$HOME/Library/Input Methods/MeifengWubiIME" >/dev/null 2>&1; then
  echo "警告: 仍有进程来自用户目录，请删掉 ~/Library/Input Methods/MeifengWubiIME.app 后重跑。"
fi
# 确认 LS 不再指向 payload
if "$LSREG" -dump 2>/dev/null | rg -q 'MeifengWubiIME\.payload'; then
  echo "警告: Launch Services 仍登记了 MeifengWubiIME.payload，请再点宿主里的「刷新状态」。"
fi
