param([long]$ParentHandle,[long]$KeyWindow=0,[int]$KeyCode=27,[switch]$Click)
Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class WindowTree {
 public delegate bool Callback(IntPtr h, IntPtr p);
 [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left,Top,Right,Bottom; }
 [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h,Callback c,IntPtr p);
 [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h,uint flags);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint id);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out Rect r);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
 public static List<object> Read(long parent) {
 SetThreadDpiAwarenessContext(new IntPtr(-4));
 var result=new List<object>();
 EnumChildWindows(new IntPtr(parent),(h,p)=>{uint id;GetWindowThreadProcessId(h,out id);Rect r;GetWindowRect(h,out r);result.Add(new {Handle=h.ToInt64(),Root=GetAncestor(h,2).ToInt64(),Pid=id,Bounds=r,Visible=IsWindowVisible(h)});return true;},IntPtr.Zero);
 return result;
 }
}
'@
if ($KeyWindow -ne 0) {
 if ($Click) {
 [void][WindowTree]::PostMessage([IntPtr]$KeyWindow,0x200,[IntPtr]0,[IntPtr](150*65536+150))
 [void][WindowTree]::PostMessage([IntPtr]$KeyWindow,0x201,[IntPtr]1,[IntPtr](150*65536+150))
 [void][WindowTree]::PostMessage([IntPtr]$KeyWindow,0x202,[IntPtr]0,[IntPtr](150*65536+150))
 } else {
 [void][WindowTree]::PostMessage([IntPtr]$KeyWindow,0x100,[IntPtr]$KeyCode,[IntPtr]1)
 [void][WindowTree]::PostMessage([IntPtr]$KeyWindow,0x101,[IntPtr]$KeyCode,[IntPtr]1)
 }
} else { [WindowTree]::Read($ParentHandle) | ConvertTo-Json -Depth 4 -Compress }
