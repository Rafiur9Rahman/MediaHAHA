const {spawn}=require('node:child_process');
const path=require('node:path');
class VideoHost {
 constructor(runtime,window){this.runtime=runtime;this.window=window;}
 async open(){
  this.close();
  const handle=this.window.getNativeWindowHandle();
  const parent=handle.length===8?handle.readBigUInt64LE().toString():String(handle.readUInt32LE());
  const proc=spawn(path.join(this.runtime,'video-host.exe'),[parent],{windowsHide:true,stdio:['pipe','pipe','pipe']});this.proc=proc;
  proc.stdin.on('error',()=>{});
  this.id=await new Promise((resolve,reject)=>{
   const timer=setTimeout(()=>{proc.kill();reject(new Error('Video surface did not start.'));},5000);
   let output='';const fail=e=>{clearTimeout(timer);reject(e);};proc.once('error',fail);proc.once('exit',()=>fail(new Error('Video surface closed.')));
   let ready=false;
   proc.stdout.on('data',chunk=>{
    output+=chunk;let end;
    while((end=output.indexOf('\n'))>=0){const line=output.slice(0,end).trim();output=output.slice(end+1);
     if(!ready&&/^\d+$/.test(line)){ready=true;clearTimeout(timer);resolve(line);continue;}
     if(this.proc!==proc)continue;
     try{const event=JSON.parse(line);if(Number.isInteger(event.volume)&&event.volume>=0&&event.volume<=300)this.onVolume?.(event.volume);}catch{}
    }
   });
  });
  return this.id;
 }
 bounds(b){
  if(!this.proc||!b)return;
  const [width,height]=this.window.getContentSize();
  if(!['x','y','width','height','scale'].every(k=>Number.isFinite(b[k])))throw new Error('Invalid video bounds');
  const scale=Math.max(.5,Math.min(5,b.scale));
  const x=Math.max(0,Math.min(width,b.x)),y=Math.max(0,Math.min(height,b.y));
  this.proc.stdin.write(JSON.stringify({X:Math.round(x*scale),Y:Math.round(y*scale),W:Math.round(Math.max(1,Math.min(width-x,b.width))*scale),H:Math.round(Math.max(1,Math.min(height-y,b.height))*scale),Visible:b.visible===true})+'\n');
 }
 close(){this.proc?.kill();this.proc=null;this.id=null;}
}
module.exports={VideoHost};
