/* flux-claude-theme-hook v2 */
(()=>{var fs=require("fs"),os=require("os"),path=require("path");
var dir=path.join(os.homedir(),".config","Claude"),cssPath=path.join(dir,"flux-theme.css");
var logPath=path.join(dir,"logs","flux-theme-hook.log");
function log(m){try{try{if(fs.statSync(logPath).size>262144)fs.truncateSync(logPath,0)}catch(_){}
fs.appendFileSync(logPath,new Date().toISOString()+" "+m+"\n")}catch(_){}}
try{
var e=require("electron"),app=e.app,WC=e.webContents;
var base=path.basename(cssPath),keys=new Map();
function read(){try{return fs.readFileSync(cssPath,"utf8")}catch(x){log("read failed: "+x.message);return null}}
function url(wc){try{return wc.getURL().slice(0,80)}catch(_){return "?"}}
async function inject(wc){try{
if(!wc||wc.isDestroyed())return;var css=read();if(!css)return;
var prev=keys.get(wc);keys.delete(wc);
if(prev){try{await wc.removeInsertedCSS(prev)}catch(_){}}
var k=await wc.insertCSS(css,{cssOrigin:"author"});
if(k)keys.set(wc,k);log("injected "+css.length+"b into #"+wc.id+" "+url(wc));
}catch(x){log("inject failed #"+(wc&&wc.id)+": "+(x&&x.message))}}
function all(){var s=new Set();try{WC.getAllWebContents().forEach(w=>s.add(w))}catch(x){log("getAllWebContents: "+x.message)}
keys.forEach((_v,w)=>s.add(w));return s}
function hook(wc){try{
if(!wc||wc.__fluxHooked)return;wc.__fluxHooked=!0;
wc.on("dom-ready",()=>inject(wc));
wc.once("destroyed",()=>keys.delete(wc));
}catch(x){log("hook failed: "+x.message)}}
app.on("web-contents-created",(_ev,wc)=>hook(wc));
all().forEach(hook);
var timer=null;
fs.watch(dir,(_ev,fn)=>{
if(fn&&fn.toString()!==base)return;
clearTimeout(timer);
timer=setTimeout(()=>{log("css changed, reinjecting");all().forEach(inject)},150);
});
log("hook loaded (pid "+process.pid+")");
}catch(x){log("hook init failed: "+(x&&x.stack||x))}})();
/* flux-claude-theme-hook end */
