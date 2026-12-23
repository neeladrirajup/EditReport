// Node 22.13+ exercises the exact WebView storage adapter against real SQLite.
// Android's JS interface is simulated. Reuse the schema and SQL in TakeStore.java.
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs')
const {DatabaseSync}=require('node:sqlite')
const base='app/src/main/'
const html=fs.readFileSync(base+'assets/EditReport.html','utf8')
const code=html.slice(html.indexOf('const nativeStore='),html.indexOf('function save()'))
const java=fs.readFileSync(base+'java/com/neelpenmetsa/editreport/TakeStore.java','utf8')
const sql=prefix=>java.split('"').find(s=>s.startsWith(prefix))
const db=new DatabaseSync(':memory:')
for(const prefix of ['CREATE TABLE records','CREATE TABLE state','INSERT INTO state'])db.exec(sql(prefix))
let fail=false,last,reads=0
function readRows(){
 const revision=db.prepare(sql('SELECT revision')).get().revision
 const rows=db.prepare(sql('SELECT path')).all().map(x=>[x.path,x.payload])
 return JSON.stringify({revision,rows})
}
function commitRows(json){
 const patch=last=JSON.parse(json)
 db.exec('BEGIN')
 try{
  assert.equal(patch.revision,JSON.parse(readRows()).revision)
  for(const key of patch.deletes)db.prepare(sql('DELETE FROM')).run(key)
  for(const row of patch.writes){
   db.prepare(sql('INSERT OR REPLACE')).run(...row)
   if(fail)throw Error('simulate disk full')
  }
  assert.equal(JSON.parse(readRows()).rows.length,patch.count)
  db.exec(sql('UPDATE state'))
  db.exec('COMMIT')
  return true
 }catch(e){db.exec('ROLLBACK');return false}
}
const seed={version:1,start:'06:00',carry:true,current:'p',drafts:{abc:{notes:'unsaved'}},projects:[
 {id:'p',name:'ONE MINUTE',cameras:['A','B'],days:[{date:'2026-12-23',visits:[{name:'Hyd',at:null}],takes:Array.from({length:120},(_,i)=>({id:'id'+i,notes:'తెలుగు 🎬 '+i}))}]},
 {id:'arch',arch:true,name:'Archived',days:[]}]}
const legacy=JSON.stringify(seed)
function boot(){
 let ctx=vm.createContext({key:'editreport1',window:{FinalTakeDB:{readRows,commitRows}},localStorage:{getItem:()=>{reads++;return legacy}},db:null,locked:false})
 vm.runInContext(code,ctx)
 return ctx
}
fail=true
assert(boot().locked)
assert.equal(JSON.parse(readRows()).rows.length,0)
fail=false
const a=boot()
const snapshot=x=>JSON.parse(JSON.stringify(x.db))
assert.deepEqual(snapshot(a),seed)
let stale=boot()
assert.deepEqual(snapshot(stale),seed)
assert.equal(reads,2)
a.db.projects[0].days[0].takes[50].notes='Updated'
a.persist(a.db)
assert.equal(last.writes.length,1)
assert.throws(()=>stale.persist({...stale.db,carry:false}))
assert.deepEqual(snapshot(boot()),snapshot(a))
const good=readRows()
a.db.projects[0].days[0].takes.splice(4,1)
delete a.db.drafts.abc
fail=true
assert.throws(()=>a.persist(a.db,true))
assert.equal(readRows(),good)
fail=false
a.persist(a.db)
assert.deepEqual(snapshot(boot()),snapshot(a))
a.persist(seed,true)
assert.deepEqual(snapshot(boot()),seed)
db.exec("DELETE FROM records WHERE path='projects/0/days/0/takes/1'")
assert(boot().locked)
assert.equal(reads,2)
console.log('PASS migration, rollback, reopen, single-row update, stale write rejection, delete, restore, incomplete database')
