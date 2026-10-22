// Windows child surface for mpv. stdin carries physical client bounds as JSON.
package main

import (
 "bufio"
 "encoding/json"
 "fmt"
 "os"
 "runtime"
 "strconv"
 "syscall"
 "unsafe"
 "time"
)

var user = syscall.NewLazyDLL("user32.dll")
type message struct { Window uintptr; ID uint32; WParam, LParam uintptr; Time uint32; X,Y int32; Private uint32 }
type bounds struct { X,Y,W,H int32; Visible bool }
type point struct { X,Y int32 }
type rect struct { Left,Top,Right,Bottom int32 }
func main() {
 runtime.LockOSThread()
 parent,err:=strconv.ParseUint(os.Args[1],10,64); if err!=nil { panic(err) }
 // Match Electron's per-monitor physical coordinate system.
 user.NewProc("SetThreadDpiAwarenessContext").Call(^uintptr(3))
 class,_:=syscall.UTF16PtrFromString("STATIC")
 title,_:=syscall.UTF16PtrFromString("MediaHAHA Video Surface")
 // SS_NOTIFY makes STATIC return HTCLIENT rather than HTTRANSPARENT.
 // Without it Windows skips this host during real mouse hit testing, even
 // though direct messages to the mpv child appear to work in synthetic tests.
 hwnd,_,err:=user.NewProc("CreateWindowExW").Call(0,uintptr(unsafe.Pointer(class)),uintptr(unsafe.Pointer(title)),0x40000000|0x02000000|0x04000000|0x00000100,0,0,1,1,uintptr(parent),0,0,0)
 if hwnd==0 { panic(err) }
 fmt.Println(hwnd)
 // Volume uses physical mouse input rather than mpv's hover/event state.
 // Start only on our visible video; keep tracking until release, even if
 // the pointer leaves the thin slider. Never capture another app's clicks.
 go func(){
  runtime.LockOSThread()
  user.NewProc("SetThreadDpiAwarenessContext").Call(^uintptr(3))
  wasDown,dragging:=false,false
  last:=-1
  for {time.Sleep(16*time.Millisecond)
   key,_,_:=user.NewProc("GetAsyncKeyState").Call(1);down:=key&0x8000!=0
   child,_,_:=user.NewProc("GetWindow").Call(hwnd,5)
   var cls [32]uint16;user.NewProc("GetClassNameW").Call(child,uintptr(unsafe.Pointer(&cls[0])),32)
   shown,_,_:=user.NewProc("IsWindowVisible").Call(child)
   foreground,_,_:=user.NewProc("GetForegroundWindow").Call()
   root,_,_:=user.NewProc("GetAncestor").Call(foreground,2)
   if child==0||shown==0||root!=uintptr(parent)||syscall.UTF16ToString(cls[:])!="mpv" {dragging=false;wasDown=down;continue}
   var p point;var r rect
   user.NewProc("GetCursorPos").Call(uintptr(unsafe.Pointer(&p)))
   user.NewProc("GetWindowRect").Call(child,uintptr(unsafe.Pointer(&r)))
   width:=float64(r.Right-r.Left);if width<=0 {continue}
   x:=float64(p.X-r.Left)/width*1280
   y:=float64(p.Y-r.Top)/width*1280
   h:=float64(r.Bottom-r.Top)/width*1280
   if down&&!wasDown&&x>=285&&x<=415&&y>=h-84&&y<=h-44 {dragging=true;last=-1}
   if dragging {
    volume:=int((x-290)/120*300);if volume<0 {volume=0};if volume>300 {volume=300}
    if volume!=last {fmt.Printf("{\"volume\":%d}\n",volume);last=volume}
   }
   if !down {dragging=false};wasDown=down
  }
 }()
 // mpv disables its HWND in --wid mode. Enable only our direct mpv child
 // whenever mpv recreates or disables it. Respect native parent modal state.
 go func(){
  for {time.Sleep(100*time.Millisecond)
   child,_,_:=user.NewProc("GetWindow").Call(hwnd,5)
   if child==0 {continue}
   parentEnabled,_,_:=user.NewProc("IsWindowEnabled").Call(uintptr(parent));if parentEnabled==0 {continue}
   var cls [32]uint16;user.NewProc("GetClassNameW").Call(child,uintptr(unsafe.Pointer(&cls[0])),32)
   enabled,_,_:=user.NewProc("IsWindowEnabled").Call(child)
   if syscall.UTF16ToString(cls[:])=="mpv"&&enabled==0 {user.NewProc("EnableWindow").Call(child,1)}
  }
 }()

 go func(){
  scanner:=bufio.NewScanner(os.Stdin)
  for scanner.Scan(){var b bounds;if json.Unmarshal(scanner.Bytes(),&b)!=nil {continue}
   user.NewProc("SetWindowPos").Call(hwnd,0,uintptr(b.X),uintptr(b.Y),uintptr(b.W),uintptr(b.H),0x0010)
   show:=uintptr(0);if b.Visible {show=5};user.NewProc("ShowWindow").Call(hwnd,show)
  }
  user.NewProc("PostMessageW").Call(hwnd,0x0010,0,0)
  os.Exit(0)
 }()
 var msg message
 for {r,_,_:=user.NewProc("GetMessageW").Call(uintptr(unsafe.Pointer(&msg)),0,0,0);if r==0||int32(r)==-1 {break};user.NewProc("TranslateMessage").Call(uintptr(unsafe.Pointer(&msg)));user.NewProc("DispatchMessageW").Call(uintptr(unsafe.Pointer(&msg)))}
}
