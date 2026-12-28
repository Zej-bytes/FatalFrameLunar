pragma SPARK_Mode (Off);

with Ada.Directories;
with Ada.Text_IO;
with Lunar_HDR_Core;   use Lunar_HDR_Core;
with Lunar_Win32_FFI;  use Lunar_Win32_FFI;
with Lunar_Hook_State; use Lunar_Hook_State;

package body Lunar_Telemetry is

   --  !bound: cap texture allocation events per session to prevent runaway log growth
   Max_Tex_Log_Events : constant Natural := 2048;

   G_Lock            : aliased CRITICAL_SECTION_Storage := [others => 0];
   G_Lock_Ready      : Boolean := False;
   G_Initialized     : Boolean := False;
   G_Active_Dir      : Bounded_Path := (Data => [others => ' '], Len => 0);

   G_JSONL_File      : Ada.Text_IO.File_Type;
   G_CSV_File        : Ada.Text_IO.File_Type;

   G_QPC_Freq        : aliased Integer_64 := 0;
   G_Start_QPC       : aliased Integer_64 := 0;
   G_Frame_Idx       : Unsigned_64 := 0;
   G_Last_CSV_Ms     : Unsigned_64 := 0;
   G_Last_FPS_Tenth  : Natural := 0;
   G_Tex_Event_Count : Natural := 0;

   G_AB_Bypass       : Boolean := False with Volatile;
   G_AB_Mode         : AB_PostFX_Mode_Kind := AB_All_Modded with Volatile;
   G_Live_HDR        : HDR_Telemetry_Sample;

   G_Prev_F8         : Boolean := False;
   G_Prev_F9         : Boolean := False;
   G_Prev_F10        : Boolean := False;
   G_Prev_F11        : Boolean := False;

   function Elapsed_Ms return Unsigned_64 is
      Now_QPC : aliased Integer_64 := 0;
      Ign     : Win_BOOL;
      pragma Unreferenced (Ign);
   begin
      if G_QPC_Freq > 0 then
         Ign := QueryPerformanceCounter (Now_QPC'Access);
         if Now_QPC >= G_Start_QPC then
            return Unsigned_64 ((Now_QPC - G_Start_QPC) * 1000 / G_QPC_Freq);
         end if;
      end if;
      return 0;
   end Elapsed_Ms;

   procedure Close_Files_Locked is
   begin
      if Ada.Text_IO.Is_Open (G_JSONL_File) then
         begin
            Ada.Text_IO.Flush (G_JSONL_File);
            Ada.Text_IO.Close (G_JSONL_File);
         exception
            when others => null;
         end;
      end if;
      if Ada.Text_IO.Is_Open (G_CSV_File) then
         begin
            Ada.Text_IO.Flush (G_CSV_File);
            Ada.Text_IO.Close (G_CSV_File);
         exception
            when others => null;
         end;
      end if;
   end Close_Files_Locked;

   procedure Open_Files_Locked (Dir_Str : String) is
      JSONL_Path : constant String := Dir_Str & "\telemetry_events.jsonl";
      CSV_Path   : constant String := Dir_Str & "\frametimes.csv";
      Need_Hdr   : Boolean := True;
   begin
      Close_Files_Locked;
      if Dir_Str'Length = 0 then
         return;
      end if;

      begin
         if not Ada.Directories.Exists (Dir_Str) then
            Ada.Directories.Create_Path (Dir_Str);
         end if;
      exception
         when others =>
            return;
      end;

      begin
         if Ada.Directories.Exists (JSONL_Path) then
            Ada.Text_IO.Open (G_JSONL_File, Ada.Text_IO.Append_File, JSONL_Path);
         else
            Ada.Text_IO.Create (G_JSONL_File, Ada.Text_IO.Out_File, JSONL_Path);
         end if;
      exception
         when others =>
            null;
      end;

      begin
         if Ada.Directories.Exists (CSV_Path) then
            declare
               Sz : constant Ada.Directories.File_Size := Ada.Directories.Size (CSV_Path);
            begin
               Need_Hdr := (Natural (Sz) = 0);
            exception
               when others =>
                  Need_Hdr := False;
            end;
            Ada.Text_IO.Open (G_CSV_File, Ada.Text_IO.Append_File, CSV_Path);
         else
            Ada.Text_IO.Create (G_CSV_File, Ada.Text_IO.Out_File, CSV_Path);
            Need_Hdr := True;
         end if;

         if Need_Hdr and then Ada.Text_IO.Is_Open (G_CSV_File) then
            Ada.Text_IO.Put_Line (G_CSV_File, Frametimes_CSV_Header);
            Ada.Text_IO.Flush (G_CSV_File);
         end if;
      exception
         when others =>
            null;
      end;
   end Open_Files_Locked;

   procedure Ensure_Dir_Locked is
      Log_Dir : constant Bounded_Path := Get_Log_Dir;
      Dir_Str : constant String := To_String (Log_Dir);
   begin
      if Dir_Str'Length = 0 then
         return;
      end if;
      if Dir_Str /= To_String (G_Active_Dir)
        or else not Ada.Text_IO.Is_Open (G_JSONL_File)
      then
         Open_Files_Locked (Dir_Str);
         G_Active_Dir := Log_Dir;
      end if;
   end Ensure_Dir_Locked;

   procedure Write_JSONL_Locked (Line : String) is
   begin
      if Line'Length = 0 then
         return;
      end if;
      Ensure_Dir_Locked;
      if Ada.Text_IO.Is_Open (G_JSONL_File) then
         begin
            Ada.Text_IO.Put_Line (G_JSONL_File, Line);
            Ada.Text_IO.Flush (G_JSONL_File);
         exception
            when others =>
               null;
         end;
      end if;
   end Write_JSONL_Locked;

   procedure Emit_AB_Event_Locked
     (Cfg        : Mod_Config;
      Event_Name : String;
      Note       : String)
   is
      Buf : Telemetry_Line_Buffer;
      Len : Telemetry_Line_Length;
   begin
      if not Cfg.Enable_Telemetry then
         return;
      end if;
      Format_AB_Snapshot_JSONL
        (Timestamp_Ms => Elapsed_Ms,
         Frame_Idx    => G_Frame_Idx,
         Event_Name   => Event_Name,
         AB_Bypass    => G_AB_Bypass,
         AB_Mode      => G_AB_Mode,
         FPS_Tenth    => G_Last_FPS_Tenth,
         Shadow_Tier  => Cfg.Shadow_Quality_Tier,
         HDR_Snap     => G_Live_HDR,
         Note         => Note,
         Buf          => Buf,
         Len          => Len);
      if Len > 0 then
         Write_JSONL_Locked (Buf (1 .. Len));
      end if;
   end Emit_AB_Event_Locked;

   procedure Initialize_Telemetry is
      Ign : Win_BOOL;
      pragma Unreferenced (Ign);
      Cfg : constant Mod_Config := Current_Config;
   begin
      if not G_Lock_Ready then
         InitializeCriticalSection (G_Lock'Access);
         G_Lock_Ready := True;
      end if;

      EnterCriticalSection (G_Lock'Access);
      if not G_Initialized then
         G_Initialized := True;
         Ign := QueryPerformanceFrequency (G_QPC_Freq'Access);
         Ign := QueryPerformanceCounter (G_Start_QPC'Access);
         G_Frame_Idx := 0;
         G_Last_CSV_Ms := 0;
         G_Tex_Event_Count := 0;
         Ensure_Dir_Locked;
         Emit_AB_Event_Locked
           (Cfg, "session_start",
            "Telemetry initialized in " & To_String (G_Active_Dir));
      end if;
      LeaveCriticalSection (G_Lock'Access);

      Log_Line ("Telemetry ready (JSONL + CSV dir: " & To_String (Get_Log_Dir) & ")");
   exception
      when others =>
         if G_Lock_Ready then
            LeaveCriticalSection (G_Lock'Access);
         end if;
   end Initialize_Telemetry;

   procedure Sync_Telemetry_Dir is
   begin
      if not G_Lock_Ready then
         return;
      end if;
      EnterCriticalSection (G_Lock'Access);
      Ensure_Dir_Locked;
      LeaveCriticalSection (G_Lock'Access);
   exception
      when others =>
         LeaveCriticalSection (G_Lock'Access);
   end Sync_Telemetry_Dir;

   procedure Shutdown_Telemetry is
   begin
      if not G_Lock_Ready then
         return;
      end if;
      EnterCriticalSection (G_Lock'Access);
      Close_Files_Locked;
      G_Initialized := False;
      LeaveCriticalSection (G_Lock'Access);
   exception
      when others =>
         LeaveCriticalSection (G_Lock'Access);
   end Shutdown_Telemetry;

   function Is_AB_Bypass_Active return Boolean is (G_AB_Bypass);
   function Current_AB_PostFX_Mode return AB_PostFX_Mode_Kind is (G_AB_Mode);

   function Is_Key_Down (VK : Integer_32) return Boolean is
      State : constant Integer_16 := GetAsyncKeyState (VK);
   begin
      return State < 0;
   end Is_Key_Down;

   function Is_Game_Foreground return Boolean is
      FG     : constant Win_HWND := GetForegroundWindow;
      FG_PID : aliased Win_DWORD := 0;
      Ign    : Win_DWORD;
      pragma Unreferenced (Ign);
   begin
      if FG = 0 then
         return False;
      end if;
      Ign := GetWindowThreadProcessId (FG, FG_PID'Access);
      return FG_PID = GetCurrentProcessId;
   end Is_Game_Foreground;

   procedure Poll_Dev_Hotkeys (Cfg : Mod_Config) is
      D_F8, D_F9, D_F10, D_F11 : Boolean;
      New_Cfg : Mod_Config;
   begin
      if not G_Lock_Ready or else not Cfg.Enable_Dev_Hotkeys then
         return;
      end if;

      if not Is_Game_Foreground then
         G_Prev_F8  := False;
         G_Prev_F9  := False;
         G_Prev_F10 := False;
         G_Prev_F11 := False;
         return;
      end if;

      D_F8  := Is_Key_Down (VK_F8);
      D_F9  := Is_Key_Down (VK_F9);
      D_F10 := Is_Key_Down (VK_F10);
      D_F11 := Is_Key_Down (VK_F11);

      --  F8: Master A/B Bypass Toggle (Vanilla A vs Modded B)
      if D_F8 and then not G_Prev_F8 then
         G_AB_Bypass := not G_AB_Bypass;
         declare
            Label : constant String :=
              (if G_AB_Bypass then "VANILLA BYPASS (A)" else "MODDED ACTIVE (B)");
         begin
            Log_Line ("Dev Hotkey [F8]: A/B Master Toggle -> " & Label);
            EnterCriticalSection (G_Lock'Access);
            Emit_AB_Event_Locked (Cfg, "ab_toggle", Label);
            LeaveCriticalSection (G_Lock'Access);
         end;
      end if;

      --  F9: Instant lunar_mods.ini hot-reload & log dir resync
      if D_F9 and then not G_Prev_F9 then
         Force_Reload_Config;
         New_Cfg := Current_Config;
         Sync_Telemetry_Dir;
         Log_Line ("Dev Hotkey [F9]: Instant config hot-reload complete");
         EnterCriticalSection (G_Lock'Access);
         Emit_AB_Event_Locked (New_Cfg, "config_reload", "Instant F9 INI reload");
         LeaveCriticalSection (G_Lock'Access);
      end if;

      --  F10: Cycle Live HDR / Post-FX A/B Mode
      if D_F10 and then not G_Prev_F10 then
         G_AB_Mode := Next_AB_PostFX_Mode (G_AB_Mode);
         declare
            M_Name : constant String := AB_Mode_Name (G_AB_Mode);
         begin
            Log_Line ("Dev Hotkey [F10]: Post-FX A/B Mode -> " & M_Name);
            EnterCriticalSection (G_Lock'Access);
            Emit_AB_Event_Locked (Cfg, "ab_mode_cycle", M_Name);
            LeaveCriticalSection (G_Lock'Access);
         end;
      end if;

      --  F11: Telemetry Bookmark Snapshot
      if D_F11 and then not G_Prev_F11 then
         Log_Line ("Dev Hotkey [F11]: Telemetry bookmark captured (frame="
                   & Unsigned_64'Image (G_Frame_Idx) & ")");
         EnterCriticalSection (G_Lock'Access);
         Emit_AB_Event_Locked (Cfg, "bookmark", "User F11 telemetry snapshot");
         LeaveCriticalSection (G_Lock'Access);
      end if;

      G_Prev_F8  := D_F8;
      G_Prev_F9  := D_F9;
      G_Prev_F10 := D_F10;
      G_Prev_F11 := D_F11;
   exception
      when others =>
         null;
   end Poll_Dev_Hotkeys;

   procedure Update_Live_HDR_Telemetry (Sample : HDR_Telemetry_Sample) is
   begin
      if not G_Lock_Ready then
         return;
      end if;
      EnterCriticalSection (G_Lock'Access);
      G_Live_HDR := Sample;
      LeaveCriticalSection (G_Lock'Access);
   exception
      when others =>
         LeaveCriticalSection (G_Lock'Access);
   end Update_Live_HDR_Telemetry;

   procedure Record_Present_Frame
     (Cfg         : Mod_Config;
      Dt_Ms_Milli : Natural;
      FPS_Tenth   : Natural;
      HDR_Active  : Boolean)
   is
      Now_Ms : Unsigned_64;
      Buf    : Telemetry_Line_Buffer;
      Len    : Telemetry_Line_Length;
   begin
      if not G_Lock_Ready then
         return;
      end if;

      G_Frame_Idx := G_Frame_Idx + 1;
      G_Last_FPS_Tenth := FPS_Tenth;

      if not Cfg.Enable_Telemetry then
         return;
      end if;

      Now_Ms := Elapsed_Ms;
      if G_Last_CSV_Ms > 0
        and then Now_Ms >= G_Last_CSV_Ms
        and then Now_Ms - G_Last_CSV_Ms < Unsigned_64 (Cfg.Telemetry_Sample_Ms)
      then
         return;
      end if;

      EnterCriticalSection (G_Lock'Access);
      G_Last_CSV_Ms := Now_Ms;
      Ensure_Dir_Locked;
      Format_Frametime_CSV
        (Frame_Idx    => G_Frame_Idx,
         Timestamp_Ms => Now_Ms,
         Dt_Ms_Milli  => Dt_Ms_Milli,
         FPS_Tenth    => FPS_Tenth,
         AB_Bypass    => G_AB_Bypass,
         AB_Mode      => G_AB_Mode,
         HDR_Active   => HDR_Active,
         Shadow_Tier  => Cfg.Shadow_Quality_Tier,
         HDR_Snap     => G_Live_HDR,
         Buf          => Buf,
         Len          => Len);
      if Len > 0 and then Ada.Text_IO.Is_Open (G_CSV_File) then
         begin
            Ada.Text_IO.Put_Line (G_CSV_File, Buf (1 .. Len));
            Ada.Text_IO.Flush (G_CSV_File);
         exception
            when others =>
               null;
         end;
      end if;
      LeaveCriticalSection (G_Lock'Access);
   exception
      when others =>
         LeaveCriticalSection (G_Lock'Access);
   end Record_Present_Frame;

   procedure Record_Texture_Allocation
     (Cfg          : Mod_Config;
      Width        : Unsigned_32;
      Height       : Unsigned_32;
      Format       : Unsigned_32;
      Bind_Flags   : Unsigned_32;
      Mip_Levels   : Unsigned_32;
      Sample_Count : Unsigned_32)
   is
      Buf : Telemetry_Line_Buffer;
      Len : Telemetry_Line_Length;
      Cat : constant String := Classify_Texture_Alloc (Width, Height, Format, Bind_Flags);
      Fmt : constant String := DXGI_Format_Name (Format);
   begin
      if not G_Lock_Ready then
         return;
      end if;

      if G_Tex_Event_Count >= Max_Tex_Log_Events then
         return;
      end if;
      G_Tex_Event_Count := G_Tex_Event_Count + 1;

      if Cfg.Log_Shadow_Allocs then
         Log_Line
           ("DX11 TexAlloc [" & Cat & "]: "
            & Unsigned_32'Image (Width) & "x" & Unsigned_32'Image (Height)
            & " fmt=" & Fmt
            & " bind=" & Unsigned_32'Image (Bind_Flags)
            & " mips=" & Unsigned_32'Image (Mip_Levels)
            & " msaa=" & Unsigned_32'Image (Sample_Count)
            & " tier=" & Shadow_Tier_Name (Cfg.Shadow_Quality_Tier));
      end if;

      if Cfg.Enable_Telemetry then
         EnterCriticalSection (G_Lock'Access);
         Format_Tex_Alloc_JSONL
           (Timestamp_Ms => Elapsed_Ms,
            Frame_Idx    => G_Frame_Idx,
            Width        => Width,
            Height       => Height,
            Format       => Format,
            Bind_Flags   => Bind_Flags,
            Mip_Levels   => Mip_Levels,
            Sample_Count => Sample_Count,
            Shadow_Tier  => Cfg.Shadow_Quality_Tier,
            Buf          => Buf,
            Len          => Len);
         if Len > 0 then
            Write_JSONL_Locked (Buf (1 .. Len));
         end if;
         LeaveCriticalSection (G_Lock'Access);
      end if;
   exception
      when others =>
         null;
   end Record_Texture_Allocation;

   procedure Record_Patch_Status
     (Subsystem   : String;
      Target_Name : String;
      RVA         : Unsigned_32;
      Status      : String;
      Detail      : String)
   is
      Cfg : constant Mod_Config := Current_Config;
      Buf : Telemetry_Line_Buffer;
      Len : Telemetry_Line_Length;
      S_Sub : constant String :=
        (if Subsystem'Length <= 48 then Subsystem else Subsystem (Subsystem'First .. Subsystem'First + 47));
      S_Tgt : constant String :=
        (if Target_Name'Length <= 64 then Target_Name else Target_Name (Target_Name'First .. Target_Name'First + 63));
      S_Sts : constant String :=
        (if Status'Length <= 32 then Status else Status (Status'First .. Status'First + 31));
      S_Dtl : constant String :=
        (if Detail'Length <= 260 then Detail else Detail (Detail'First .. Detail'First + 259));
   begin
      Log_Line ("[" & S_Sub & "] " & S_Tgt & " => " & S_Sts & " (" & S_Dtl & ")");
      if not G_Lock_Ready or else not Cfg.Enable_Telemetry then
         return;
      end if;

      EnterCriticalSection (G_Lock'Access);
      Format_Patch_JSONL
        (Timestamp_Ms => Elapsed_Ms,
         Subsystem    => S_Sub,
         Target_Name  => S_Tgt,
         RVA          => RVA,
         Status       => S_Sts,
         Detail       => S_Dtl,
         Buf          => Buf,
         Len          => Len);
      if Len > 0 then
         Write_JSONL_Locked (Buf (1 .. Len));
      end if;
      LeaveCriticalSection (G_Lock'Access);
   exception
      when others =>
         LeaveCriticalSection (G_Lock'Access);
   end Record_Patch_Status;

end Lunar_Telemetry;
