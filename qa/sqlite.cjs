// Run from repository root with Node 24. Uses the packaged schema and UI adapter.
// Emulates the Java bridge with real SQLite transactions, not Android instrumentation.
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs')
const {DatabaseSync}=require('node:sqlite')
const base='app/src/main/assets/'
const html=fs.readFileSync(base+'EditReport.html','utf8')
const code=html.slice(html.indexOf('const nativeStore='),html.indexOf('function save('))+
 '\n'+html.slice(html.indexOf('function validShootingDate'),html.indexOf('function restore()'))
const schema=fs.readFileSync(base+'schema.sql','utf8')
const names=['Projects','ShootingDays','Locations','LocationVisits','Cameras','ShotTypes','Takes','Drafts','Settings','Attributes']
const data={version:1,current:'p',start:'06:00',carry:true,remind:true,remindAt:'20:00',custom:'keep',nested:[true,1.25,{field:null}],
 drafts:{'p:2026-12-23:new':{scene:'09',camera:'A',notes:'draft'}},projects:[
 {id:'p',name:'ONE MINUTE',director:'Neel',cameras:['A','B'],days:[
 {date:'2026-12-23',by:'Kiran',location:'Hyd',visits:[{name:'Hyd',at:null},{name:'Vizag',at:501},{name:'Hyd',at:601}],
 takes:Array.from({length:120},(_,i)=>({id:'t'+i,scene:'01A',take:'02',visit:i%3,camera:'A',card:'A001',clip:'C'+String(i+1).padStart(4,'0'),type:'Master',notes:'తెలుగు 🎬 '+i,desc:'a\nb',time:'07:00 AM'}))},
 {date:'2026-12-22',location:'Vizag',takes:[]}]},
 {id:'q',name:'Second',arch:true,days:[{date:'2026-12-23',location:'Hyd',takes:[]}]}]}
