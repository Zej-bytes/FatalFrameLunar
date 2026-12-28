pragma SPARK_Mode (Off);

with Interfaces;   use Interfaces;
with Interfaces.C; use Interfaces.C;
with System;       use System;

package Lunar_Win32_FFI is

   --  Win64 LLP64-safe pointer-sized types (never use Interfaces.C.long for handles!)
   type Win_Handle  is new Unsigned_64;
   type Win_HModule is new Unsigned_64;
   type Win_HWND    is new Unsigned_64;
   type Win_DWORD   is new Unsigned_32;
   type Win_BOOL    is new Integer_32;
   type Win_HRESULT is new Integer_32;
   type Win_UINT    is new Unsigned_32;

   Null_Handle : constant Win_Handle  := 0;
   Null_Module : constant Win_HModule := 0;

   PAGE_READWRITE          : constant Win_DWORD := 16#04#;
   PAGE_EXECUTE_READWRITE  : constant Win_DWORD := 16#40#;
   MEM_COMMIT              : constant Win_DWORD := 16#1000#;
   MEM_RESERVE             : constant Win_DWORD := 16#2000#;
   INVALID_FILE_ATTRIBUTES : constant Win_DWORD := 16#FFFF_FFFF#;
   DLL_PROCESS_ATTACH      : constant Win_DWORD := 1;
   DLL_PROCESS_DETACH      : constant Win_DWORD := 0;

   type GUID is record
      Data1 : Unsigned_32;
      Data2 : Unsigned_16;
      Data3 : Unsigned_16;
      Data4 : Interfaces.C.char_array (0 .. 7);
   end record
     with Convention => C;

   type CRITICAL_SECTION_Storage is array (0 .. 5) of Unsigned_64
     with Convention => C;

   --  Core Win32 imports
   function LoadLibraryA (Name : char_array) return Win_HModule
     with Import, Convention => Stdcall, External_Name => "LoadLibraryA";

   function GetModuleHandleA (Name : Address) return Win_HModule
     with Import, Convention => Stdcall, External_Name => "GetModuleHandleA";

   function GetProcAddress
     (HMod : Win_HModule;
      Name : char_array) return Address
     with Import, Convention => Stdcall, External_Name => "GetProcAddress";

   function GetModuleFileNameA
     (HMod : Win_HModule;
      Buf  : Address;
      Size : Win_DWORD) return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetModuleFileNameA";

   function VirtualProtect
     (Addr     : Address;
      Size     : size_t;
      New_Prot : Win_DWORD;
      Old_Prot : access Win_DWORD) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "VirtualProtect";

   function VirtualAlloc
     (Addr      : Address;
      Size      : size_t;
      AllocType : Win_DWORD;
      Protect   : Win_DWORD) return Address
     with Import, Convention => Stdcall, External_Name => "VirtualAlloc";

   function GetCurrentProcess return Win_Handle
     with Import, Convention => Stdcall, External_Name => "GetCurrentProcess";

   function FlushInstructionCache
     (HProc : Win_Handle;
      Base  : Address;
      Size  : size_t) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "FlushInstructionCache";

   function GetFileAttributesA (Path : char_array) return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetFileAttributesA";

   function GetFileAttributesA_Ptr (Path : Address) return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetFileAttributesA";

   procedure OutputDebugStringA (Msg : char_array)
     with Import, Convention => Stdcall, External_Name => "OutputDebugStringA";

   function DisableThreadLibraryCalls (HMod : Win_HModule) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "DisableThreadLibraryCalls";

   procedure InitializeCriticalSection (CS : access CRITICAL_SECTION_Storage)
     with Import, Convention => Stdcall, External_Name => "InitializeCriticalSection";

   procedure EnterCriticalSection (CS : access CRITICAL_SECTION_Storage)
     with Import, Convention => Stdcall, External_Name => "EnterCriticalSection";

   procedure LeaveCriticalSection (CS : access CRITICAL_SECTION_Storage)
     with Import, Convention => Stdcall, External_Name => "LeaveCriticalSection";

   function GetTickCount64 return Unsigned_64
     with Import, Convention => Stdcall, External_Name => "GetTickCount64";

   function QueryPerformanceFrequency (Freq : access Integer_64) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "QueryPerformanceFrequency";

   function QueryPerformanceCounter (Cnt : access Integer_64) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "QueryPerformanceCounter";

   function GetAsyncKeyState (VKey : Integer_32) return Integer_16
     with Import, Convention => Stdcall, External_Name => "GetAsyncKeyState";

   function GetForegroundWindow return Win_HWND
     with Import, Convention => Stdcall, External_Name => "GetForegroundWindow";

   function GetWindowThreadProcessId
     (HWnd : Win_HWND;
      PID  : access Win_DWORD) return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetWindowThreadProcessId";

   function GetCurrentProcessId return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetCurrentProcessId";

   VK_F8  : constant Integer_32 := 16#77#;
   VK_F9  : constant Integer_32 := 16#78#;
   VK_F10 : constant Integer_32 := 16#79#;
   VK_F11 : constant Integer_32 := 16#7A#;

   --  CreateFileA / CreateFileW / GetFileAttributesW / PathFileExistsW signatures
   type CreateFileA_Fn is access function
     (File_Name  : Address;
      Access_Flg : Win_DWORD;
      Share_Mode : Win_DWORD;
      Sec_Attrs  : Address;
      Disp       : Win_DWORD;
      Flags      : Win_DWORD;
      Template   : Win_Handle) return Win_Handle
     with Convention => Stdcall;

   type CreateFileW_Fn is access function
     (File_Name  : Address;
      Access_Flg : Win_DWORD;
      Share_Mode : Win_DWORD;
      Sec_Attrs  : Address;
      Disp       : Win_DWORD;
      Flags      : Win_DWORD;
      Template   : Win_Handle) return Win_Handle
     with Convention => Stdcall;

   type GetFileAttributesW_Fn is access function
     (File_Name : Address) return Win_DWORD
     with Convention => Stdcall;

   type PathFileExistsW_Fn is access function
     (File_Name : Address) return Win_BOOL
     with Convention => Stdcall;

   function GetFileAttributesW_Sys (Path : wchar_array) return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetFileAttributesW";

   --  Virtual-Append .ktsl2stbin file I/O hook types & direct Win32 syscalls
   INVALID_HANDLE_VALUE : constant Win_Handle := 16#FFFF_FFFF_FFFF_FFFF#;
   GENERIC_READ         : constant Win_DWORD  := 16#8000_0000#;
   FILE_SHARE_READ      : constant Win_DWORD  := 16#0000_0001#;
   OPEN_EXISTING        : constant Win_DWORD  := 3;
   FILE_BEGIN           : constant Win_DWORD  := 0;
   FILE_CURRENT         : constant Win_DWORD  := 1;
   FILE_END             : constant Win_DWORD  := 2;

   type GetFileSizeEx_Fn is access function
     (HFile    : Win_Handle;
      FileSize : access Integer_64) return Win_BOOL
     with Convention => Stdcall;

   type SetFilePointerEx_Fn is access function
     (HFile      : Win_Handle;
      DistToMove : Integer_64;
      NewFilePtr : access Integer_64;
      MoveMethod : Win_DWORD) return Win_BOOL
     with Convention => Stdcall;

   type ReadFile_Fn is access function
     (HFile       : Win_Handle;
      Buffer      : Address;
      BytesToRead : Win_DWORD;
      BytesRead   : access Win_DWORD;
      Overlapped  : Address) return Win_BOOL
     with Convention => Stdcall;

   type CloseHandle_Fn is access function
     (HObject : Win_Handle) return Win_BOOL
     with Convention => Stdcall;

   function CreateFileW_Sys
     (File_Name  : wchar_array;
      Access_Flg : Win_DWORD;
      Share_Mode : Win_DWORD;
      Sec_Attrs  : Address;
      Disp       : Win_DWORD;
      Flags      : Win_DWORD;
      Template   : Win_Handle) return Win_Handle
     with Import, Convention => Stdcall, External_Name => "CreateFileW";

   function GetFileSizeEx_Sys
     (HFile    : Win_Handle;
      FileSize : access Integer_64) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "GetFileSizeEx";

   function SetFilePointerEx_Sys
     (HFile      : Win_Handle;
      DistToMove : Integer_64;
      NewFilePtr : access Integer_64;
      MoveMethod : Win_DWORD) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "SetFilePointerEx";

   function ReadFile_Sys
     (HFile       : Win_Handle;
      Buffer      : Address;
      BytesToRead : Win_DWORD;
      BytesRead   : access Win_DWORD;
      Overlapped  : Address) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "ReadFile";

   function CloseHandle_Sys (HObject : Win_Handle) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "CloseHandle";

   FILE_MAP_ALL_ACCESS : constant Win_DWORD := 16#000F_001F#;

   function CreateFileMappingW_Sys
     (HFile       : Win_Handle;
      Sec_Attrs   : Address;
      Protect     : Win_DWORD;
      Max_Size_Hi : Win_DWORD;
      Max_Size_Lo : Win_DWORD;
      Name        : wchar_array) return Win_Handle
     with Import, Convention => Stdcall, External_Name => "CreateFileMappingW";

   function MapViewOfFile_Sys
     (HMap        : Win_Handle;
      Access_Flg  : Win_DWORD;
      Offset_Hi   : Win_DWORD;
      Offset_Lo   : Win_DWORD;
      Num_Bytes   : size_t) return Address
     with Import, Convention => Stdcall, External_Name => "MapViewOfFile";

   function UnmapViewOfFile_Sys (Base : Address) return Win_BOOL
     with Import, Convention => Stdcall, External_Name => "UnmapViewOfFile";

   --  PE64 IAT hooking (zero disassembly, zero SteamStub conflict)
   function Hook_IAT_By_Name
     (Target_DLL  : String;
      Func_Name   : String;
      Replacement : Address;
      Original    : out Address) return Boolean;

   function Hook_IAT_By_Ordinal
     (Target_DLL  : String;
      Ordinal     : Unsigned_16;
      Replacement : Address;
      Original    : out Address) return Boolean;

   --  COM vtable slot patching helper
   function Hook_VTable_Slot
     (COM_Object  : Address;
      Slot_Index  : Natural;
      Replacement : Address;
      Original    : out Address) return Boolean;

   --  Helper to read NUL-terminated C or UTF-16LE strings safely into Ada String
   function Peek_C_String (Ptr : Address; Max_Len : Positive := 260) return String;
   function Peek_Wide_String (Ptr : Address; Max_Len : Positive := 260) return String;
   function To_Wide_C (S : String) return wchar_array;

end Lunar_Win32_FFI;
