const {chromium}=require('playwright'),assert=require('node:assert/strict')
;(async()=>{const b=await chromium.launch({channel:'chrome'})
try{for(let width of [393,800]){
const p=await b.newPage({viewport:{width,height:850}});p.setDefaultTimeout(12000);p.on('pageerror',console.log)
await p.goto(require('url').pathToFileURL(require('path').resolve('assets/EditReport.html')).href)
const l=s=>p.locator(s),click=s=>p.getByRole('button',{name:s,exact:true}).filter({visible:true}).first().click()
await click('Explore sample projects');await click('Filters')
for(let [k,v] of Object.entries({scene:'08',camera:'A',type:'Master',location:'Hyderabad'}))await l('#flt'+k).selectOption({label:v})
await click('Apply filters');await l('.sort').click();await l('#q').fill('Ria')
async function check(clips){assert.equal(await l('#q').inputValue(),'Ria');assert.match(await l('.sort').innerText(),/Oldest/);assert.deepEqual(await p.evaluate('visible.map(t=>t.clip)'),clips);assert.equal(await p.getByText('Filters (4)').count(),1)}
for(let op of ['Save changes','Cancel','Back']){
await l('.take-card').first().click()
if(op==='Back')await l('.back-button').click()
else{await l('[name=notes]').fill(op);await click(op)}
await check(['C001','C002','C003']);assert.equal(await p.evaluate('r.takes[0].notes'),'Save changes')
}
await l('.take-card').first().click();await l('[name=type]').selectOption({label:'Reaction'});await l('[name=type]').blur();await click('Save changes');await check(['C002','C003'])
await l('.sort').click();await l('.take-card').first().click();await click('Save changes');assert.deepEqual(await p.evaluate('visible.map(t=>t.clip)'),['C003','C002'])
console.log(width,'save, cancel, back, nonmatching edit and newest first passed')
await p.close()
}}finally{await b.close()}})()




