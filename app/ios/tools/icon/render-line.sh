#!/bin/sh
# 出简笔画图标（三种外观）→ Yuyin/Assets.xcassets/AppIcon.appiconset/
here=$(cd "$(dirname "$0")" && pwd); out="$here/../../Yuyin/Assets.xcassets/AppIcon.appiconset"
C="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
rm -f "$out"/*.png; mkdir -p "$out"
for v in light dark tinted; do
  "$C" --headless=new --window-size=1024,1024 --force-device-scale-factor=1 --hide-scrollbars --default-background-color=00000000 \
    --screenshot="$out/icon-$v.png" "file://$here/line.html?v=$v" 2>/dev/null
done
# 主图标不能有透明通道
sips -s format jpeg "$out/icon-light.png" --out /tmp/icon-light.jpg >/dev/null && sips -s format png /tmp/icon-light.jpg --out "$out/icon-light.png" >/dev/null
cat > "$out/Contents.json" <<J
{"images":[
 {"filename":"icon-light.png","idiom":"universal","platform":"ios","size":"1024x1024"},
 {"appearances":[{"appearance":"luminosity","value":"dark"}],"filename":"icon-dark.png","idiom":"universal","platform":"ios","size":"1024x1024"},
 {"appearances":[{"appearance":"luminosity","value":"tinted"}],"filename":"icon-tinted.png","idiom":"universal","platform":"ios","size":"1024x1024"}
],"info":{"author":"xcode","version":1}}
J
ls -la "$out"
