"""Exercise SQL literals against a disposable v4 database without the Dart runtime."""
import pathlib, sqlite3, tempfile
source=pathlib.Path('lib/store.dart').read_text()
db=sqlite3.connect(':memory:')
db.executescript(pathlib.Path('assets/schema.sql').read_text())
def run(prefix,*args):
    sql=next(line.split(prefix,1)[1].split(chr(34) if prefix=="INSERT INTO Settings" else chr(39))[0] for line in source.splitlines() if prefix in line)
    return db.execute(prefix+sql,args)
run('INSERT INTO Settings')
run('INSERT INTO Projects','p','TEST','','','')
run('INSERT INTO ShootingDays','d','p','p','2026-12-26','Neel')
run('INSERT OR IGNORE INTO Locations','l','p','Hyd')
run('INSERT INTO LocationVisits','v','p','d','l','d',0)
run('INSERT OR IGNORE INTO Cameras','c','p','A','p')
run('INSERT OR IGNORE INTO ShotTypes','s','Tracking')
for i in ['1','2']:
    run('INSERT INTO Takes',i,'p','d','d','c','s','d','08',i,'','','','','11:30')
def finish(i):
    run('UPDATE Takes','c','s','08',i,'A001','C004','','',i,'d')
finish('1')
try:
    finish('2')
    raise AssertionError('duplicate clip')
except sqlite3.IntegrityError:
    pass
assert len(run('SELECT t.*','d').fetchall())==2
db.commit()
with tempfile.TemporaryDirectory() as folder:
    run('VACUUM INTO',folder+'/copy.db')
    copy=sqlite3.connect(folder+'/copy.db')
    assert not copy.execute('pragma foreign_key_check').fetchall()
    assert copy.execute("select count(*) from Takes where clip_number=''").fetchone()==(1,)
    assert copy.execute('pragma integrity_check').fetchone()==('ok',)
    copy.close()
print('SQL checks passed')
