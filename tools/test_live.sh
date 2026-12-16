#!/bin/bash
# Launch a uniquely identified test copy; no installation, login item, hooks or network.
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/deskpet-check.XXXXXXXX")
B="$T/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"
cp work/sheet.webp assets/lines.json "$B/Resources/"
python3 - "$T" <<'PY'
from pathlib import Path
import sys
s=Path('Sources/main.swift').read_text()
start=s.index('        signals.start();');end=s.index('\n    }',start)
s=s[:start]+'''        defaults.set(true, forKey:"deskpetWelcomed")
        startDesktop(); refreshAppearance()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
            let model = studio.model
            model.set("petScale",1.4); model.set("petOpacity",0.75)
            require(petSize.height == 210 && abs(panel.alphaValue-0.75)<0.01,"live appearance")
            hidePet(minutes:5); require(!panel.isVisible && petHidden,"hidden")
            talk(); require(!bubble.isVisible,"talk hidden")
            speak("通知のテスト",hold:30,lock:true); require(inbox.unread == 1 && !bubble.isVisible,"deferred")
            revealPet(); require(panel.isVisible && !petHidden,"revealed")
            model.set("workMinutes",38); pomodoro.begin(); pomodoro.togglePause()
            require(pomodoro.paused && pomodoro.plan.work == 2280,"pause custom timer")
            pomodoro.togglePause(); pomodoro.stop(); require(!pomodoro.running,"stop")
            let count = inbox.unread
            let host = NSHostingView(rootView:StudioView(m:model))
            host.frame = NSRect(x:0,y:0,width:780,height:580)
            let w = NSWindow(contentRect:host.frame,styleMask:.borderless,backing:.buffered,defer:false)
            w.contentView = host
            for page in StudioPage.allCases {
                model.page = page
                RunLoop.current.run(until:Date().addingTimeInterval(0.12))
                host.layoutSubtreeIfNeeded()
                guard let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { exit(2) }
                host.cacheDisplay(in:host.bounds,to:rep)
                guard let data = rep.representation(using:.png,properties:[:]), data.count > 10000 else { exit(3) }
                try! data.write(to:URL(fileURLWithPath:"build/live-"+page.rawValue+".png"))
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) { [self] in
            require(inbox.unread == count,"no replay duplicates")
            print("aspect",scene.pet.xScale,scene.pet.yScale,"lock",bubble.locked)
            require(abs(scene.pet.yScale - scene.pet.xScale) < 0.025 && bubble.locked,"aspect and memo protection")
            if CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
                let rendered = frameCount
                print("frame state", rendered, tweens.count, frameHooks.count)
                RunLoop.current.run(until:Date().addingTimeInterval(0.85))
                require(frameCount == rendered,"no idle fallback frames during sleep")
            } else { require(frameCount > 0,"rendering") }
            print("OK live",frameCount); exit(0)
            }
        }''' +s[end:]
Path(sys.argv[1],'main.swift').write_text('import SwiftUI\n'+s)
PY
mkdir -p build
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$B/MacOS/deskpet"
mkdir -p "$T/support" "$T/cache"
export DESKPET_SUPPORT_DIR="$T/support" DESKPET_CACHE_DIR="$T/cache" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
codesign --force --sign - "$T/Probe.app"
"$B/MacOS/deskpet"
