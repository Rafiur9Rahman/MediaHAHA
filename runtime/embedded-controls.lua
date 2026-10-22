local mp = require 'mp'
local overlay = mp.create_osd_overlay('ass-events')
local full, visible, starting = false, true, true
local phase, hide, targets = 0, nil, {}
local dragging=nil
local nativeVolume=false
local function dragTo(x)
 if dragging=="volume" and nativeVolume then return end
 if dragging=="volume" then mp.commandv("set_property","volume",math.floor(math.max(0,math.min(300,(x-290)/120*300))))
 elseif dragging=="seek" then mp.commandv("seek",math.max(0,math.min(1,(x-52)/1176))*mp.get_property_number("duration",0),"absolute") end
end
local accent, ink, muted = '6BF3BC', '18150F', 'B7B1A7'
local function dimensions()
 local w,h=mp.get_osd_size();if w<=0 then return 1280,720 end
 return 1280,h/w*1280
end
local function safe(s) return tostring(s or ''):gsub('[{}\\]',''):gsub('[\r\n]',' ') end
local function short(s,n)
 local chars={};for c in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do chars[#chars+1]=c end
 if #chars<=n then return s end
 return table.concat(chars,'',1,n-1)..'…'
end
local function shape(x,y,path,color,alpha)
 return string.format('{\\an7\\pos(%g,%g)\\bord0\\shad0\\1c&H%s&\\1a&H%s&\\p1}%s{\\p0}\n',x,y,color or 'FFFFFF',alpha or '00',path)
end
local function box(x,y,w,h,r,color,alpha)
 r=math.min(r,w/2,h/2);local k=r*.5523
 return shape(x,y,string.format('m %g 0 l %g 0 b %g 0 %g %g %g %g l %g %g b %g %g %g %g %g %g l %g %g b %g %g 0 %g 0 %g l 0 %g b 0 %g %g 0 %g 0',r,w-r,w-r+k,w,r-k,w,r,w,h-r,w,h-r+k,w-r+k,h,w-r,h,r,h,r-k,h,h-r+k,h-r,r,r-k,r-k,r),color,alpha)
end
local function text(x,y,s,size,align,color,bold)
 return string.format('{\\an%d\\pos(%g,%g)\\fnSegoe UI\\fs%d\\b%d\\bord0\\shad0\\1c&H%s&}%s\n',align or 7,x,y,size or 16,bold and 1 or 0,color or 'FFFFFF',safe(s))
end
local icons={
 play='m 8 4 l 23 14 8 24',pause='m 7 5 l 12 5 12 23 7 23 m 17 5 l 22 5 22 23 17 23',
 back='m 17 4 l 7 14 17 24 19 22 11 14 19 6',
 full='m 3 3 l 11 3 11 6 6 6 6 11 3 11 m 17 3 l 25 3 25 11 22 11 22 6 17 6 m 3 17 l 6 17 6 22 11 22 11 25 3 25 m 22 17 l 25 17 25 25 17 25 17 22 22 22',
 volume='m 3 10 l 8 10 15 4 15 24 8 18 3 18 m 19 7 l 22 5 b 29 12 29 16 22 23 l 19 21 b 24 16 24 12 19 7',
 mute='m 3 10 l 8 10 15 4 15 24 8 18 3 18 m 19 9 l 21 7 25 11 29 7 31 9 27 13 31 17 29 19 25 15 21 19 19 17 23 13',
 tracks='m 3 5 l 25 5 25 23 3 23 m 6 8 l 6 20 22 20 22 8 m 8 15 l 13 15 13 18 8 18 m 15 15 l 20 15 20 18 15 18',
 episodes='m 3 4 l 25 4 25 7 3 7 m 3 12 l 25 12 25 15 3 15 m 3 20 l 18 20 18 23 3 23'
}
local function mouse()
 local x,y=mp.get_mouse_pos();local w=mp.get_osd_size();if w<=0 then return -1,-1 end
 return x/w*1280,y/w*1280
end
local function busy() return starting or mp.get_property_bool('paused-for-cache',false) or mp.get_property_bool('seeking',false) end
local function draw()
 if not visible and not busy() then targets={};overlay:remove();return end
 local w,h=dimensions();overlay.res_x=w;overlay.res_y=h;targets={}
 local out={};local function add(s) out[#out+1]=s end
 local mx,my=mouse();local tooltip
 local function button(id,x,y,bw,bh,label,icon,primary)
  local hover=mx>=x and mx<=x+bw and my>=y and my<=y+bh
  targets[#targets+1]={id=id,x=x,y=y,w=bw,h=bh}
  add(box(x,y,bw,bh,primary and bh/2 or 12,primary and accent or (hover and '51453A' or '29221B'),primary and '00' or (hover and '15' or '45')))
  if icon then add(shape(x+(bw-28)/2,y+(bh-28)/2,icons[icon],primary and ink or 'FFFFFF')) else add(text(x+bw/2,y+bh/2,label,15,5,nil,true)) end
  if hover then tooltip={x=x+bw/2,y=y-14,label=label} end
 end
 -- Soft edge scrims leave the middle of the picture completely clear.
 for i=0,119 do
  add(box(0,i,w,1.1,0,'100B07',string.format('%02X',math.floor(60+i*195/119))))
  add(box(0,h-(i+1)*2.3,w,2.4,0,'100B07',string.format('%02X',math.floor(25+i*230/119))))
 end
 button('close',32,26,46,46,'Back to browsing','back')
 targets[#targets+1]={id='close',x=78,y=26,w=170,h=46}
 add(text(94,39,'BACK TO BROWSING',12,7,'DED8CE',true))
 add(text(w/2,46,'M E D I A H A H A',13,5,accent,true))
 button('source',w-164,26,132,46,'Sources  ›')
 local t=mp.get_property_number('time-pos',0);local d=mp.get_property_number('duration',0);local paused=mp.get_property_bool('pause',false)
 add(text(48,h-230,paused and 'P A U S E D' or 'N O W   P L A Y I N G',11,7,accent,true))
 add(text(48,h-208,short(mp.get_property('media-title','MediaHAHA'),62),34,7,nil,true))
 local meta=mp.get_property('video-params/h');local codec=mp.get_property('video-codec','')
 local detail=meta and (meta..'p  ·  '..(codec:find('hevc') and 'HEVC' or codec:find('h264') and 'H.264' or 'VIDEO')) or 'YOUR PERSONAL CINEMA'
 add(text(49,h-162,detail,12,7,muted))
 -- One rounded floating dock, with matching hit targets for every button.
 add(box(32,h-130,w-64,104,24,'72665A','B0'))
 add(box(33,h-129,w-66,102,23,'17120E','50'))
 local progress=d>0 and math.max(0,math.min(1,t/d)) or 0
 add(box(52,h-110,w-104,4,2,'786F65','30'));add(box(52,h-110,math.max(4,(w-104)*progress),4,2,accent))
 add(box(47+(w-104)*progress,h-113,10,10,5,'FFFFFF'))
 targets[#targets+1]={id='seek',x=48,y=h-120,w=w-96,h=24}
 button('pause',52,h-88,48,48,paused and 'Play · Space' or 'Pause · Space',paused and 'play' or 'pause',true)
 button('rewind',114,h-84,46,40,'−10s');button('forward',166,h-84,46,40,'+10s')
 button('mute',226,h-84,46,40,mp.get_property_bool('mute') and 'Unmute' or 'Mute',mp.get_property_bool('mute') and 'mute' or 'volume')
 local vol=mp.get_property_number('volume',100)
 add(box(290,h-66,120,4,2,'786F65','30'));add(box(290,h-66,math.max(4,120*vol/300),4,2,vol>100 and accent or 'FFFFFF'))
 add(box(286+120*vol/300,h-68,8,8,4,'FFFFFF'))
 targets[#targets+1]={id='volume',x=285,y=h-84,w=130,h=40}
 add(text(425,h-64,string.format('%d%%',vol),12,4,vol>100 and accent or muted,true))
 local function stamp(s) return string.format('%02d:%02d',math.floor(s/60),math.floor(s%60)) end
 add(text(510,h-64,stamp(t),16,4,nil,true));add(text(580,h-64,'/  '..stamp(d),14,4,muted))
 button('episodes',w-352,h-84,46,40,'Episodes','episodes')
 button('tracks',w-290,h-84,46,40,'Sound boost & subtitles','tracks')
 add(text(w-225,h-64,full and 'EXIT' or 'FULLSCREEN',10,4,muted,true))
 button('fullscreen',w-98,h-84,46,40,full and 'Exit fullscreen · F11' or 'Fullscreen · F11','full')
 targets[#targets+1]={id='fullscreen',x=w-235,y=h-84,w=137,h=40}
 if tooltip then add(box(tooltip.x-95,tooltip.y-25,190,30,8,'241C15','00'));add(text(tooltip.x,tooltip.y-10,tooltip.label,12,5)) end
 if busy() then
  add(box(w/2-208,h/2-87,416,160,24,'221A13','08'))
  for i=0,11 do local a=i/12*math.pi*2;add(box(w/2+22*math.cos(a)-3,h/2-39+22*math.sin(a)-3,6,6,3,accent,string.format('%02X',((i-phase)%12)*18))) end
  add(text(w/2,h/2+9,starting and 'Setting the scene…' or 'A moment to buffer…',23,5,nil,true))
  add(text(w/2,h/2+43,'Your video will continue when it is ready',13,5,muted))
 end
 overlay.data=table.concat(out);overlay:update()
end
local function reveal()
 visible=true;draw();if hide then hide:kill() end
 hide=mp.add_timeout(3,function() if not dragging then visible=false end;draw() end)
end
local function action(name) mp.commandv('script-message','app-'..name) end
mp.register_script_message('embedded-show-controls',reveal)
mp.register_script_message('embedded-native-volume',function(v) nativeVolume=v=='yes' end)
mp.register_script_message('embedded-fullscreen',function(v) full=v=='yes';reveal() end)
local function pointerMove()
 if dragging then local x=mouse();dragTo(x) end
 reveal()
end
mp.add_forced_key_binding('mouse_move','embedded-move',pointerMove)
mp.observe_property('mouse-pos','native',function(_,v) if v and v.hover then pointerMove() end end)
mp.register_event('start-file',function() starting=true;draw() end)
mp.register_event('playback-restart',function() starting=false;reveal() end)
mp.add_periodic_timer(.1,function() phase=(phase+1)%12;if busy() then draw() end end)
for _,p in ipairs({'time-pos','pause','osd-dimensions','paused-for-cache','seeking','mute','volume','video-params'}) do mp.observe_property(p,'native',draw) end
mp.add_forced_key_binding('MBTN_LEFT','embedded-click',function(event)
 local kind=event and event.event or 'press'
 if kind=='up' then if dragging then local x=mouse();dragTo(x);dragging=nil;reveal() end;return end
 if kind~='down' and kind~='press' then return end
 if not visible then reveal() end
 local x,y=mouse();local selected
 for _,b in ipairs(targets) do if x>=b.x and x<=b.x+b.w and y>=b.y and y<=b.y+b.h then selected=b.id;break end end
 if selected=='volume' and nativeVolume then reveal();return end
 if kind=='down' and (selected=='volume' or selected=='seek') then dragging=selected;dragTo(x);reveal();return end
 if selected=='seek' then mp.commandv('seek',math.max(0,math.min(1,(x-52)/1176))*mp.get_property_number('duration',0),'absolute')
 elseif selected=='rewind' then mp.commandv('seek',-10)
 elseif selected=='forward' then mp.commandv('seek',10)
 elseif selected=='mute' then mp.commandv('cycle','mute')
 elseif selected=='volume' then mp.commandv('set_property','volume',math.floor(math.max(0,math.min(300,(x-290)/120*300))))
 elseif selected and selected~='pause' then action(selected)
 else mp.commandv('cycle','pause') end
 reveal()
end,{complex=true})
mp.add_forced_key_binding('MBTN_LEFT_DBL','embedded-double',function() action('fullscreen') end)
reveal()

