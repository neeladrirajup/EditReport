const {chromium}=require('playwright'),fs=require('fs'),url=require('url').pathToFileURL(require('path').resolve('assets/EditReport.html')).href
;(async()=>{let b=await chromium.launch({channel:'chrome'}),log=[]
async function group(name,fn,sample=true){
let p=await b.newPage({viewport:{width:393,height:850}});p.setDefaultTimeout(15000)
let ev=s=>p.evaluate(s),l=s=>p.locator(s),click=s=>p.getByText(s,{exact:true}).filter({visible:true}).last().click(),fill=async a=>{for(let [k,v] of Object.entries(a))await l('[name="'+k+'"]').fill(v)},ok=async (n,s)=>{let val=await ev(s);log.push([val?'PASS':'FAIL',name,n]);if(!val)console.log('FAIL',name,n)},submit=()=>l('#f button.primary').last().click()
p.on('pageerror',e=>{log.push(['ERROR',name,e.message]);console.log(e.message)})
try{
await p.addInitScript(()=>{window.files=[];window.Device={write:(name,mime,data,share)=>files.push({name,mime,data,share}),printReport:()=>window.printed=true}})
await p.goto(url);if(sample)await click('Explore sample projects')
await fn({p,ev,l,click,fill,ok,submit})
}catch(e){console.log(name,e.message.slice(0,210),(await l('body').innerText()).slice(-160));log.push(['BLOCKED',name,e.message.slice(0,140)])}finally{await p.close()}}
await group('project',async({p,ev,l,click,fill,ok,submit})=>{
await l('.stack button').first().click();await submit();await ok('empty rejected','!!document.querySelector("input:invalid")')
await fill({name:'Short',production:'Films',director:'Director',dop:'DOP'});await submit();await fill({by:'Kiran',location:'Hyd'});await submit();await ok('created',"p.name==='SHORT'&&r.location==='Hyd'")
await click('Projects');await click('Edit Project');await fill({production:'Updated'});await submit();await ok('edit',"p.production==='Updated'");await l('#q').fill('missing');await ok('search',"!document.querySelector('.pc')");await l('#q').fill('');await l('.pc-more').first().click();await click('Archive project');await ok('archive','db.projects[0].arch');await click('Restore');await ok('restore','!p.arch');await p.reload();await ok('reload',"p.production==='Updated'")
},false)
await group('take',async({p,ev,l,click,fill,ok,submit})=>{
await l('.fab').click();await ok('next',"$('f').elements.clip.value==='C006'");await fill({clip:'C005'});await submit();await ok('duplicate rejected',"r.takes.length===5&&page==='form'")
await fill({clip:'C006',desc:'తెలుగు\nSecond',notes:'Check'});await p.reload();await l('.fab').click();await ok('draft',"$('f').elements.notes.value==='Check'");await submit();await ok('save',"r.takes.length===6");await l('.take-card').first().click();await fill({notes:'Edited'});await submit();await ok('edit',"r.takes.at(-1).notes==='Edited'&&r.takes.at(-1).desc.includes('తెలుగు')")
await l('.take-card').first().click();await click('Delete');await click('Delete take');await ok('delete','r.takes.length===5');await click('Undo');await ok('undo','r.takes.length===6')
await l('.fab').click();await l('#cameraKeys button').last().click();await l('#custom').fill('Camera B');await click('Use camera');await ok('camera B',"$('f').elements.camera.value==='B'&&$('f').elements.clip.value==='C001'");await submit();await l('.fab').click();await l('#cameraKeys button').first().click();await ok('camera A resumes',"$('f').elements.clip.value==='C007'");await l('.step button').nth(1).click();await ok('scene change resets take',"$('f').elements.take.value==='01'");await click('Cancel');await ok('cancel','r.takes.length===7')
})
await group('log',async({p,ev,l,click,fill,ok,submit})=>{
await ev('details()');await click('Change Location');await l('#placeName').fill('Hospital');await click('Change Location');await l('.fab').click();await submit();await p.reload();await ok('location history',"placeOf(r,r.takes[0])==='Hyderabad'&&placeOf(r,r.takes.at(-1))==='Hospital'")
await l('#q').fill('Hospital');await ok('location search','visible.length===1');await l('#q').fill('');await click('Filters');await l('#flttype').selectOption({label:'Master'});await click('Apply filters');await ok('filter','visible.length===3');await l('.sort').click();await ok('sort',"visible[0].clip==='C001'");await l('.take-card').first().click();await click('Cancel');await ok('retain filter and order on return',"visible.length===3&&visible[0].clip==='C001'")
await click('Projects');await click('Open Project');await ok('switch',"p.name==='Fragments'&&r.takes.length===3")
})
await group('exports',async({p,ev,l,click,ok})=>{
for(let [label,file] of [['CSV file','all.csv'],['Excel workbook','all.xlsx'],['Share CSV','share.csv'],['Download PDF','all.pdf'],['CSV file','filtered.csv']]){
await ev("pop.close();home()");if(file==='filtered.csv')await l('#q').fill('C004')
await l('[aria-label=Export]').click();if(file==='filtered.csv')await l('#scope').selectOption({label:'Current results'});await click(label);await p.waitForFunction('files.length>0',null,{timeout:10000});let x=await ev('files.shift()');fs.writeFileSync(file,Buffer.from(x.data,'base64'));await ok(file+' payload',String(x.share===(file==='share.csv')&&x.data.length>50))}
await ev('pop.close();home();exportsFor([r])');await click('Print');await p.waitForTimeout(500);await ok('print handoff',"window.printed&&$('paper').innerText.includes('C005')")
await ev('pop.close();reports()');await l('summary').first().click();await p.waitForFunction("page==='preview'");await ok('report preview',"document.querySelectorAll('.entry').length===5");await ev('reports()');await l('#q').fill('Vizag');await ok('report search',"document.querySelectorAll('summary').length===1")
})
await group('backup',async({p,ev,l,click,ok})=>{
await click('Settings');await click('Back up all projects');await p.waitForFunction('files.length');let data=Buffer.from(await ev('files[0].data'),'base64');let send=async buffer=>{await l('#reader').setInputFiles({name:'test.json',mimeType:'application/json',buffer});await p.waitForTimeout(140)}
await send(Buffer.from('{}'));await ok('invalid rejected',"!pop.open&&db.projects.length===2&&$('toast').innerText.includes('Invalid')")
await ev("p.name='Changed';save()");await send(data);await click('Cancel');await ok('cancel restore',"p.name==='Changed'");await send(data);await click('Replace and restore');await p.reload();await ok('restore after reload',"db.projects.length===2&&p.name==='ONE MINUTE'&&r.takes.length===5")
let bad=JSON.parse(data);bad.projects[0].days[0].date='2026-99-99';await send(Buffer.from(JSON.stringify(bad)));await ok('invalid calendar date rejected','!pop.open');if(await ev('pop.open')){await click('Replace and restore');await ev('openProject(db.projects[0]);reports()');await ok('invalid date excluded from reports',"!app.innerText.includes('Invalid Date')")}
})
await group('settings',async({p,ev,l,click,ok})=>{
await ok('IST boundary',"day(Date.parse('2026-12-22T00:29:59Z'))==='2026-12-21'&&day(Date.parse('2026-12-22T00:30Z'))==='2026-12-22'")
await click('Settings');await ev('window.prev=db.carry');await l('.switch').first().click();await p.reload();await ok('carry preference persisted',"db.carry!==blank().carry")
await ev("db.remind=true;db.remindAt='00:00';db.reminded='';remindBackup()");await ok('reminder','pop.open');await ev("pop.close();remindBackup()");await ok('once daily','!pop.open')
await ev("Storage.prototype.setItem=()=>{throw Error('quota')};save()");await ok('save failure warning',"$('warn').innerText.includes('failed')")
})
await group('stress',async({p,ev,l,click,ok})=>{
await ev("r.takes=Array.from({length:120},(_,i)=>({...r.takes[0],id:uid(),clip:'C'+i,desc:'మొదటి షాట్ '+('dialogue '.repeat(35)),notes:'Text, with quotes and line breaks\\nnext'}));save();home()")
await p.reload();await ok('120 takes reload','r.takes.length===120&&visible.length===120')
await ev("exportsFor([r])");await click('Download PDF');await p.waitForFunction('files.length',null,{timeout:30000});fs.writeFileSync('long.pdf',Buffer.from(await ev('files.shift().data'),'base64'));await ok('multi page handoff','!pop.open')
})
await group('day',async({p,ev,ok})=>{
await ev("db.carry=true;window.lastDay=r.date;window.realNow=Date.now();Date.now=()=>realNow+86400000;rollover()");await ok('next day carry',"r.date!==lastDay&&r.takes.length===0&&r.location==='Hyderabad'&&r.by==='Kiran'")
await ev("db.carry=false;Date.now=()=>realNow+172800000;rollover()");await ok('carry disabled',"!r.location&&!r.by")
})
await group('fast entry',async({p,ev,ok,l,submit})=>{
await l('.fab').click();await submit();await ok('new take center immediately tappable',"(()=>{let a=document.querySelector('.fab'),q=a.getBoundingClientRect();return a.contains(document.elementFromPoint(q.x+q.width/2,q.y+q.height/2))})()")
})
await group('dates',async({p,ev,ok,l,click,submit,fill})=>{
await ev("daily()");await fill({by:'Assistant'});await submit();await ok('daily edit',"r.by==='Assistant'")
await ev("reports()");await l('.outline').first().click();await l('#fromDate').fill(await ev('day()'));await click('Apply dates');await ok('dates filter',"document.querySelectorAll('summary').length===1")
await ev("reports();exportsFor(p.days)");await click('CSV file');await p.waitForFunction('files.length');fs.writeFileSync('days.csv',Buffer.from(await ev('files.shift().data'),'base64'));await ok('all days',String(fs.readFileSync('days.csv','utf8').includes('Vizag')))
})
await group('layout',async({p,ev,ok})=>{
for(let width of [320,393,800,1200]){await p.setViewportSize({width,height:850});for(let f of ['home()','take()','projects()','reports()','settings()']){await ev(f);await ok(width+' '+f,'document.body.scrollWidth<=innerWidth')}}
})

console.log(log.length,log.filter(a=>a[0]==='PASS').length);fs.writeFileSync('results.json',JSON.stringify(log,null,2));await b.close()})()



