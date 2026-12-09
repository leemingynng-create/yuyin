#!/bin/sh
# 出 App 图标：Chrome 无头渲染 icon.html → Yuyin/Assets.xcassets/AppIcon.appiconset/icon-1024.png（不透明）
here=$(cd "$(dirname "$0")" && pwd); out="$here/../../Yuyin/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$out"
# 无头 Chrome 偶尔整只画成一块白（没有明暗）：那种图压缩后只有 60–75 KB，正常的约 165 KB。多试几次，留细节最多的一张。
best=0
for i in 1 2 3 4 5 6 7 8; do
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --use-angle=metal --enable-unsafe-swiftshader \
    --allow-file-access-from-files --window-size=1024,1024 --force-device-scale-factor=1 --hide-scrollbars --virtual-time-budget=8000 \
    --screenshot="$here/try.png" "file://$here/icon.html?debug#${1:--58,22,128}" 2>/dev/null
  n=$(stat -f %z "$here/try.png")
  if [ "$n" -gt "$best" ]; then best=$n; cp "$here/try.png" "$here/raw.png"; fi
  [ "$best" -gt 120000 ] && break
done
rm -f "$here/try.png"
[ "$best" -gt 120000 ] || { echo "渲染失败（$best 字节），别用" >&2; exit 1; }
sips -s format png "$here/raw.png" --out "$out/icon-1024.png" >/dev/null
cat > "$out/Contents.json" <<J
{"images":[{"filename":"icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
J
echo "$out/icon-1024.png"
