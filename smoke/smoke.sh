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

step tools
archs="-arch arm64 -arch x86_64"
clang $archs -fobjc-arc -framework Foundation -framework CoreGraphics -framework IOKit -o /tmp/logger $here/tool.m
clang $archs -dynamiclib -fobjc-arc -framework Foundation -framework CoreGraphics -framework IOKit -o /tmp/fake.dylib $here/fake.m
codesign --force -s - /tmp/logger; codesign --force -s - /tmp/fake.dylib
for s in kTCCServiceAccessibility kTCCServiceListenEvent kTCCServicePostEvent; do grant $s /tmp/logger 1; grant $s /private/tmp/logger 1; done

step "first launch"; open "$app"; sleep 10; state; shot 1-first-launch

step "enable without permission"; open "macmousefix:restarthelper?delay=0"; sleep 12; state; shot 2-waiting-for-permission

step "permission given"; grant kTCCServiceAccessibility com.nuebling.mac-mouse-fix.helper 0; grant kTCCServiceListenEvent com.nuebling.mac-mouse-fix.helper 0
sudo pkill tccd; open "macmousefix:restarthelper?delay=0"; sleep 12; state; shot 3-permission-given

step "switch to a helper with the simulated mouse"
osascript -e 'tell application "Mac Mouse Fix" to quit'; sleep 2; launchctl bootout "gui/$(id -u)/com.nuebling.mac-mouse-fix.helper"; sleep 2; state
for n in sm_launchd default_launchd; do find "$app" -name "$n.plist" -exec /usr/libexec/PlistBuddy -c "Add EnvironmentVariables dict" -c "Add EnvironmentVariables:DYLD_INSERT_LIBRARIES string /tmp/fake.dylib" {} \; ; done
codesign --force -s - --entitlements /tmp/app.entitlements "$helper"; codesign --force -s - --entitlements /tmp/app.entitlements "$app"
run() {
  step "side buttons: $1"
  /usr/bin/python3 - "$support/config.plist" "$1" <<'P'
import plistlib,sys
p=sys.argv[1]; d=plistlib.load(open(p,'rb'))
def r(b,dur,key): return {'trigger':{'button':b,'duration':dur,'level':1},'modifiers':{},'effect':{'type':'keyboardShortcut','keycode':key,'flags':0}}
def m(b,trigger,effect): return {'trigger':trigger,'modifiers':{'buttonModifiers':[{'button':b,'level':1}]},'effect':effect}
mapped=[r(4,'click',97),r(5,'click',98),r(5,'hold',100),m(5,'dragTrigger',{'modifiedDragType':'twoFingerSwipe'}),m(4,'scrollTrigger',{'modifiedScrollEffectModification':'zoom'})]
d['Remaps']=mapped if sys.argv[2]=='mapped' else []
d['State']['remapsAreInitialized']=True
plistlib.dump(d,open(p,'wb'))
P
  [ $1 = mapped ] && echo "button 4 click = key 97, button 5 click = key 98, button 5 hold = key 100, 5+drag = scroll, 4+wheel = zoom"
  : > $out/events.txt; /tmp/logger >> $out/events.txt 2>&1 & l=$!
  sleep 1; open "$app"; sleep 4; open "macmousefix:restarthelper?delay=0"; sleep 32
  kill $l; cp $out/events.txt $out/events-$1.txt; cat $out/events-$1.txt; state; shot 4-$1
  osascript -e 'tell application "Mac Mouse Fix" to quit'; sleep 2
}
run mapped; run plain

step "crashes and log"
find ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports -iname '*mouse*' -exec cp {} $out/ \; 2>/dev/null
ls -la "$support"
log show --last 6m --info --predicate 'process BEGINSWITH "Mac Mouse Fix" AND NOT subsystem BEGINSWITH "com.apple"' --style compact 2>/dev/null | tail -400 > $out/mmf-log.txt; wc -l $out/mmf-log.txt
