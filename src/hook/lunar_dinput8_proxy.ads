pragma SPARK_Mode (Off);

with System;          use System;
with Lunar_Win32_FFI; use Lunar_Win32_FFI;

package Lunar_DInput8_Proxy is

   --  Win32 DLL entry point (keeps Loader Lock strictly free of Ada elaboration/I/O)
   function DllMain
     (HInst    : Win_HModule;
      Reason   : Win_DWORD;
      Reserved : Address) return Win_BOOL
     with Export, Convention => Stdcall, External_Name => "DllMain";

   --  Single exported function imported by FATAL_FRAME_MOL.exe from DINPUT8.dll
   function DirectInput8Create
     (HInst   : Win_HModule;
      Version : Win_DWORD;
      RIID    : Address;
      OutDI   : Address;
      Outer   : Address) return Win_HRESULT
     with Export, Convention => Stdcall, External_Name => "DirectInput8Create";

end Lunar_DInput8_Proxy;
