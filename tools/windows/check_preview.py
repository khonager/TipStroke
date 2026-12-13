import zipfile, struct, hashlib, pathlib
f=pathlib.Path('TipStroke-Windows-x64.zip')
with zipfile.ZipFile(f) as z:
 assert z.testzip() is None
 names=z.namelist()
 assert all(not n.startswith('/') and '..' not in n.split('/') for n in names)
 for name in ['tipstroke.exe','flutter_windows.dll','data/app.so','data/icudtl.dat','data/flutter_assets/assets/fonts/Nunito.ttf','data/flutter_assets/assets/brushes/android_presets.json']:
  assert z.getinfo(name).file_size > 0
 exe=z.read('tipstroke.exe')
 assert exe[:2]==b'MZ'
 off=struct.unpack_from('<I',exe,0x3c)[0]
 assert exe[off:off+6]==b'PE\x00\x00\x64\x86'
 print('Windows x64 PE verified;',len(names),'entries')
 print([n for n in names if '/' not in n])
digest=hashlib.sha256(f.read_bytes()).hexdigest()
print(digest)
pathlib.Path(f.name+'.sha256').write_text(digest+'  '+f.name+'\n')
