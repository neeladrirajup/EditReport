const {chromium}=require('playwright'),assert=require('node:assert/strict')
;(async()=>{const b=await chromium.launch({channel:'chrome'})
try{for(let [width,height] of [[320,640],[393,850],[800,1200],[1200,800]]){
let p=await b.newPage({viewport:{width,height},hasTouch:true,isMobile:true});p.setDefaultTimeout(12000)
await p.goto(require('url').pathToFileURL(require('path').resolve('assets/EditReport.html')).href)
await p.getByText('Explore sample projects').tap()
await p.locator('.fab').tap()
for(let i=0;i<3;i++){
await p.getByText('Save Take',{exact:true}).tap()
let a=await p.locator('.fab').boundingBox(),msg=await p.locator('#toast').boundingBox()
assert.match(await p.locator('#toast').innerText(),/Saved/)
assert(a.y-msg.y-msg.height>=11)
await p.touchscreen.tap(a.x+a.width/2,a.y+a.height/2)
assert.equal(await p.locator('h1').innerText(),'New Take')
assert.equal(await p.locator('[name=clip]').inputValue(),'C00'+(7+i))
}
await p.locator('form').getByText('Cancel',{exact:true}).tap()
await p.locator('.take-card').first().tap();await p.getByText('Delete',{exact:true}).tap();await p.getByText('Delete take',{exact:true}).tap();await p.getByText('Undo',{exact:true}).tap()
assert.equal(await p.locator('.take-card').count(),8)
console.log(width,'passed 3 immediate taps and undo');await p.close()
}}finally{await b.close()}})()

