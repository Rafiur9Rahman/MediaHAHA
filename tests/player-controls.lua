local real=require 'mp'
local props={pause=false,['time-pos']=20,duration=100,['media-title']='A beautifully long movie title',mute=false}
local events,keys,messages,timers,observers={},{},{},{},{}
local x,y=0,0
local commands={}
local overlay={update=function() end,remove=function(self) self.data='' end}
package.loaded.mp={
 create_osd_overlay=function() return overlay end,
 get_osd_size=function() return 1280,720 end,
 get_mouse_pos=function() return x,y end,
 get_property=function(k,d) return props[k] or d end,
 get_property_bool=function(k,d) if props[k]==nil then return d end return props[k] end,
 get_property_number=function(k,d) return props[k] or d end,
 commandv=function(...) commands[#commands+1]={...} end,
 register_event=function(k,f) events[k]=f end,
 register_script_message=function(k,f) messages[k]=f end,
 observe_property=function(k,_,f) observers[k]=f end,
 add_periodic_timer=function(_,f) timers.tick=f end,
 add_timeout=function(_,f) timers.hide=f;return {kill=function() end} end,
 add_forced_key_binding=function(k,_,f) keys[k]=f end
}
local ok,err=pcall(function()
 dofile('runtime/embedded-controls.lua')
 assert(overlay.data:find('Setting the scene',1,true),'Startup loading missing')
 timers.hide();assert(overlay.data:find('Setting the scene',1,true),'Loading hides during startup')
 events['playback-restart']();assert(not overlay.data:find('Setting the scene',1,true),'Loading did not clear')
 local function click(a,b,expected)
  x,y=a,b;keys.MBTN_LEFT();local c=commands[#commands];assert(table.concat(c,'|')==expected,table.concat(c,'|'))
 end
 click(76,656,'cycle|pause')
 click(137,656,'seek|-10')
 click(189,656,'seek|10')
 click(249,656,'cycle|mute')
 click(350,656,'set_property|volume|150')
 x,y=330,656;keys.MBTN_LEFT({event='down'});x=410;observers['mouse-pos']('mouse-pos',{hover=true});assert(table.concat(commands[#commands],'|')=='set_property|volume|300','Volume did not follow drag')
 x=290;observers['mouse-pos']('mouse-pos',{hover=true});assert(table.concat(commands[#commands],'|')=='set_property|volume|0','Volume did not drag down');keys.MBTN_LEFT({event='up'})
 local count=#commands;x=400;observers['mouse-pos']('mouse-pos',{hover=true});assert(#commands==count,'Volume changed after mouse release')
 click(951,656,'script-message|app-episodes')
 click(1013,656,'script-message|app-tracks')
 click(1205,656,'script-message|app-fullscreen')
 click(1180,49,'script-message|app-source')
 click(130,49,'script-message|app-close')
 click(640,612,'seek|50|absolute')
 props['paused-for-cache']=true;timers.tick();timers.hide()
 assert(overlay.data:find('A moment to buffer',1,true),'Buffering indicator disappeared')
 props['paused-for-cache']=false;events['playback-restart']();timers.hide();assert(overlay.data=='','Controls failed to hide')
 keys.mouse_move();assert(overlay.data~='','Mouse movement did not restore hidden controls');timers.hide();x,y=350,656;keys.MBTN_LEFT({event='down'});assert(table.concat(commands[#commands],'|')=='set_property|volume|150','Hidden slider first click missed');keys.MBTN_LEFT({event='up'});
 messages['embedded-fullscreen']('yes');assert(overlay.data:find('EXIT',1,true),'Fullscreen state label')
end)
local f=io.open('artifacts/player-controls-check.txt','w');f:write(ok and 'PASS: startup, buffering, auto-hide, fullscreen and all control hit targets' or tostring(err));f:close()
real.commandv('quit',ok and '0' or '1')

