// Browser fixtures use only built-in Node APIs and a disposable Chrome profile.
// node tests/website.cjs [--live] [--out=existing-folder]
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const http = require('node:http');
const { spawn } = require('node:child_process');
const assert = require('node:assert/strict');
const { setTimeout: sleep } = require('node:timers/promises');
const root = path.join(__dirname,'..');
const live = process.argv.includes('--live');
const output = process.argv.find(x => x.startsWith('--out='))?.slice(6);
const chrome = [process.env.ProgramFiles,process.env['ProgramFiles(x86)']]
  .filter(Boolean).map(p=>path.join(p,'Google','Chrome','Application','chrome.exe')).find(p=>fs.existsSync(p));
assert(chrome,'Chrome for Windows is required');
const profile = fs.mkdtempSync(path.join(os.tmpdir(),'cangeq-site-'));
const server = http.createServer((request,response)=>{
  const href = request.url.split('?')[0];
  if(href==='/cangeq/docs/assets/architecture.png'){
    response.writeHead(200,{'Content-Type':'image/png'});
    return response.end(fs.readFileSync(path.join(root,'docs/assets/architecture.png')));
  }
  const home = href === '/cangeq/';
  response.writeHead(home?200:404,{'Content-Type':'text/html; charset=UTF-8'});
  response.end(fs.readFileSync(path.join(root,home?'index.html':'404.html')));
});
let socket, browser;
let serial = 0;
let checked = 0;
const pending = new Map();
const errors = [];
const requests = new Set();
function call(method,params={}) {
  const id = ++serial;
  return new Promise((resolve,reject)=>{
    const timer = setTimeout(()=>reject(Error('CDP timeout · '+method)),15000);
    pending.set(id,msg=>{
      clearTimeout(timer);
      if (msg.error) reject(Error(JSON.stringify(msg.error))); else resolve(msg.result);
    });
    socket.send(JSON.stringify({id,method,params}));
  });
}
async function evaluate(expression) {
  const value = await call('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
  assert(!value.exceptionDetails, value.exceptionDetails?.exception?.description);
  return value.result.value;
}
async function check(expression,message) {
  assert(await evaluate(expression),message);
  checked++;
}
async function open(url) {
  const result = await call('Page.navigate',{url});
  assert(!result.errorText,result.errorText);
  for (let i=0;i<120;i++) {
    if (await evaluate('document.readyState === "complete" && location.href === '+JSON.stringify(url))) return;
    await sleep(100);
  }
  throw Error('Navigation failed · '+url);
}
async function shot(title) {
  if (!output) return;
  const {data} = await call('Page.captureScreenshot',{format:'png',captureBeyondViewport:false});
  fs.writeFileSync(path.join(output,title+'.png'), Buffer.from(data,'base64'),{flag:'wx'});
}
async function run() {
  if (!live) await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const base = live ? 'https://styayur.github.io/cangeq/' : 'http://127.0.0.1:'+server.address().port+'/cangeq/';
  browser = spawn(chrome, [
    '--headless=new','--disable-background-networking','--disable-extensions','--disable-component-update',
    '--disable-sync','--no-first-run','--no-default-browser-check','--remote-debugging-port=0',
    '--user-data-dir='+profile,'--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1'+
      (live?', EXCLUDE styayur.github.io':''),
    'about:blank'
  ],{stdio:'ignore',windowsHide:true});
  const activePort=path.join(profile,'DevToolsActivePort');
  for (let n=0;n<200 && !fs.existsSync(activePort);n++) await sleep(100);
  const port = Number(fs.readFileSync(activePort,'utf-8').split('\n')[0]);
  let target;
  for (let i=0;i<50 && !target;i++) {
    const pages=await (await fetch('http://127.0.0.1:'+port+'/json/list')).json();
    target=pages.find(p=>p.type==='page');
    if (!target) await sleep(100);
  }
  socket = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve,reject)=>{socket.onopen=resolve;socket.onerror=reject});
  socket.onmessage = event=>{
    const msg=JSON.parse(event.data);
    if (pending.has(msg.id)) { pending.get(msg.id)(msg); pending.delete(msg.id); }
    if (msg.method==='Runtime.exceptionThrown') errors.push(msg.params.exceptionDetails.text);
    if (msg.method==='Runtime.consoleAPICalled' && msg.params.type==='error') errors.push('console.error');
    if (msg.method==='Network.requestWillBeSent') requests.add(msg.params.request.url);
    if (msg.method==='Network.responseReceived' && msg.params.response.status>=400 &&
        !msg.params.response.url.includes('missing-sample')) errors.push(msg.params.response.status);
  };
  for (const event of ['Page','Runtime','Network']) await call(event+'.enable');
  await call('Browser.setDownloadBehavior',{behavior:'allow',downloadPath:profile});
  for (const [width,height,locale] of [[1366,900,'zh-CN'],[390,844,'en'],[320,740,'zh-CN']]) {
    await call('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:width<500});
    await open(base+'?lang='+locale);
    await check('document.documentElement.lang==='+JSON.stringify(locale),'Wrong language');
    await check('document.documentElement.scrollWidth<=innerWidth','Overflow at '+width);
    await check('document.querySelector("link[rel=icon]").href.startsWith("data:image/svg+xml")','No favicon');
    await check('[...document.links].every(a=>a.href.startsWith("https://github.com/styayur/cangeq") || (a.pathname==="/cangeq/" && (!a.hash || document.getElementById(a.hash.slice(1)))))','Broken anchor or external destination');
    await check('document.querySelector("#stable-zip").href.endsWith("/v2.6.0/Whinset-v2.6.0.zip")','Stable mismatch');
    await check('document.querySelector("#genesis-zip").href.endsWith("/v2026.12.0-beta.1/cangeq-v2026.12.0-beta.1-windows.zip")','Genesis mismatch');
    await check('document.querySelector("#beta-zip").href.endsWith("/v2026.12.0-beta.3/cangeq-v2026.12.0-beta.3-windows.zip")','Public beta mismatch');
    await check('document.querySelector("#beta-hash").href.endsWith("/v2026.12.0-beta.3/SHA256SUMS.txt")','Public beta checksum mismatch');
    await check('document.querySelector("#stewardship-zip").href.endsWith("/v2026.12.0-beta.2/cangeq-v2026.12.0-beta.2-windows.zip")','Missing Stewardship archive');
    await check('document.querySelector("#architecture-beta").innerText.includes("A2=BLOCKED")','Missing beta warning');
    await evaluate('document.querySelector("#architecture-beta p[lang="+document.documentElement.lang+"] a[href*=recovery-steps]").click()');
    await check('document.querySelector("#recovery-steps").open','Recovery steps closed');
    await evaluate('document.querySelector("#recovery-steps").open=false;scrollTo(0,0)');
    await check('document.querySelector("#next").offsetHeight>=44','Small action target');
    await check('('+function contrast(){
      const lum=str=>str.match(/\d+/g).slice(0,3).reduce((n,x,i)=>{
        const v=x/255; return n+[.2126,.7152,.0722][i]*(v<=.04045?v/12.92:Math.pow((v+.055)/1.055,2.4));
      },0);
      return [...document.querySelectorAll('p,button,a,small,h1,h2,span,li')].filter(n=>n.offsetHeight).every(n=>{
        const a=lum(getComputedStyle(n).color);
        let parent=n;
        while (parent && getComputedStyle(parent).backgroundColor==='rgba(0, 0, 0, 0)') parent=parent.parentElement;
        const b=parent?lum(getComputedStyle(parent).backgroundColor):1;
        return (Math.max(a,b)+.05)/(Math.min(a,b)+.05)>=4.5;
      });
    }.toString()+')()','Low contrast');
    {
      await check('!!document.querySelector("#architecture")','Missing Architecture section');
      await check('document.querySelector("#architecture img").naturalWidth>800','Missing WPF frame');
      await evaluate('document.querySelector("#app-root").value="Software";document.querySelector("#app-root").dispatchEvent(new Event("input"))');
      await check('document.querySelector("#sample-path").textContent.includes("Software")','Folder change');
      await evaluate('document.querySelector("#sample-change").click()');
      await check('document.querySelector("#sample-path").textContent.includes("Program Files")','Fallback example');
    }
    await check('document.querySelectorAll("#recovery-steps ol[lang="+document.documentElement.lang+"] li").length===4','Recovery checklist incomplete');
    await evaluate('document.querySelector("#guide .copy-command").closest("details").open=true');
    const commands=await evaluate('[...document.querySelectorAll(".copy-command")].filter(b=>b.offsetHeight).map(b=>b.previousElementSibling.textContent)');
    assert.deepEqual(commands,['.\\cangeq.ps1 inspect storage','.\\cangeq-GUI.cmd -Steward','.\\cangeq.ps1 plan -Package Notepad3 -Offline -Json']);
    checked++;
    if(process.env.GITHUB_ACTIONS==='true' && process.env.RUNNER_ENVIRONMENT==='github-hosted') {
      // Exercise the browser's real write operation only on disposable hosted runners.
      await call('Page.bringToFront');
      for (const [index,command] of commands.entries()) {
        const button='[...document.querySelectorAll(".copy-command")].filter(b=>b.offsetHeight)['+index+']';
        await call('Runtime.evaluate',{expression:button+'.click()',userGesture:true});
        for(let i=0;i<100;i++) {
          if(await evaluate(button+'.dataset.state==="copied"')) break;
          await sleep(30);
        }
        await check(button+'.dataset.state==="copied"','Clipboard write failed for '+command);
      }
    }
    await evaluate('document.querySelector("#guide .copy-command").closest("details").open=false');
    await shot('home-'+width);
    await evaluate('document.querySelector("#locale").focus()');
    await call('Input.dispatchKeyEvent',{type:'keyDown',key:' ',code:'Space',windowsVirtualKeyCode:32});
    await call('Input.dispatchKeyEvent',{type:'keyUp',key:' ',code:'Space',windowsVirtualKeyCode:32});
    await check('document.documentElement.lang!=='+JSON.stringify(locale),'Keyboard language switch failed');
    await check('document.documentElement.scrollWidth<=innerWidth','Overflow after language change');
    if (width===390) {
      await call('Emulation.setTouchEmulationEnabled',{enabled:true,maxTouchPoints:1});
      const {x,y}=await evaluate('(()=>{const n=document.querySelectorAll(".tabs button")[1];n.scrollIntoView({block:"center"});const r=n.getBoundingClientRect();return {x:r.x+20,y:r.y+12}})()');
      await call('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x,y}]});
      await call('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]});
      await sleep(200);
      await check('document.querySelector("#example").innerText.includes("src/map.ts")','Touch navigation');
      await shot('mobile-source');
    }
  }
  await evaluate('sample.value="1";sample.dispatchEvent(new Event("change"));next.click()');
  await check('example.innerText.includes("Copy offline")','Offline example');
  await evaluate('next.click()');
  await check('example.innerText.includes("Only copy")','Lost unique deliverable');
  await evaluate('sample.value="2";sample.dispatchEvent(new Event("change"))');
  await check('example.innerText.includes("Exclude")','Completed task exclusion');
  await evaluate('next.click();next.click()');
  const file=path.join(profile,'cangeq-example.json');
  for(let i=0;i<50 && !fs.existsSync(file);i++) await sleep(100);
  const demo=JSON.parse(fs.readFileSync(file));
  assert(demo.sampleOnly && demo.checklist[1][1]==='render-08');
  checked++;
  await open(base+'missing-sample');
  await check('document.querySelector("h1").innerText.includes("404") && document.links[0].pathname==="/cangeq/"','404 navigation');
  assert.deepEqual(errors,[]);
  assert([...requests].every(url=>url.startsWith(base)||url.startsWith('data:')||url.startsWith('blob:')),'Unexpected third party request');
  console.log('PASS',checked,'website checks ·',live?'public Pages':'local /cangeq/','· console errors',errors.length);
}
run().catch(error=>{console.error(error);process.exitCode=1}).finally(async()=>{
  if (socket?.readyState===1) {
    socket.send(JSON.stringify({id:++serial,method:'Browser.close'}));
    socket.close();
  }
  if(browser && browser.exitCode===null) {
    await Promise.race([new Promise(resolve=>browser.once('exit',resolve)),sleep(1500)]);
    if (browser.exitCode===null) browser.kill();
  }
  if(server.listening) server.close();
  const folder=path.resolve(profile);
  if (path.dirname(folder)===path.resolve(os.tmpdir()) && /^cangeq-site-[A-Za-z0-9]{6}$/.test(path.basename(folder))) {
    await fs.promises.rm(folder,{recursive:true,force:false,maxRetries:10,retryDelay:250});
  }
});
