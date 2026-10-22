package main

import (
 "os"
 "os/exec"
 "path/filepath"
 "syscall"
 "unsafe"
)

func main() {
 self,err:=os.Executable()
 if err!=nil {return}
 root:=filepath.Dir(self)
 target:=filepath.Join(root,"release","MediaHAHA-win32-x64","MediaHAHA.exe")
 command:=exec.Command(target,os.Args[1:]...)
 command.Dir=root
 if err=command.Start();err!=nil {
  title,_:=syscall.UTF16PtrFromString("MediaHAHA")
  message,_:=syscall.UTF16PtrFromString("Could not open MediaHAHA. Keep this launcher in the MediaHAHA folder alongside the release folder.\n\n"+err.Error())
  syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0,uintptr(unsafe.Pointer(message)),uintptr(unsafe.Pointer(title)),0x10)
 }
}