const copy=x=>JSON.parse(JSON.stringify(x))
let v2=null,removed=0,last,fail=false,legacy=null,reads=0,old=JSON.stringify(data),db
function reset(){
 if(db)db.close()
 db=new DatabaseSync(':memory:');db.exec(schema)
}
const scalar=sql=>Object.values(db.prepare(sql).get())[0]
function readRows(){
 const out={verified:true,v2,revision:scalar('SELECT COALESCE(MAX(revision),0) FROM Settings'),legacy}
 for(const t of names)out[t]=db.prepare('SELECT * FROM '+t).all().map(r=>{delete r.revision;return Object.values(r)})
 return JSON.stringify(out)
}
function commitRows(json){
 const patch=last=JSON.parse(json)
 db.exec('BEGIN')
 try{
  assert.equal(patch.revision,JSON.parse(readRows()).revision)
  for(const t of names){
   const {writes,remove}=patch[t]
   for(const k of remove)db.prepare('DELETE FROM '+t+' WHERE id=?').run(k)
   for(const row of writes){
    const vals=t==='Settings'?[...row,patch.revision+1]:row
    db.prepare('INSERT INTO '+t+' VALUES('+vals.map(()=>'?')+')').run(...vals)
    if(fail&&t==='Takes')throw Error('simulated disk full')
   }
  }
  if(!patch.revision||patch.restore||patch.backup)db.prepare('INSERT INTO BackupHistory(event_ms,event) VALUES(?,?)').run(Date.now(),!patch.revision?'migration':patch.restore?'restore':'backup_saved')
  db.exec('COMMIT');legacy=null;v2=null;return true
 }catch(e){db.exec('ROLLBACK');return false}
}
function boot(){
 const c=vm.createContext({crypto:require("crypto").webcrypto,$:()=>({}),window:{FinalTakeDB:{readRows,commitRows}},db:null,key:'editreport1',locked:false,
  localStorage:{removeItem:()=>{removed++;old=null},getItem:()=>{reads++;return old}},blank:()=>({version:1,projects:[],drafts:{},start:'06:00',carry:true})})
 vm.runInContext(code,c);return c
}
reset()
fail=true;assert(boot().locked);assert.equal(scalar('SELECT count(*) FROM Projects'),0)
assert.equal(removed,0);fail=false;const a=boot();assert(removed);assert(!a.locked);assert.equal(reads,2)
const stale=boot();assert.deepEqual(copy(stale.db.nested),data.nested);assert.equal(reads,2)
assert.deepEqual(copy(stale.db.projects[0].days[0].takes),data.projects[0].days[0].takes)
assert.equal(stale.db.projects[1].arch,true);assert.equal(stale.db.custom,'keep')
assert.equal(stale.db.drafts['p:2026-12-23:new'].notes,'draft')
assert.equal(scalar('SELECT count(*) FROM Locations'),3)
assert.equal(scalar('SELECT count(*) FROM LocationVisits'),5)
assert.equal(scalar('SELECT count(*) FROM Takes'),120)
assert.equal(scalar("SELECT name FROM Locations JOIN LocationVisits v ON v.location_id=Locations.id JOIN Takes t ON t.visit_id=v.id WHERE t.id='t1'"),'Vizag')
a.db.projects[0].days[0].takes[50].notes='Updated';a.persist(a.db)
assert.equal(last.Takes.writes.length,1);assert.equal(last.Projects.writes.length,0)
assert.throws(()=>stale.persist(stale.db))
let before=readRows();fail=true;assert.throws(()=>a.persist(data,true));assert.equal(before,readRows());fail=false
a.db.projects[0].days[0].takes.splice(5,1);delete a.db.drafts['p:2026-12-23:new'];a.persist(a.db)
assert.equal(boot().db.projects[0].days[0].takes.length,119)
assert.equal(scalar('SELECT COUNT(*) FROM Drafts'),0)
a.persist(data,true);a.persist(data,false,true)
assert.equal(scalar('SELECT count(*) FROM BackupHistory'),3)
assert.deepEqual(copy(boot().db.projects[0].days[0].takes),data.projects[0].days[0].takes)
assert.throws(()=>db.exec("UPDATE Takes SET camera_id='missing' WHERE id='t1'"))
assert.throws(()=>db.exec("UPDATE Takes SET clip_number='c0001' WHERE id='t1'"))
assert.throws(()=>db.exec("UPDATE ShootingDays SET shooting_date='2026-02-29'"))
assert.throws(()=>db.exec("UPDATE Takes SET visit_id=(SELECT id FROM LocationVisits WHERE project_id='q') WHERE id='t1'"))
assert.equal(scalar('PRAGMA integrity_check'),'ok');assert.equal(db.prepare('PRAGMA foreign_key_check').all().length,0)
reset();legacy=copy([...a.records(data)]);old='malformed';fail=true
assert(boot().locked);assert(legacy);fail=false;let upgraded=boot();assert(!upgraded.locked)
assert.equal(legacy,null);assert.equal(reads,2);assert.equal(boot().db.projects[0].days[0].takes.length,120)
reset();old=null;assert(!boot().locked);assert.equal(boot().db.projects.length,0)
console.log('PASS clean install, both migrations, rollback and retry, reopen, 120 takes, draft, archive, locations, partial update, stale writer, delete, restore, backup log, constraints and integrity')
reset()
v2=JSON.parse(fs.readFileSync('qa/v2.fixture','utf8'))
fail=true;assert(boot().locked);assert(v2);fail=false
const migrated=boot()
assert(!migrated.locked)
assert.deepEqual(copy(boot().db.projects[0].days[0].takes),data.projects[0].days[0].takes)
assert.equal(migrated.db.drafts['p:2026-12-23:new'].notes,'draft')
assert.deepEqual(copy(migrated.db.nested),data.nested)
for(const t of names)assert.equal(scalar("SELECT count(*) FROM "+t+" WHERE substr(id,1,1) IN ('[','{')"),0)
const tmp=fs.mkdtempSync(require('path').join(require('os').tmpdir(),'ft-'))+'/copy.db'
db.exec('PRAGMA user_version=4')
db.prepare('VACUUM INTO ?').run(tmp)
const original=readRows()
db.close()
db=new DatabaseSync(tmp,{readOnly:true})
assert.equal(readRows(),original)
assert.equal(scalar('PRAGMA integrity_check'),'ok')
assert.equal(scalar('PRAGMA user_version'),4)
assert(!boot().locked)
const snapshot=JSON.parse(original)
reset()
const target=boot()
target.persist(migrated.verifyRows(snapshot),true)
assert.equal(boot().db.projects[0].days[0].takes.length,120)
snapshot.Takes[0][3]='broken'
assert.throws(()=>migrated.verifyRows(snapshot))
fs.unlinkSync(tmp)
console.log('PASS v2 upgrade, metadata, SQLite snapshot round trip and broken reference rejection')
reset()
db.close()
db=new DatabaseSync(':memory:')
db.exec(fs.readFileSync('qa/schema3.sql','utf8'))
old=JSON.stringify(data)
const current=boot()
assert(!current.locked)
db.exec('BEGIN;'+fs.readFileSync(base+'upgrade4.sql','utf8')+';COMMIT')
assert.equal(scalar('SELECT COUNT(*) FROM Takes'),120)
assert.equal(db.prepare('pragma foreign_key_check').all().length,0)
const takes=current.db.projects[0].days[0].takes
for(let i=0;i<3;i++)takes.push({...takes[0],id:'pending'+i,card:i?'':'A001',clip:''})
current.persist(current.db)
assert.equal(boot().db.projects[0].days[0].takes.length,123)
takes.at(-1).card='A001';takes.at(-1).clip='C0001'
assert.throws(()=>current.persist(current.db))
takes.at(-1).clip='C0999'
current.persist(current.db)
assert.equal(boot().db.projects[0].days[0].takes.at(-1).clip,'C0999')
assert.equal(scalar('pragma integrity_check'),'ok')
console.log('PASS v3 migration, pending blanks, partial take, duplicate blocked and completion')

