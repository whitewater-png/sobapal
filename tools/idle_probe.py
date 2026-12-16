"""Compile a private idle-only app. No hooks, user settings, login or installation."""
import os,sys,pathlib,tempfile,shutil,subprocess,plistlib,uuid
Path=pathlib.Path
root=Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(dir=os.environ['TMPDIR']) as tmp:
    p=Path(tmp); bundle=p/'Idle.app'; target=bundle/'Contents'; exe=target/'MacOS/deskpet'
    exe.parent.mkdir(parents=True); (target/'Resources').mkdir()
    shutil.copyfile(Path('work/sheet.webp'),target/'Resources/sheet.webp')
    shutil.copyfile(root/'assets/lines.json',target/'Resources/lines.json')
    info=plistlib.loads((root/'Resources/Info.plist').read_bytes()); info['CFBundleIdentifier']='jp.ryo.idle.'+str(uuid.uuid4());(target/'Info.plist').write_bytes(plistlib.dumps(info))
    text=(root/'Sources/main.swift').read_text();i=text.index('        signals.start();');j=text.index('\n    }',i)
    text=text[:i]+('        refreshAppearance()\n' if 'refreshAppearance()' in text else '')+"""
        idleTimer?.invalidate(); chatTimer?.invalidate()
        DispatchQueue.main.asyncAfter(deadline:.now()+2.5) { [self] in
            let t = ProcessInfo.processInfo.systemUptime, cpu = clock(), frames = frameCount
            DispatchQueue.main.asyncAfter(deadline:.now()+8) { [self] in
                let wall = ProcessInfo.processInfo.systemUptime - t
                print("frames", frameCount - frames, "wall", wall, "CPU %", Double(clock()-cpu)*100/Double(CLOCKS_PER_SEC)/wall)
                exit(0)
            }
        }"""+text[j:]
    (p/'main.swift').write_text(text)
    files=[str(f) for f in (root/'Sources').glob('*.swift') if f.name!='main.swift']
    subprocess.run(['swiftc','-target','arm64-apple-macos13.0','-O',*files,str(p/'main.swift'),'-o',str(exe)],check=True)
    subprocess.run(['codesign','--force','--sign','-',str(bundle)],check=True)
    print(info['CFBundleShortVersionString'], flush=True)
    env=dict(os.environ,DESKPET_SUPPORT_DIR=str(p/'support'),DESKPET_CACHE_DIR=str(p/'cache'),DESKPET_SIGNAL_NAME='jp.ryo.deskpet.probe.'+str(uuid.uuid4()))
    subprocess.run([str(exe)],check=True,timeout=20,env=env)
