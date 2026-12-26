from pathlib import Path
def sub(s,a,b,t):
 i=s.index(a)
 return s[:i]+t+s[s.index(b,i):]
p=Path('lib/store.dart')
s=p.read_text().replace("import 'dart:io';","")
s=sub(s,"import 'package:drift/native","import 'package:uuid","import 'package:drift/web.dart';\n")
s=sub(s,'Store(File','@override',"""Store(this.schema):super(WebDatabase.withStorage(DriftWebStorage.volatile()));\n""")
s=s[:s.index('Future<void> backup(')]+'}\n'
p.write_text(s)
p=Path('lib/main.dart')
s=p.read_text().replace("import 'dart:io';","").replace("import 'package:path_provider/path_provider.dart';","")
s=sub(s,'final dir = await getApplication','await rootBundle','final db = Store(')
s=sub(s,'final temp = await Directory','Future<Data?> editor',"""notice('Use the Android app for database backup and restore.');}
 """)
s=s.replace('Stored on this device','Temporary data · Refresh to reset').replace('Restore from Backup','Restore · Android only')
p.write_text(s)
p=Path('web/index.html')
s=p.read_text()
s=sub(s,'<title>','</title>','<title>FinalTake | Web preview')
s=s.replace('<body>',"""<body style="margin:0;background:#e3edea"><script src="sql-wasm.js"></script>
<style>body{display:grid;place-content:center;height:100dvh;font:14px system-ui;color:#185742}#phone{position:relative;width:min(100vw,440px);height:min(100dvh,900px);background:white;box-shadow:0 4px 42px #123c3730;overflow:hidden}#start{position:absolute;inset:42% 0 auto;text-align:center}</style>
<div id="phone"><div id="start"><b>FinalTake</b><p>Opening your test workspace…</p></div></div>""")
p.write_text(s)
Path('web/flutter_bootstrap.js').write_text("""{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({config:{hostElement:document.getElementById('phone'),canvasKitBaseUrl:'canvaskit/'},onEntrypointLoaded:async engine=>{const app=await engine.initializeEngine({hostElement:document.getElementById('phone'),canvasKitBaseUrl:'canvaskit/'});await app.runApp();document.getElementById('start')?.remove()}});""")
