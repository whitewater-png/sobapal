# -*- coding: utf-8 -*-
# 確認用アプリの main.swift を作る：起動の後半（signals.start() 以降）を、確かめる中身（body）に差し替える。
# Timer の中で動かす（DispatchQueue.main.async の中だと、中で待っても主キューの仕事が進まない）。
# argv: main.swift body.swift 出力 最後に出す文
import sys, pathlib
src, body_path, out, final = sys.argv[1:5]
s = pathlib.Path(src).read_text()
body = pathlib.Path(body_path).read_text()
start = s.index('        signals.start();'); end = s.index('\n    }', start)
head = '''        defaults.set(true, forKey:"deskpetWelcomed")
        startDesktop(); refreshAppearance()
        DispatchQueue.global().asyncAfter(deadline: .now() + 120) { print("FAIL watchdog (120 s)"); exit(2) }
        Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { [self] _ in
            func require(_ ok:Bool, _ name:String) { if !ok { print("FAIL",name); exit(1) }; print("OK",name) }
            require(panel.isVisible && scene.sheet.cols >= 8, "loaded")
'''
tail = '''
            print("%s"); exit(0)
        }''' % final
pathlib.Path(out).write_text('import SwiftUI\n' + s[:start] + head + body + tail + s[end:])
