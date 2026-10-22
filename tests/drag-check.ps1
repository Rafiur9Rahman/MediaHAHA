param([long]$ParentHandle,[switch]$Volume,[switch]$RecoverInput,[int]$ClickVolume=-1)
Add-Type @'
using System;using System.Text;using System.Runtime.InteropServices;
public class DragCheck {
 [DllImport("user32.dll")] public static extern bool EnableWindow(IntPtr h,bool enabled);
 [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
 public delegate bool Callback(IntPtr h,IntPtr p);
 [StructLayout(LayoutKind.Sequential)] public struct Rect {public int Left,Top,Right,Bottom;}
 [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h,Callback c,IntPtr p);
 [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h,StringBuilder b,int n);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out Rect r);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint flags,uint x,uint y,uint data,UIntPtr extra);
 [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
 public static IntPtr Find(long parent){IntPtr found=IntPtr.Zero;EnumChildWindows(new IntPtr(parent),(h,p)=>{var b=new StringBuilder(128);GetClassName(h,b,128);if(b.ToString()=="mpv")found=h;return true;},IntPtr.Zero);return found;}
}
'@
[void][DragCheck]::SetThreadDpiAwarenessContext([IntPtr](-4))
$target=[DragCheck]::Find($ParentHandle)
if($target -eq [IntPtr]::Zero){throw 'mpv window missing'}
if($RecoverInput){[void][DragCheck]::EnableWindow($target,$false);Start-Sleep -Milliseconds 500;if(-not [DragCheck]::IsWindowEnabled($target)){throw 'Embedded player input stayed disabled'}}
$before=New-Object DragCheck+Rect
[void][DragCheck]::GetWindowRect($target,[ref]$before)
$x=[int](($before.Left+$before.Right)/2);$y=[int](($before.Top+$before.Bottom)/2)
if($Volume){$scale=($before.Right-$before.Left)/1280;$x=[int]($before.Left+300*$scale);$y=[int]($before.Bottom-64*$scale)}
if($ClickVolume -ge 0){$scale=($before.Right-$before.Left)/1280;$x=[int]($before.Left+(290+$ClickVolume/300*120)*$scale);$y=[int]($before.Bottom-64*$scale)}
[void][DragCheck]::SetCursorPos($x,$y)
[DragCheck]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
try {if($ClickVolume -ge 0){Start-Sleep -Milliseconds 150}else{for($i=1;$i -le 15;$i++){if($Volume){[void][DragCheck]::SetCursorPos([int]($x+$i*110*$scale/15),$y)}else{[void][DragCheck]::SetCursorPos(($x+$i*6),($y+$i*3))};Start-Sleep -Milliseconds 20}}} finally {[DragCheck]::mouse_event(4,0,0,0,[UIntPtr]::Zero)}
Start-Sleep -Milliseconds 250
$after=New-Object DragCheck+Rect
[void][DragCheck]::GetWindowRect($target,[ref]$after)
@{Before=$before;After=$after} | ConvertTo-Json -Compress
