pragma SPARK_Mode (Off);

with Ada.Directories;
with Ada.Text_IO;
with Ada.Unchecked_Conversion;
with Interfaces.C;    use Interfaces.C;
with System;          use System;
with Lunar_VFS_Core;  use Lunar_VFS_Core;
with Lunar_Win32_FFI; use Lunar_Win32_FFI;
with Lunar_Stbin_VFS; use Lunar_Stbin_VFS;

package body Lunar_Hook_State is

   State_Lock       : aliased CRITICAL_SECTION_Storage := [others => 0];
   Lock_Ready       : Boolean := False;
   Active_Cfg       : Mod_Config := Make_Preset (Preset_Purist_Enhanced);
   Game_Dir_Path    : Bounded_Path;
   VFS_Root_Path    : Bounded_Path;
   Ini_File_Path    : Bounded_Path;
   Log_Dir_Path     : Bounded_Path;
   Log_File_Path    : Bounded_Path;
   Last_Check_Tick  : Unsigned_64 := 0;

   --  Live Reactive Horror Audio state (lock-free volatile snapshot)
   G_Live_Room_ID     : Unsigned_32 := 0 with Volatile;
   G_Live_Min_Dist_Cm : Unsigned_32 := 9999 with Volatile;
   G_Live_Blossoming  : Unsigned_32 := 0 with Volatile;
   G_Live_Ghost_Ms    : Unsigned_64 := 0 with Volatile;
   G_Live_Window_Ms   : Unsigned_64 := 0 with Volatile;
   G_Win_Min_Dist_Cm  : Unsigned_32 := 9999 with Volatile;
   G_Win_Blossoming   : Unsigned_32 := 0 with Volatile;

   procedure Refresh_Log_Paths_Locked is
      Game_Dir : constant String := To_String (Game_Dir_Path);
      Custom   : constant String := To_String (Active_Cfg.Telemetry_Dir);
      Desired  : constant String :=
        (if Custom'Length > 0 then Custom
         elsif Game_Dir'Length > 0 then Game_Dir & "\lunar_mods\logs"
         else "");
      Trim_First   : Positive := Desired'First;
      Trimmed_Last : Natural  := Desired'Last;
   begin
      if Desired'Length = 0 then
         return;
      end if;

      while Trim_First <= Trimmed_Last
        and then (Desired (Trim_First) = '"'
                  or else Desired (Trim_First) = '''
                  or else Desired (Trim_First) = ' ')
      loop
         Trim_First := Trim_First + 1;
      end loop;

      while Trimmed_Last >= Trim_First
        and then (Desired (Trimmed_Last) = '\'
                  or else Desired (Trimmed_Last) = '/'
                  or else Desired (Trimmed_Last) = '"'
                  or else Desired (Trimmed_Last) = '''
                  or else Desired (Trimmed_Last) = ' ')
      loop
         Trimmed_Last := Trimmed_Last - 1;
      end loop;

      if Trimmed_Last < Trim_First then
         return;
      end if;

      declare
         Clean_Dir : constant String := Desired (Trim_First .. Trimmed_Last);
         Log_Path  : constant String := Clean_Dir & "\lunar_hook.log";
      begin
         if Clean_Dir'Length <= Max_Path_Length and then Log_Path'Length <= Max_Path_Length then
            begin
               if not Ada.Directories.Exists (Clean_Dir) then
                  Ada.Directories.Create_Path (Clean_Dir);
               end if;
               Log_Dir_Path  := Make_Bounded_Path (Clean_Dir);
               Log_File_Path := Make_Bounded_Path (Log_Path);
            exception
               when others =>
                  --  Fallback to default game logs folder if custom directory is unreachable
                  if Game_Dir'Length > 0 then
                     declare
                        Fallback_Dir : constant String := Game_Dir & "\lunar_mods\logs";
                        Fallback_Log : constant String := Fallback_Dir & "\lunar_hook.log";
                     begin
                        if Fallback_Log'Length <= Max_Path_Length then
                           if not Ada.Directories.Exists (Fallback_Dir) then
                              Ada.Directories.Create_Path (Fallback_Dir);
                           end if;
                           Log_Dir_Path  := Make_Bounded_Path (Fallback_Dir);
                           Log_File_Path := Make_Bounded_Path (Fallback_Log);
                        end if;
                     exception
                        when others =>
                           null;
                     end;
                  end if;
            end;
         end if;
      end;
   end Refresh_Log_Paths_Locked;

   Orig_CreateFileA        : CreateFileA_Fn        := null;
   Orig_CreateFileW        : CreateFileW_Fn        := null;
   Orig_GetFileAttributesW : GetFileAttributesW_Fn := null;
   Orig_PathFileExistsW    : PathFileExistsW_Fn    := null;
   VFS_Log_Count           : Natural               := 0;

   procedure Load_Ini_Locked is
      Path_Str : constant String := To_String (Ini_File_Path);
      F        : Ada.Text_IO.File_Type;
      New_Cfg  : Mod_Config := Make_Preset (Preset_Purist_Enhanced);
      Applied  : Boolean;
   begin
      if Path_Str'Length = 0 or else not Ada.Directories.Exists (Path_Str) then
         return;
      end if;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Path_Str);
      begin
         while not Ada.Text_IO.End_Of_File (F) loop
            declare
               Line : constant String := Ada.Text_IO.Get_Line (F);
            begin
               if Line'Length <= Max_Line_Length then
                  Apply_INI_Line (New_Cfg, Line, Applied);
               end if;
            end;
         end loop;
         Ada.Text_IO.Close (F);
         Active_Cfg := New_Cfg;
         Refresh_Log_Paths_Locked;
      exception
         when others =>
            if Ada.Text_IO.Is_Open (F) then
               Ada.Text_IO.Close (F);
            end if;
      end;
   end Load_Ini_Locked;

   procedure Log_Line (Msg : String) is
      Path_Str : constant String := To_String (Log_File_Path);
      F        : Ada.Text_IO.File_Type;
   begin
      OutputDebugStringA (To_C ("[LunarHook] " & Msg));
      if not Lock_Ready or else Path_Str'Length = 0 then
         return;
      end if;

      EnterCriticalSection (State_Lock'Access);
      begin
         if Ada.Directories.Exists (Path_Str) then
            Ada.Text_IO.Open (F, Ada.Text_IO.Append_File, Path_Str);
         else
            Ada.Text_IO.Create (F, Ada.Text_IO.Out_File, Path_Str);
         end if;
         Ada.Text_IO.Put_Line (F, Msg);
         Ada.Text_IO.Close (F);
      exception
         when others =>
            if Ada.Text_IO.Is_Open (F) then
               Ada.Text_IO.Close (F);
            end if;
      end;
      LeaveCriticalSection (State_Lock'Access);
   end Log_Line;

   procedure Initialize_Runtime_State is
      Raw_Buf : aliased char_array (0 .. 260) := [others => nul];
      Len     : Win_DWORD;
   begin
      if not Lock_Ready then
         InitializeCriticalSection (State_Lock'Access);
         Lock_Ready := True;
      end if;

      Len := GetModuleFileNameA (Null_Module, Raw_Buf (0)'Address, 260);
      if Len > 0 then
         declare
            Exe_Path : constant String := To_Ada (Raw_Buf, Trim_Nul => True);
            Last_Sep : Natural := 0;
         begin
            for I in reverse Exe_Path'Range loop
               if Exe_Path (I) = '\' or else Exe_Path (I) = '/' then
                  Last_Sep := I;
                  exit;
               end if;
            end loop;

            if Last_Sep > Exe_Path'First then
               declare
                  Dir : constant String := Exe_Path (Exe_Path'First .. Last_Sep - 1);
                  VFS : constant String := Dir & "\lunar_mods\vfs";
                  Ini : constant String := Dir & "\lunar_mods.ini";
                  Log : constant String := Dir & "\lunar_mods\lunar_hook.log";
               begin
                  if Dir'Length <= Max_Path_Length then
                     Game_Dir_Path := Make_Bounded_Path (Dir);
                  end if;
                  if VFS'Length <= Max_Path_Length then
                     VFS_Root_Path := Make_Bounded_Path (VFS);
                  end if;
                  if Ini'Length <= Max_Path_Length then
                     Ini_File_Path := Make_Bounded_Path (Ini);
                  end if;
                  if Log'Length <= Max_Path_Length then
                     Log_File_Path := Make_Bounded_Path (Log);
                  end if;
                  if not Ada.Directories.Exists (Dir & "\lunar_mods") then
                     Ada.Directories.Create_Path (Dir & "\lunar_mods");
                  end if;
               end;
            end if;
         end;
      end if;

      EnterCriticalSection (State_Lock'Access);
      Load_Ini_Locked;
      Refresh_Log_Paths_Locked;
      Last_Check_Tick := GetTickCount64;
      LeaveCriticalSection (State_Lock'Access);

      Log_Line ("Initialized LunarHook state (LogDir=" & To_String (Get_Log_Dir) & ")");
   exception
      when others =>
         null;
   end Initialize_Runtime_State;

   function Current_Config return Mod_Config is
      Snap : Mod_Config;
   begin
      if not Lock_Ready then
         return Active_Cfg;
      end if;
      EnterCriticalSection (State_Lock'Access);
      Snap := Active_Cfg;
      LeaveCriticalSection (State_Lock'Access);
      return Snap;
   end Current_Config;

   procedure Maybe_Reload_Config is
      Now : constant Unsigned_64 := GetTickCount64;
   begin
      if not Lock_Ready then
         return;
      end if;
      if Now - Last_Check_Tick < 1500 then
         return;
      end if;
      EnterCriticalSection (State_Lock'Access);
      if Now - Last_Check_Tick >= 1500 then
         Last_Check_Tick := Now;
         Load_Ini_Locked;
      end if;
      LeaveCriticalSection (State_Lock'Access);
   end Maybe_Reload_Config;

   procedure Force_Reload_Config is
   begin
      if not Lock_Ready then
         return;
      end if;
      EnterCriticalSection (State_Lock'Access);
      Last_Check_Tick := GetTickCount64;
      Load_Ini_Locked;
      Refresh_Log_Paths_Locked;
      LeaveCriticalSection (State_Lock'Access);
   end Force_Reload_Config;

   function Get_Game_Dir return Bounded_Path is (Game_Dir_Path);
   function Get_VFS_Root return Bounded_Path is (VFS_Root_Path);

   function Get_Log_Dir return Bounded_Path is
      Snap : Bounded_Path;
   begin
      if not Lock_Ready then
         return Log_Dir_Path;
      end if;
      EnterCriticalSection (State_Lock'Access);
      Snap := Log_Dir_Path;
      LeaveCriticalSection (State_Lock'Access);
      return Snap;
   end Get_Log_Dir;

   procedure Update_Live_Room_ID (Room_ID : Unsigned_32) is
   begin
      G_Live_Room_ID := Room_ID;
   end Update_Live_Room_ID;

   procedure Report_Live_Ghost_Proximity
     (Dist_Cm    : Natural;
      Blossoming : Boolean)
   is
      Now : constant Unsigned_64 := GetTickCount64;
      D   : constant Unsigned_32 :=
        (if Dist_Cm > 9999 then 9999 else Unsigned_32 (Dist_Cm));
      B   : constant Unsigned_32 := (if Blossoming then 1 else 0);
   begin
      if Now - G_Live_Window_Ms >= 120 then
         G_Live_Min_Dist_Cm := G_Win_Min_Dist_Cm;
         G_Live_Blossoming  := G_Win_Blossoming;
         G_Win_Min_Dist_Cm  := D;
         G_Win_Blossoming   := B;
         G_Live_Window_Ms   := Now;
      else
         if D < G_Win_Min_Dist_Cm then
            G_Win_Min_Dist_Cm := D;
         end if;
         if B /= 0 then
            G_Win_Blossoming := 1;
         end if;
         if D < G_Live_Min_Dist_Cm then
            G_Live_Min_Dist_Cm := D;
         end if;
         if B /= 0 then
            G_Live_Blossoming := 1;
         end if;
      end if;
      G_Live_Ghost_Ms := Now;
   end Report_Live_Ghost_Proximity;

   function Read_Live_Horror_Audio_Context return Live_Horror_Audio_Context is
      Now   : constant Unsigned_64 := GetTickCount64;
      Last  : constant Unsigned_64 := G_Live_Ghost_Ms;
      Alive : constant Boolean := (Last /= 0 and then Now >= Last and then (Now - Last) <= 1500);
      Dist  : Unsigned_32;
      Blos  : Unsigned_32;
   begin
      if not Alive then
         return
           (Room_ID         => G_Live_Room_ID,
            Nearest_Dist_Cm => 9999,
            Any_Blossoming  => False,
            Ghost_Active    => False);
      end if;
      Dist := G_Live_Min_Dist_Cm;
      Blos := G_Live_Blossoming;
      if G_Win_Min_Dist_Cm < Dist then
         Dist := G_Win_Min_Dist_Cm;
      end if;
      if G_Win_Blossoming /= 0 then
         Blos := 1;
      end if;
      return
        (Room_ID         => G_Live_Room_ID,
         Nearest_Dist_Cm => Natural (Dist),
         Any_Blossoming  => (Blos /= 0),
         Ghost_Active    => True);
   end Read_Live_Horror_Audio_Context;

   function Try_Resolve_VFS_Override
     (Orig_Path : String;
      Override  : out Bounded_Path) return Boolean
   is
      Cfg     : constant Mod_Config := Active_Cfg;
      Rel     : Bounded_Path;
      Matched : Boolean;
      Ok      : Boolean;
   begin
      Override := (Data => [others => ' '], Len => 0);
      if not Cfg.Enable_VFS or else VFS_Root_Path.Len = 0 then
         return False;
      end if;
      if Orig_Path'Length < 8 or else Orig_Path'Length > Max_Path_Length then
         return False;
      end if;

      Extract_Binary_Relative (Orig_Path, Rel, Matched);
      if not Matched then
         return False;
      end if;

      Build_Override_Path (VFS_Root_Path, Rel, Override, Ok);
      if not Ok then
         return False;
      end if;

      declare
         W_Path : constant wchar_array := To_Wide_C (To_String (Override));
      begin
         if GetFileAttributesW_Sys (W_Path) /= INVALID_FILE_ATTRIBUTES then
            if VFS_Log_Count < 24 then
               VFS_Log_Count := VFS_Log_Count + 1;
               Log_Line ("VFS redirect -> " & To_String (Rel));
            end if;
            return True;
         end if;
      end;
      return False;
   end Try_Resolve_VFS_Override;

   function Hooked_CreateFileA
     (File_Name  : Address;
      Access_Flg : Win_DWORD;
      Share_Mode : Win_DWORD;
      Sec_Attrs  : Address;
      Disp       : Win_DWORD;
      Flags      : Win_DWORD;
      Template   : Win_Handle) return Win_Handle
     with Convention => Stdcall;

   function Hooked_CreateFileA
     (File_Name  : Address;
      Access_Flg : Win_DWORD;
      Share_Mode : Win_DWORD;
      Sec_Attrs  : Address;
      Disp       : Win_DWORD;
      Flags      : Win_DWORD;
      Template   : Win_Handle) return Win_Handle
   is
      Override : Bounded_Path;
      Orig_S   : constant String :=
        (if File_Name /= Null_Address
         then Peek_C_String (File_Name, Max_Path_Length) else "");
      Res      : Win_Handle;
   begin
      if Orig_S'Length > 0 and then Try_Resolve_VFS_Override (Orig_S, Override) then
         declare
            C_Path : aliased char_array := To_C (To_String (Override));
         begin
            return Orig_CreateFileA
              (C_Path (C_Path'First)'Address,
               Access_Flg, Share_Mode, Sec_Attrs, Disp, Flags, Template);
         end;
      end if;

      Res := Orig_CreateFileA
        (File_Name, Access_Flg, Share_Mode, Sec_Attrs, Disp, Flags, Template);
      if Orig_S'Length > 0 then
         Maybe_Register_Stbin_Handle (Orig_S, Res);
      end if;
      return Res;
   exception
      when others =>
         return Orig_CreateFileA
           (File_Name, Access_Flg, Share_Mode, Sec_Attrs, Disp, Flags, Template);
   end Hooked_CreateFileA;

   function Hooked_CreateFileW
     (File_Name  : Address;
      Access_Flg : Win_DWORD;
      Share_Mode : Win_DWORD;
      Sec_Attrs  : Address;
      Disp       : Win_DWORD;
      Flags      : Win_DWORD;
      Template   : Win_Handle) return Win_Handle
     with Convention => Stdcall;

   function Hooked_CreateFileW
     (File_Name  : Address;
      Access_Flg : Win_DWORD;
      Share_Mode : Win_DWORD;
      Sec_Attrs  : Address;
      Disp       : Win_DWORD;
      Flags      : Win_DWORD;
      Template   : Win_Handle) return Win_Handle
   is
      Override : Bounded_Path;
      Orig_S   : constant String :=
        (if File_Name /= Null_Address
         then Peek_Wide_String (File_Name, Max_Path_Length) else "");
      Res      : Win_Handle;
   begin
      if Orig_S'Length > 0 and then Try_Resolve_VFS_Override (Orig_S, Override) then
         declare
            W_Path : aliased wchar_array := To_Wide_C (To_String (Override));
         begin
            return Orig_CreateFileW
              (W_Path (W_Path'First)'Address,
               Access_Flg, Share_Mode, Sec_Attrs, Disp, Flags, Template);
         end;
      end if;

      Res := Orig_CreateFileW
        (File_Name, Access_Flg, Share_Mode, Sec_Attrs, Disp, Flags, Template);
      if Orig_S'Length > 0 then
         Maybe_Register_Stbin_Handle (Orig_S, Res);
      end if;
      return Res;
   exception
      when others =>
         return Orig_CreateFileW
           (File_Name, Access_Flg, Share_Mode, Sec_Attrs, Disp, Flags, Template);
   end Hooked_CreateFileW;

   function Hooked_GetFileAttributesW (File_Name : Address) return Win_DWORD
     with Convention => Stdcall;

   function Hooked_GetFileAttributesW (File_Name : Address) return Win_DWORD is
      Override : Bounded_Path;
   begin
      if File_Name /= Null_Address
        and then Try_Resolve_VFS_Override
          (Peek_Wide_String (File_Name, Max_Path_Length), Override)
      then
         declare
            W_Path : aliased wchar_array := To_Wide_C (To_String (Override));
         begin
            return Orig_GetFileAttributesW (W_Path (W_Path'First)'Address);
         end;
      end if;
      return Orig_GetFileAttributesW (File_Name);
   exception
      when others =>
         return Orig_GetFileAttributesW (File_Name);
   end Hooked_GetFileAttributesW;

   function Hooked_PathFileExistsW (File_Name : Address) return Win_BOOL
     with Convention => Stdcall;

   function Hooked_PathFileExistsW (File_Name : Address) return Win_BOOL is
      Override : Bounded_Path;
   begin
      if File_Name /= Null_Address
        and then Try_Resolve_VFS_Override
          (Peek_Wide_String (File_Name, Max_Path_Length), Override)
      then
         return 1;
      end if;
      return Orig_PathFileExistsW (File_Name);
   exception
      when others =>
         return Orig_PathFileExistsW (File_Name);
   end Hooked_PathFileExistsW;

   procedure Install_VFS_Hook is
      Orig_Addr : Address := Null_Address;
      function To_CFA  is new Ada.Unchecked_Conversion (Address, CreateFileA_Fn);
      function To_CFW  is new Ada.Unchecked_Conversion (Address, CreateFileW_Fn);
      function To_GFAW is new Ada.Unchecked_Conversion (Address, GetFileAttributesW_Fn);
      function To_PFEW is new Ada.Unchecked_Conversion (Address, PathFileExistsW_Fn);
   begin
      if Hook_IAT_By_Name
        ("KERNEL32.dll", "CreateFileA", Hooked_CreateFileA'Address, Orig_Addr)
      then
         Orig_CreateFileA := To_CFA (Orig_Addr);
         Log_Line ("VFS IAT hook installed on KERNEL32.dll!CreateFileA");
      end if;
      if Hook_IAT_By_Name
        ("KERNEL32.dll", "CreateFileW", Hooked_CreateFileW'Address, Orig_Addr)
      then
         Orig_CreateFileW := To_CFW (Orig_Addr);
         Log_Line ("VFS IAT hook installed on KERNEL32.dll!CreateFileW");
      end if;
      if Hook_IAT_By_Name
        ("KERNEL32.dll", "GetFileAttributesW", Hooked_GetFileAttributesW'Address, Orig_Addr)
      then
         Orig_GetFileAttributesW := To_GFAW (Orig_Addr);
         Log_Line ("VFS IAT hook installed on KERNEL32.dll!GetFileAttributesW");
      end if;
      if Hook_IAT_By_Name
        ("SHLWAPI.dll", "PathFileExistsW", Hooked_PathFileExistsW'Address, Orig_Addr)
      then
         Orig_PathFileExistsW := To_PFEW (Orig_Addr);
         Log_Line ("VFS IAT hook installed on SHLWAPI.dll!PathFileExistsW");
      end if;
      Install_Stbin_VFS_Hooks;
   end Install_VFS_Hook;

end Lunar_Hook_State;
