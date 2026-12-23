const {chromium}=require('playwright'),fs=require('fs')
;(async()=>{const b=await chromium.launch({channel:'chrome'})
try{
const url=require('url').pathToFileURL(require('path').resolve('assets/EditReport.html')).href
let p=await b.newPage({viewport:{width:393,height:850}});p.setDefaultTimeout(9000)
const ev=x=>p.evaluate(x),info=()=>ev("({message:$('toast').innerText,warning:$('warn').innerText,count:r.takes.length,stored:JSON.parse(localStorage.getItem(key)).projects.at(-1).days[0].takes.length,locked})")
await p.goto(url);await p.getByText('Explore sample projects').click()
let good=await ev('localStorage.getItem(key)')
async function save(){await p.locator('.fab').click();await p.getByText('Save Take',{exact:true}).click();return info()}
await ev("window.originalSet=Storage.prototype.setItem;Storage.prototype.setItem=()=>{throw new DOMException('Storage full','QuotaExceededError')}")
let findings={quota:await save()}
const assert=require('node:assert/strict')
assert.match(findings.quota.message,/not saved/);assert.equal(findings.quota.stored,5)
await ev('Storage.prototype.setItem=originalSet');await p.getByText('Retry',{exact:true}).click()
findings.retry=await info();assert.equal(findings.retry.stored,6)
await p.reload();findings.afterReload=await info()
await ev("localStorage.setItem(key,'{broken')");await p.reload()
await p.locator('#reader').setInputFiles({name:'good.json',mimeType:'application/json',buffer:Buffer.from(good)})
await p.getByText('Replace and restore').click();findings.restore=await info()
findings.afterRestoreSave=await save();await p.reload();findings.reopened=await info()
assert.equal(findings.afterReload.count,6);assert.equal(findings.restore.locked,false);assert.equal(findings.reopened.stored,6);assert.equal(findings.reopened.warning,'');console.log(findings);fs.writeFileSync('recovery.json',JSON.stringify(findings))
}finally{await b.close()}})()
