pragma SPARK_Mode (Off);

with Interfaces;   use Interfaces;
with Interfaces.C; use Interfaces.C;
with System;       use System;

package Lunar_Win32_GUI is

   --  Win64 LLP64-safe Win32 GUI types (all pointer/param widths = 64-bit)
   type HWND    is new Unsigned_64;
   type HINST   is new Unsigned_64;
   type HMENU   is new Unsigned_64;
   type HFONT   is new Unsigned_64;
   type HBRUSH  is new Unsigned_64;
   type HICON   is new Unsigned_64;
   type HCURSOR is new Unsigned_64;
   type WPARAM  is new Unsigned_64;
   type LPARAM  is new Integer_64;
   type LRESULT is new Integer_64;
   type DWORD   is new Unsigned_32;
   type UINT    is new Unsigned_32;
   type ATOM    is new Unsigned_16;
   type BOOL    is new Integer_32;

   Null_HWND : constant HWND := 0;

   --  Window styles
   WS_OVERLAPPEDWINDOW : constant DWORD := 16#00CF_0000#;
   WS_SYSMENU          : constant DWORD := 16#0008_0000#;
   WS_MINIMIZEBOX      : constant DWORD := 16#0002_0000#;
   WS_CAPTION          : constant DWORD := 16#00C0_0000#;
   WS_CHILD            : constant DWORD := 16#4000_0000#;
   WS_VISIBLE          : constant DWORD := 16#1000_0000#;
   WS_TABSTOP          : constant DWORD := 16#0001_0000#;
   WS_BORDER           : constant DWORD := 16#0080_0000#;
   WS_VSCROLL          : constant DWORD := 16#0020_0000#;
   WS_CLIPSIBLINGS     : constant DWORD := 16#0400_0000#;
   WS_CLIPCHILDREN     : constant DWORD := 16#0200_0000#;
   WS_EX_CLIENTEDGE    : constant DWORD := 16#0000_0200#;

   BS_PUSHBUTTON       : constant DWORD := 16#0000_0000#;
   BS_AUTOCHECKBOX     : constant DWORD := 16#0000_0003#;
   BS_GROUPBOX         : constant DWORD := 16#0000_0007#;
   CBS_DROPDOWNLIST    : constant DWORD := 16#0000_0003#;
   LBS_NOTIFY          : constant DWORD := 16#0000_0001#;
   LBS_MULTIPLESEL     : constant DWORD := 16#0000_0008#;
   LBS_NOINTEGRALHEIGHT : constant DWORD := 16#0000_0100#;
   ES_AUTOHSCROLL      : constant DWORD := 16#0000_0080#;
   ES_NUMBER           : constant DWORD := 16#0000_2000#;

   --  Messages
   WM_DESTROY          : constant UINT := 16#0002#;
   WM_CLOSE            : constant UINT := 16#0010#;
   WM_SETFONT          : constant UINT := 16#0030#;
   WM_NOTIFY           : constant UINT := 16#004E#;
   WM_COMMAND          : constant UINT := 16#0111#;
   WM_TIMER            : constant UINT := 16#0113#;
   BM_GETCHECK         : constant UINT := 16#00F0#;
   BM_SETCHECK         : constant UINT := 16#00F1#;
   BST_UNCHECKED       : constant WPARAM := 0;
   BST_CHECKED         : constant WPARAM := 1;
   CB_ADDSTRING        : constant UINT := 16#0143#;
   CB_GETCURSEL        : constant UINT := 16#0147#;
   CB_RESETCONTENT     : constant UINT := 16#014B#;
   CB_SETCURSEL        : constant UINT := 16#014E#;
   CBN_SELCHANGE       : constant Natural := 1;
   LB_ADDSTRING        : constant UINT := 16#0180#;
   LB_RESETCONTENT     : constant UINT := 16#0184#;
   LB_SETSEL           : constant UINT := 16#0185#;
   LB_SETCURSEL        : constant UINT := 16#0186#;
   LB_GETSEL           : constant UINT := 16#0187#;
   LB_GETCURSEL        : constant UINT := 16#0188#;
   LB_GETCOUNT         : constant UINT := 16#018B#;
   LBN_SELCHANGE       : constant Natural := 1;
   LBN_DBLCLK          : constant Natural := 2;
   SND_ASYNC           : constant DWORD := 16#0001#;
   SND_NODEFAULT       : constant DWORD := 16#0002#;
   SND_MEMORY          : constant DWORD := 16#0004#;
   TCM_GETCURSEL       : constant UINT := 16#130B#;
   TCM_SETCURSEL       : constant UINT := 16#130C#;
   TCM_INSERTITEMW     : constant UINT := 16#133E#;
   TCIF_TEXT           : constant UINT := 16#0001#;
   TCN_SELCHANGE       : constant UINT := 16#FFFF_FDD9#;

   SW_HIDE             : constant Integer_32 := 0;
   SW_SHOW             : constant Integer_32 := 5;
   COLOR_BTNFACE       : constant HBRUSH := 16; --  COLOR_BTNFACE + 1
   IDC_ARROW           : constant Address := System'To_Address (32512);
   MB_OK               : constant UINT := 16#0000#;
   MB_YESNO            : constant UINT := 16#0004#;
   MB_ICONQUESTION     : constant UINT := 16#0020#;
   MB_ICONINFORMATION  : constant UINT := 16#0040#;
   MB_ICONWARNING      : constant UINT := 16#0030#;
   IDYES               : constant Integer_32 := 6;

   type WNDPROC_Fn is access function
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
     with Convention => Stdcall;

   type WNDCLASSEXW is record
      cbSize        : UINT := 80;
      style         : UINT := 3; --  CS_HREDRAW | CS_VREDRAW
      lpfnWndProc   : WNDPROC_Fn;
      cbClsExtra    : Integer_32 := 0;
      cbWndExtra    : Integer_32 := 0;
      Inst          : HINST := 0;
      Icon          : HICON := 0;
      Cursor        : HCURSOR := 0;
      hbrBackground : HBRUSH := COLOR_BTNFACE;
      lpszMenuName  : Address := Null_Address;
      lpszClassName : Address := Null_Address;
      IconSm        : HICON := 0;
   end record with Convention => C;

   type POINT is record
      X, Y : Integer_32 := 0;
   end record with Convention => C;

   type MSG is record
      Win     : HWND := 0;
      Message : UINT := 0;
      WP      : WPARAM := 0;
      LP      : LPARAM := 0;
      Time    : DWORD := 0;
      Pt      : POINT;
      LPriv   : DWORD := 0;
   end record with Convention => C;

   type ICC_Struct is record
      dwSize : DWORD := 8;
      dwICC  : DWORD := 16#0000_FFFF#;
   end record with Convention => C;

   --  Win64 LLP64-aligned SysTabControl32 item & WM_NOTIFY header structs
   type TCITEMW is record
      mask        : UINT := 0;
      dwState     : DWORD := 0;
      dwStateMask : DWORD := 0;
      pszText     : Address := Null_Address;
      cchTextMax  : Integer_32 := 0;
      iImage      : Integer_32 := -1;
      Param       : LPARAM := 0;
   end record with Convention => C;

   type NMHDR is record
      hwndFrom : HWND := 0;
      idFrom   : WPARAM := 0;
      code     : UINT := 0;
   end record with Convention => C;

   function GetModuleHandleW (Name : Address) return HINST
     with Import, Convention => Stdcall, External_Name => "GetModuleHandleW";

   function LoadCursorW (Inst : HINST; Name : Address) return HCURSOR
     with Import, Convention => Stdcall, External_Name => "LoadCursorW";

   function RegisterClassExW (WC : access WNDCLASSEXW) return ATOM
     with Import, Convention => Stdcall, External_Name => "RegisterClassExW";

   function CreateWindowExW
     (ExStyle   : DWORD;
      ClassName : wchar_array;
      Title     : wchar_array;
      Style     : DWORD;
      X, Y      : Integer_32;
      W, H      : Integer_32;
      Parent    : HWND;
      Menu      : HMENU;
      Inst      : HINST;
      Param     : Address) return HWND
     with Import, Convention => Stdcall, External_Name => "CreateWindowExW";

   function ShowWindow (W : HWND; Cmd : Integer_32) return BOOL
     with Import, Convention => Stdcall, External_Name => "ShowWindow";

   function UpdateWindow (W : HWND) return BOOL
     with Import, Convention => Stdcall, External_Name => "UpdateWindow";

   function InvalidateRect (W : HWND; Rect : Address; Erase : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "InvalidateRect";

   function DestroyWindow (W : HWND) return BOOL
     with Import, Convention => Stdcall, External_Name => "DestroyWindow";

   function EnableWindow (W : HWND; Enable : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "EnableWindow";

   function SetForegroundWindow (W : HWND) return BOOL
     with Import, Convention => Stdcall, External_Name => "SetForegroundWindow";

   function GetMessageW
     (M : access MSG; W : HWND; MinM, MaxM : UINT) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetMessageW";

   function TranslateMessage (M : access MSG) return BOOL
     with Import, Convention => Stdcall, External_Name => "TranslateMessage";

   function DispatchMessageW (M : access MSG) return LRESULT
     with Import, Convention => Stdcall, External_Name => "DispatchMessageW";

   procedure PostQuitMessage (Code : Integer_32)
     with Import, Convention => Stdcall, External_Name => "PostQuitMessage";

   function DefWindowProcW
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
     with Import, Convention => Stdcall, External_Name => "DefWindowProcW";

   function SendMessageW
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
     with Import, Convention => Stdcall, External_Name => "SendMessageW";

   function SetWindowTextW (W : HWND; Text : wchar_array) return BOOL
     with Import, Convention => Stdcall, External_Name => "SetWindowTextW";

   function GetWindowTextW
     (W : HWND; Buf : Address; MaxCnt : Integer_32) return Integer_32
     with Import, Convention => Stdcall, External_Name => "GetWindowTextW";

   function MessageBoxW
     (W : HWND; Text, Caption : wchar_array; Flags : UINT) return Integer_32
     with Import, Convention => Stdcall, External_Name => "MessageBoxW";

   function CreateFontW
     (Height, Width, Esc, Orient, Weight : Integer_32;
      Italic, Underline, Strike, Charset : DWORD;
      OutPrec, ClipPrec, Qual, Pitch     : DWORD;
      FaceName                           : wchar_array) return HFONT
     with Import, Convention => Stdcall, External_Name => "CreateFontW";

   function DeleteObject (Obj : HFONT) return BOOL
     with Import, Convention => Stdcall, External_Name => "DeleteObject";

   function InitCommonControlsEx (ICC : access ICC_Struct) return BOOL
     with Import, Convention => Stdcall, External_Name => "InitCommonControlsEx";

   function ShellExecuteW
     (Parent   : HWND;
      Op       : wchar_array;
      FilePath : wchar_array;
      Params   : Address;
      Dir      : Address;
      ShowCmd  : Integer_32) return HINST
     with Import, Convention => Stdcall, External_Name => "ShellExecuteW";

   function SetProcessDPIAware return BOOL
     with Import, Convention => Stdcall, External_Name => "SetProcessDPIAware";

   function PlaySoundW
     (Sound : Address;
      HMod  : HINST;
      Flags : DWORD) return BOOL
     with Import, Convention => Stdcall, External_Name => "PlaySoundW";

   --  Timers & Shared Memory IPC (Live Warp bridge)
   FILE_MAP_ALL_ACCESS : constant DWORD := 16#000F_001F#;

   function SetTimer
     (W      : HWND;
      ID     : WPARAM;
      Elapse : UINT;
      Func   : Address) return WPARAM
     with Import, Convention => Stdcall, External_Name => "SetTimer";

   function KillTimer (W : HWND; ID : WPARAM) return BOOL
     with Import, Convention => Stdcall, External_Name => "KillTimer";

   function GetTickCount64 return Unsigned_64
     with Import, Convention => Stdcall, External_Name => "GetTickCount64";

   function OpenFileMappingW
     (Access_Flg : DWORD;
      Inherit    : BOOL;
      Name       : wchar_array) return Unsigned_64
     with Import, Convention => Stdcall, External_Name => "OpenFileMappingW";

   function MapViewOfFile
     (HMap       : Unsigned_64;
      Access_Flg : DWORD;
      Offset_Hi  : DWORD;
      Offset_Lo  : DWORD;
      Num_Bytes  : size_t) return Address
     with Import, Convention => Stdcall, External_Name => "MapViewOfFile";

   function UnmapViewOfFile (Base : Address) return BOOL
     with Import, Convention => Stdcall, External_Name => "UnmapViewOfFile";

   function CloseHandle_GUI (HObject : Unsigned_64) return BOOL
     with Import, Convention => Stdcall, External_Name => "CloseHandle";

   --  Folder picker (SHBrowseForFolderW + CoTaskMemFree)
   BIF_RETURNONLYFSDIRS : constant UINT := 16#0001#;
   BIF_NEWDIALOGSTYLE   : constant UINT := 16#0040#;
   COINIT_APARTMENT     : constant DWORD := 16#0002#;

   type BROWSEINFOW is record
      hwndOwner      : HWND := 0;
      pidlRoot       : Address := Null_Address;
      pszDisplayName : Address := Null_Address;
      lpszTitle      : Address := Null_Address;
      ulFlags        : UINT := 0;
      lpfn           : Address := Null_Address;
      Param          : LPARAM := 0;
      iImage         : Integer_32 := 0;
   end record with Convention => C;

   function CoInitializeEx (Reserved : Address; CoInit : DWORD) return Integer_32
     with Import, Convention => Stdcall, External_Name => "CoInitializeEx";

   procedure CoUninitialize
     with Import, Convention => Stdcall, External_Name => "CoUninitialize";

   procedure CoTaskMemFree (Pv : Address)
     with Import, Convention => Stdcall, External_Name => "CoTaskMemFree";

   function SHBrowseForFolderW (BI : access BROWSEINFOW) return Address
     with Import, Convention => Stdcall, External_Name => "SHBrowseForFolderW";

   function SHGetPathFromIDListW (PIDL : Address; OutPath : Address) return BOOL
     with Import, Convention => Stdcall, External_Name => "SHGetPathFromIDListW";

   --  Convenience helpers for ASCII <-> UTF-16LE Win32 controls
   function To_Wide (S : String) return wchar_array;
   function Get_Edit_String (W : HWND) return String;
   function Get_Check (W : HWND) return Boolean;
   procedure Set_Check (W : HWND; Checked : Boolean);
   procedure Set_Font (W : HWND; F : HFONT);
   function Browse_For_Folder (Owner : HWND; Title : String) return String;

end Lunar_Win32_GUI;
