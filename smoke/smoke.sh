#!/bin/bash
# Runs only on a disposable GitHub Mac.
[ "$GITHUB_ACTIONS" = true ] || { echo "not a disposable machine"; exit 1; }
out=/tmp/out; mkdir -p $out; here=$(cd "$(dirname "$0")" && pwd)
app="/Applications/Mac Mouse Fix.app"; helper="$app/Contents/Library/LoginItems/Mac Mouse Fix Helper.app"
support="$HOME/Library/Application Support/com.nuebling.mac-mouse-fix"
step() { echo; echo "===== $(date +%T) $*"; }
shot() { screencapture -x "$out/$1.png" && sips -Z 1400 "$out/$1.png" >/dev/null; }
state() { ps -Ao pid,etime,comm | grep "Mac Mouse Fix" | grep -v grep; ls ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports 2>/dev/null | grep -i mouse; }
grant() { sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,flags,indirect_object_identifier) VALUES ('$1','$2',$3,2,3,1,0,'UNUSED');"; }

step system; sw_vers; csrutil status; nvram boot-args 2>&1
defaults write -g AppleLanguages '("zh-Hans-CN")'; defaults write -g AppleLocale zh_CN

step install
git clone -q --depth 1 -b build-output/ci/self-arm "https://github.com/$GITHUB_REPOSITORY.git" /tmp/build && cat /tmp/build/info.txt
ditto -x -k /tmp/build/app.zip /Applications
/usr/libexec/PlistBuddy -c "Add com.apple.security.app-sandbox bool false" /tmp/app.entitlements >/dev/null
codesign --force --deep -s - "$app/Contents/Frameworks/Sparkle.framework"
find "$app" -name '*.dylib' -exec codesign --force -s - {} \;
codesign --force -s - --entitlements /tmp/app.entitlements "$helper"; codesign --force -s - --entitlements /tmp/app.entitlements "$app"
codesign --verify --deep --strict "$app" && echo signature ok

step tool
clang -fobjc-arc -framework Foundation -framework CoreGraphics -framework ApplicationServices -framework IOKit -o /tmp/tool $here/tool.m
/usr/libexec/PlistBuddy -c "Add com.apple.developer.hid.virtual.device bool true" -c "Add com.apple.hid.manager.user-access-device bool true" /tmp/tool.entitlements >/dev/null
cp /tmp/tool /tmp/logger; codesign --force -s - /tmp/logger; codesign --force -s - --entitlements /tmp/tool.entitlements /tmp/tool
for s in kTCCServiceAccessibility kTCCServiceListenEvent kTCCServicePostEvent; do grant $s /tmp/logger 1; grant $s /private/tmp/logger 1; done

step "first launch"; open "$app"; sleep 10; state; shot 1-first-launch

step "enable without permission"; open "macmousefix:restarthelper?delay=0"; sleep 12; state; shot 2-waiting-for-permission

step "close and reopen the app while the helper waits"
osascript -e 'tell application "Mac Mouse Fix" to quit'; sleep 3; open "$app"; sleep 8; state; shot 3-reopened

step "settings"
osascript -e 'tell application "Mac Mouse Fix" to quit'; sleep 2
/usr/bin/python3 - "$support/config.plist" <<'P'
import plistlib,sys
p=sys.argv[1]; d=plistlib.load(open(p,'rb'))
def r(b,dur,key): return {'trigger':{'button':b,'duration':dur,'level':1},'modifiers':{},'effect':{'type':'keyboardShortcut','keycode':key,'flags':0}}
d['Remaps']=[r(4,'click',97),r(5,'click',98),r(5,'hold',100)]
d['State']['remapsAreInitialized']=True
plistlib.dump(d,open(p,'wb')); print('mapped: button 4 click = key 97, button 5 click = key 98, button 5 hold = key 100')
P

step "permission given"; grant kTCCServiceAccessibility com.nuebling.mac-mouse-fix.helper 0; grant kTCCServiceListenEvent com.nuebling.mac-mouse-fix.helper 0
sudo pkill tccd; sleep 15; state; shot 4-permission-given

step "side buttons with actions"
/tmp/logger log >> $out/events-mapped.txt 2>&1 & l=$!
sleep 1; /tmp/tool mouse >> $out/events-mapped.txt 2>&1; echo "tool exit $?"; kill $l; cat $out/events-mapped.txt; state

step "side buttons without actions"
/usr/bin/python3 - "$support/config.plist" <<'P'
import plistlib,sys
p=sys.argv[1]; d=plistlib.load(open(p,'rb')); d['Remaps']=[]; plistlib.dump(d,open(p,'wb'))
P
open "macmousefix:restarthelper?delay=0"; sleep 12
/tmp/logger log >> $out/events-plain.txt 2>&1 & l=$!
sleep 1; /tmp/tool mouse >> $out/events-plain.txt 2>&1; echo "tool exit $?"; kill $l; cat $out/events-plain.txt; state; shot 5-end

step "crashes and log"
find ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports -iname '*mouse*' -exec cp {} $out/ \; 2>/dev/null
ls -la "$support"
log show --last 6m --info --predicate 'process BEGINSWITH "Mac Mouse Fix" AND NOT subsystem BEGINSWITH "com.apple"' --style compact 2>/dev/null | tail -400 > $out/mmf-log.txt; wc -l $out/mmf-log.txt
