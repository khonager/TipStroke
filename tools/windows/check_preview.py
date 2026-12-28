import zipfile, struct, hashlib, pathlib, json, sys
f=pathlib.Path('TipStroke-Windows-x64.zip')
with zipfile.ZipFile(f) as z:
 assert z.testzip() is None
 names=z.namelist()
 assert all('\\' not in n and ':' not in n and not n.startswith('/') and '..' not in n.split('/') for n in names)
 assert len(names) == len(set(n.lower() for n in names))
 for name in ['tipstroke.exe','flutter_windows.dll','data/app.so','data/icudtl.dat','data/flutter_assets/assets/fonts/Nunito.ttf','data/flutter_assets/assets/brushes/android_presets.json']:
  assert z.getinfo(name).file_size > 0
 with zipfile.ZipFile('TipStroke-Windows-media-source.zip') as src:
  assert src.testzip() is None
  for path in ['build-media.sh', 'MEDIA.md']:
   assert src.read('tools/windows/'+path) == pathlib.Path('tools/windows/'+path).read_bytes()
  assert src.read('SHA256SUMS') == z.read('media/notices/SHA256SUMS')
  assert len(src.read('SHA256SUMS').splitlines()) == 4
  for line in src.read('SHA256SUMS').decode().splitlines():
   h,path=line.split()
   assert hashlib.sha256(src.read(path)).hexdigest()==h
  for path in ['COPYING.GPLv2','COPYING.LGPLv2.1','x264-COPYING.txt','SDL2-LICENSE.txt','zlib-LICENSE.txt','executables.sha256']:
   assert src.read('notices/'+path) == z.read('media/notices/'+path) != b''
  checks = {path:h for h,path in (line.split() for line in src.read('notices/executables.sha256').decode().splitlines())}
  assert set(checks) == {'ffmpeg.exe','ffprobe.exe','ffplay.exe'}
  for path,h in checks.items():
   tool = z.read('media/'+path)
   assert hashlib.sha256(tool).hexdigest()==h
   pos = struct.unpack_from('<I',tool,0x3c)[0]
   assert tool[:2]==b'MZ' and tool[pos:pos+6]==b'PE\x00\x00\x64\x86'
 exe=z.read('tipstroke.exe')
 metadata = json.loads(z.read('TipStroke-build.json'))
 assert metadata == dict(version=sys.argv[1], editor=sys.argv[2], revision=sys.argv[3], platform='windows-x64')
 assert sys.argv[1].encode('utf-16-le') in exe
 assert exe[:2]==b'MZ'
 off=struct.unpack_from('<I',exe,0x3c)[0]
 assert exe[off:off+6]==b'PE\x00\x00\x64\x86'
 print('Windows x64 PE verified;',len(names),'entries')
 print(metadata)
digest=hashlib.sha256(f.read_bytes()).hexdigest()
print(digest)
pathlib.Path(f.name+'.sha256').write_text(digest+'  '+f.name+'\n')
