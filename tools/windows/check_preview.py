import zipfile, struct, hashlib, pathlib, json, sys
f=pathlib.Path('TipStroke-Windows-x64.zip')
with zipfile.ZipFile(f) as z:
 assert z.testzip() is None
 names=z.namelist()
 assert all('\\' not in n and ':' not in n and not n.startswith('/') and '..' not in n.split('/') for n in names)
 assert len(names) == len(set(n.lower() for n in names))
 for name in ['tipstroke.exe','flutter_windows.dll','data/app.so','data/icudtl.dat','data/flutter_assets/assets/fonts/Nunito.ttf','data/flutter_assets/assets/brushes/android_presets.json']:
  assert z.getinfo(name).file_size > 0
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
