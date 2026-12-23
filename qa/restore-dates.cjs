const {chromium}=require('playwright'),assert=require('node:assert/strict')
;(async()=>{const b=await chromium.launch({channel:'chrome'})
try{
const p=await b.newPage({timezoneId:'Asia/Kolkata'});p.setDefaultTimeout(12000)
await p.goto(require('url').pathToFileURL(require('path').resolve('assets/EditReport.html')).href)
await p.getByText('Explore sample projects').click()
const before=await p.evaluate('localStorage.getItem(key)'),live=await p.evaluate('JSON.stringify(db)')
async function send(date){
const data=JSON.parse(before);data.projects[0].name='Replacement';data.projects.at(-1).days.at(-1).date=date
await p.evaluate("$('toast').textContent=''")
await p.locator('#reader').setInputFiles({name:'test.json',mimeType:'application/json',buffer:Buffer.from(JSON.stringify(data))})
await p.waitForFunction("pop.open||$('toast').textContent.length>0")
}
const bad=['2026-99-99','2026-02-29','2024-02-30','1900-02-29','2026-04-31','2026-00-12','2026-12-00','2026-13-01','2026-01-32','0000-01-01','2026-1-01','2026-01-01T00:00Z','',null,undefined,20261223,['2024-02-29']]
for(let d of bad){await send(d);assert.equal(await p.evaluate('pop.open'),false);assert.match(await p.locator('#toast').innerText(),/Invalid shooting date/);assert.equal(await p.evaluate('localStorage.getItem(key)'),before);assert.equal(await p.evaluate('JSON.stringify(db)'),live)}
console.log(bad.length,'invalid cases rejected, storage and memory unchanged')
for(let d of ['2026-02-28','2026-04-30','2025-12-31','2000-02-29','2024-02-29']){
await send(d);assert(await p.evaluate('pop.open'));await p.getByText(d==='2024-02-29'?'Replace and restore':'Cancel',{exact:true}).click()}
await p.reload();assert.equal(await p.evaluate('db.projects[0].name'),'Replacement');assert.equal(await p.evaluate('p.days.at(-1).date'),'2024-02-29');console.log('5 valid dates accepted; leap day restore persisted')
}finally{await b.close()}})().catch(e=>{console.error(e);process.exitCode=1})

