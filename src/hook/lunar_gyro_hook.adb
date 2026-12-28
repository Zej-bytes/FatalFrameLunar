pragma SPARK_Mode (Off);

with Ada.Strings.Fixed;
with Ada.Unchecked_Conversion;
with Interfaces;              use Interfaces;
with Interfaces.C;            use Interfaces.C;
with System;                  use System;
with Lunar_Types;             use Lunar_Types;
with Lunar_Config;            use Lunar_Config;
with Lunar_Gyro_Core;         use Lunar_Gyro_Core;
with Lunar_Win32_FFI;         use Lunar_Win32_FFI;
with Lunar_Hook_State;        use Lunar_Hook_State;

package body Lunar_Gyro_Hook is

   --  GUID_DEVINTERFACE_HID = {4D1E55B2-F16F-11CF-88CB-001111000030}
   GUID_DEVINTERFACE_HID : aliased constant GUID :=
     (Data1 => 16#4D1E_55B2#,
      Data2 => 16#F16F#,
      Data3 => 16#11CF#,
      Data4 => [char'Val (16#88#), char'Val (16#CB#), char'Val (16#00#), char'Val (16#11#),
                char'Val (16#11#), char'Val (16#00#), char'Val (16#00#), char'Val (16#30#)]);

   DIGCF_PRESENT         : constant Win_DWORD := 16#0000_0002#;
   DIGCF_DEVICEINTERFACE : constant Win_DWORD := 16#0000_0010#;
   FILE_SHARE_WRITE      : constant Win_DWORD := 16#0000_0002#;
   INPUT_MOUSE           : constant Win_DWORD := 0;
   MOUSEEVENTF_MOVE      : constant Win_DWORD := 16#0001#;
   VK_RBUTTON            : constant Integer_32 := 16#02#;

   type SP_DEVICE_INTERFACE_DATA is record
      cbSize             : Win_DWORD := 32;
      InterfaceClassGuid : GUID;
      Flags              : Win_DWORD := 0;
      Reserved           : Unsigned_64 := 0;
   end record with Convention => C;

   type MOUSEINPUT_T is record
      dx          : Integer_32  := 0;
      dy          : Integer_32  := 0;
      mouseData   : Win_DWORD   := 0;
      dwFlags     : Win_DWORD   := 0;
      time        : Win_DWORD   := 0;
      dwExtraInfo : Unsigned_64 := 0;
   end record with Convention => C;

   --  Win64 INPUT struct (40 bytes: 4-byte type + 4-byte pad + 32-byte union)
   type WIN64_INPUT_MOUSE is record
      Kind : Win_DWORD := INPUT_MOUSE;
      Pad  : Win_DWORD := 0;
      MI   : MOUSEINPUT_T;
   end record with Convention => C;

   type SetupDiGetClassDevsW_Fn is access function
     (ClassGuid : access constant GUID;
      Enum      : Address;
      Parent    : Win_HWND;
      Flags     : Win_DWORD) return Win_Handle
     with Convention => Stdcall;

   type SetupDiEnumDeviceInterfaces_Fn is access function
     (DevInfoSet : Win_Handle;
      DevInfo    : Address;
      ClassGuid  : access constant GUID;
      Idx        : Win_DWORD;
      OutData    : access SP_DEVICE_INTERFACE_DATA) return Win_BOOL
     with Convention => Stdcall;

   type SetupDiGetDeviceInterfaceDetailW_Fn is access function
     (DevInfoSet : Win_Handle;
      IfData     : access SP_DEVICE_INTERFACE_DATA;
      DetailBuf  : Address;
      DetailSize : Win_DWORD;
      ReqSize    : access Win_DWORD;
      DevInfo    : Address) return Win_BOOL
     with Convention => Stdcall;

   type SetupDiDestroyDeviceInfoList_Fn is access function
     (DevInfoSet : Win_Handle) return Win_BOOL
     with Convention => Stdcall;

   function To_GetClassDevs is
     new Ada.Unchecked_Conversion (Address, SetupDiGetClassDevsW_Fn);
   function To_EnumIf is
     new Ada.Unchecked_Conversion (Address, SetupDiEnumDeviceInterfaces_Fn);
   function To_GetDetail is
     new Ada.Unchecked_Conversion (Address, SetupDiGetDeviceInterfaceDetailW_Fn);
   function To_DestroyList is
     new Ada.Unchecked_Conversion (Address, SetupDiDestroyDeviceInfoList_Fn);

   G_SetupAPI_Mod : Win_HModule := Null_Module;
   Fn_GetClassDevs : SetupDiGetClassDevsW_Fn := null;
   Fn_EnumIf       : SetupDiEnumDeviceInterfaces_Fn := null;
   Fn_GetDetail    : SetupDiGetDeviceInterfaceDetailW_Fn := null;
   Fn_DestroyList  : SetupDiDestroyDeviceInfoList_Fn := null;

   function Ensure_SetupAPI return Boolean is
      A1, A2, A3, A4 : Address;
   begin
      if Fn_GetClassDevs /= null then
         return True;
      end if;
      G_SetupAPI_Mod := LoadLibraryA (To_C ("setupapi.dll"));
      if G_SetupAPI_Mod = Null_Module then
         return False;
      end if;
      A1 := GetProcAddress (G_SetupAPI_Mod, To_C ("SetupDiGetClassDevsW"));
      A2 := GetProcAddress (G_SetupAPI_Mod, To_C ("SetupDiEnumDeviceInterfaces"));
      A3 := GetProcAddress (G_SetupAPI_Mod, To_C ("SetupDiGetDeviceInterfaceDetailW"));
      A4 := GetProcAddress (G_SetupAPI_Mod, To_C ("SetupDiDestroyDeviceInfoList"));
      if A1 = Null_Address or else A2 = Null_Address
        or else A3 = Null_Address or else A4 = Null_Address
      then
         return False;
      end if;
      Fn_GetClassDevs := To_GetClassDevs (A1);
      Fn_EnumIf       := To_EnumIf (A2);
      Fn_GetDetail    := To_GetDetail (A3);
      Fn_DestroyList  := To_DestroyList (A4);
      return True;
   end Ensure_SetupAPI;

   function SendInput
     (Count  : Win_UINT;
      Inputs : access WIN64_INPUT_MOUSE;
      CbSize : Integer_32) return Win_UINT
     with Import, Convention => Stdcall, External_Name => "SendInput";

   function GetForegroundWindow return Win_HWND
     with Import, Convention => Stdcall, External_Name => "GetForegroundWindow";

   function GetWindowThreadProcessId
     (W   : Win_HWND;
      PID : access Win_DWORD) return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetWindowThreadProcessId";

   function GetCurrentProcessId return Win_DWORD
     with Import, Convention => Stdcall, External_Name => "GetCurrentProcessId";

   function GetAsyncKeyState (VKey : Integer_32) return Integer_16
     with Import, Convention => Stdcall, External_Name => "GetAsyncKeyState";

   procedure Win_Sleep (Ms : Win_DWORD)
     with Import, Convention => Stdcall, External_Name => "Sleep";

   type Thread_Fn is access function (Param : Address) return Win_DWORD
     with Convention => Stdcall;

   function CreateThread
     (SecAttrs  : Address;
      StackSize : size_t;
      StartAddr : Thread_Fn;
      Param     : Address;
      Flags     : Win_DWORD;
      ThreadID  : Address) return Win_Handle
     with Import, Convention => Stdcall, External_Name => "CreateThread";

   G_Running : Boolean := False with Atomic;
   G_Thread  : Win_Handle := Null_Handle;
   G_My_PID  : Win_DWORD  := 0;

   function To_Lower_ASCII (S : String) return String is
      R : String := S;
   begin
      for I in R'Range loop
         if R (I) in 'A' .. 'Z' then
            R (I) := Character'Val (Character'Pos (R (I)) + 32);
         end if;
      end loop;
      return R;
   end To_Lower_ASCII;

   function Classify_HID_Path (Path : String) return Controller_IMU_Kind is
      Low : constant String := To_Lower_ASCII (Path);
   begin
      if Ada.Strings.Fixed.Index (Low, "vid_054c") > 0 then
         if Ada.Strings.Fixed.Index (Low, "pid_0ce6") > 0
           or else Ada.Strings.Fixed.Index (Low, "pid_0df2") > 0
         then
            return IMU_DualSense;
         elsif Ada.Strings.Fixed.Index (Low, "pid_05c4") > 0
           or else Ada.Strings.Fixed.Index (Low, "pid_09cc") > 0
         then
            return IMU_DualShock4;
         end if;
      elsif Ada.Strings.Fixed.Index (Low, "vid_057e") > 0
        and then Ada.Strings.Fixed.Index (Low, "pid_2009") > 0
      then
         return IMU_Switch_Pro;
      end if;
      return IMU_None;
   end Classify_HID_Path;

   procedure Try_Open_Gyro_Controller
     (HDev : out Win_Handle;
      Kind : out Controller_IMU_Kind)
   is
      Info_Set : Win_Handle := Null_Handle;
      If_Data  : aliased SP_DEVICE_INTERFACE_DATA;
      Idx      : Win_DWORD := 0;
      Ign_B    : Win_BOOL;
      pragma Unreferenced (Ign_B);
   begin
      HDev := Null_Handle;
      Kind := IMU_None;
      if not Ensure_SetupAPI then
         return;
      end if;

      Info_Set :=
        Fn_GetClassDevs
          (GUID_DEVINTERFACE_HID'Access, Null_Address, 0,
           DIGCF_PRESENT or DIGCF_DEVICEINTERFACE);
      if Info_Set = Null_Handle or else Info_Set = INVALID_HANDLE_VALUE then
         return;
      end if;

      while Idx < 128 loop
         If_Data.cbSize := 32;
         exit when Fn_EnumIf
           (Info_Set, Null_Address, GUID_DEVINTERFACE_HID'Access, Idx, If_Data'Access) = 0;

         declare
            Detail_Buf : aliased Byte_Array (0 .. 1031) := [others => 0];
            Req_Sz     : aliased Win_DWORD := 0;
         begin
            --  On Win64, SP_DEVICE_INTERFACE_DETAIL_DATA_W.cbSize = 8 (4-byte DWORD + 2-byte WCHAR + 2-byte pad)
            Write_U32_LE (Detail_Buf, 0, 8);
            if Fn_GetDetail
                 (Info_Set, If_Data'Access, Detail_Buf (0)'Address,
                  1024, Req_Sz'Access, Null_Address) /= 0
            then
               declare
                  Dev_Path : constant String :=
                    Peek_Wide_String (Detail_Buf (4)'Address, 260);
                  Cand_K   : constant Controller_IMU_Kind := Classify_HID_Path (Dev_Path);
               begin
                  if Cand_K /= IMU_None then
                     declare
                        W_P : constant wchar_array := To_Wide_C (Dev_Path);
                        H   : constant Win_Handle :=
                          CreateFileW_Sys
                            (W_P, GENERIC_READ, FILE_SHARE_READ or FILE_SHARE_WRITE,
                             Null_Address, OPEN_EXISTING, 0, Null_Handle);
                     begin
                        if H /= Null_Handle and then H /= INVALID_HANDLE_VALUE then
                           HDev := H;
                           Kind := Cand_K;
                           exit;
                        end if;
                     end;
                  end if;
               end;
            end if;
         end;

         Idx := Idx + 1;
      end loop;

      Ign_B := Fn_DestroyList (Info_Set);
   exception
      when others =>
         if Fn_DestroyList /= null
           and then Info_Set /= Null_Handle and then Info_Set /= INVALID_HANDLE_VALUE
         then
            Ign_B := Fn_DestroyList (Info_Set);
         end if;
   end Try_Open_Gyro_Controller;

   function Is_Game_Foreground return Boolean is
      FG  : constant Win_HWND := GetForegroundWindow;
      PID : aliased Win_DWORD := 0;
      Ign : Win_DWORD;
      pragma Unreferenced (Ign);
   begin
      if FG = 0 then
         return False;
      end if;
      Ign := GetWindowThreadProcessId (FG, PID'Access);
      return PID = G_My_PID;
   end Is_Game_Foreground;

   function Gyro_Worker_Thread (Param : Address) return Win_DWORD
     with Convention => Stdcall;

   function Gyro_Worker_Thread (Param : Address) return Win_DWORD is
      pragma Unreferenced (Param);
      HDev   : Win_Handle := Null_Handle;
      Kind   : Controller_IMU_Kind := IMU_None;
      Filter : Gyro_Filter_State;
      Report : aliased Byte_Array (0 .. 127) := [others => 0];
      Got    : aliased Win_DWORD := 0;
      Ign_B  : Win_BOOL;
      Ign_U  : Win_UINT;
      pragma Unreferenced (Ign_B, Ign_U);
   begin
      Reset_Filter (Filter);

      while G_Running loop
         declare
            Cfg : constant Mod_Config := Current_Config;
         begin
            if not Cfg.Enable_Gyro_Aiming then
               if HDev /= Null_Handle then
                  Ign_B := CloseHandle_Sys (HDev);
                  HDev  := Null_Handle;
                  Kind  := IMU_None;
               end if;
               Win_Sleep (250);
            elsif HDev = Null_Handle then
               Try_Open_Gyro_Controller (HDev, Kind);
               if HDev /= Null_Handle then
                  Reset_Filter (Filter);
                  Log_Line ("Gyro Aiming: Connected HID IMU controller ("
                            & Controller_IMU_Kind'Image (Kind) & ")");
               else
                  Win_Sleep (1500);
               end if;
            else
               Got := 0;
               if ReadFile_Sys (HDev, Report (0)'Address, 128, Got'Access, Null_Address) = 0
                 or else Got < 20
               then
                  Ign_B := CloseHandle_Sys (HDev);
                  HDev  := Null_Handle;
                  Kind  := IMU_None;
                  Win_Sleep (500);
               else
                  declare
                     Smp : Raw_IMU_Sample;
                     DX, DY : Pixel_Delta_Type;
                  begin
                     Parse_HID_IMU_Report (Kind, Report (0 .. Natural (Got) - 1), Smp);
                     Process_Gyro_Sample
                       (Filter, Smp, Cfg.Gyro_Sensitivity_Pct, Cfg.Gyro_Invert_Y, DX, DY);

                     if (DX /= 0 or else DY /= 0) and then Is_Game_Foreground then
                        declare
                           RMB_Held : constant Boolean := GetAsyncKeyState (VK_RBUTTON) < 0;
                           Allow    : constant Boolean :=
                             (not Cfg.Gyro_Require_Aim) or else Smp.Aim_Held or else RMB_Held;
                        begin
                           if Allow then
                              declare
                                 Inp : aliased WIN64_INPUT_MOUSE;
                              begin
                                 Inp.Kind       := INPUT_MOUSE;
                                 Inp.MI.dx      := Integer_32 (DX);
                                 Inp.MI.dy      := Integer_32 (DY);
                                 Inp.MI.dwFlags := MOUSEEVENTF_MOVE;
                                 Ign_U := SendInput
                                   (1, Inp'Access, Integer_32 (WIN64_INPUT_MOUSE'Size / 8));
                              end;
                           end if;
                        end;
                     end if;
                  end;
               end if;
            end if;
         end;
      end loop;

      if HDev /= Null_Handle then
         Ign_B := CloseHandle_Sys (HDev);
      end if;
      return 0;
   exception
      when others =>
         if HDev /= Null_Handle then
            Ign_B := CloseHandle_Sys (HDev);
         end if;
         return 0;
   end Gyro_Worker_Thread;

   procedure Install_Gyro_Hook is
   begin
      if G_Running then
         return;
      end if;
      G_My_PID  := GetCurrentProcessId;
      G_Running := True;
      G_Thread  := CreateThread
        (Null_Address, 0, Gyro_Worker_Thread'Access, Null_Address, 0, Null_Address);
      if G_Thread /= Null_Handle then
         Log_Line ("Gyro Aiming HID IMU worker armed (DualSense / DS4 / Switch Pro)");
      else
         G_Running := False;
      end if;
   end Install_Gyro_Hook;

   procedure Shutdown_Gyro_Hook is
      Ign_B : Win_BOOL;
      pragma Unreferenced (Ign_B);
   begin
      G_Running := False;
      if G_Thread /= Null_Handle then
         Ign_B := CloseHandle_Sys (G_Thread);
         G_Thread := Null_Handle;
      end if;
   end Shutdown_Gyro_Hook;

end Lunar_Gyro_Hook;
