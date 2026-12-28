pragma SPARK_Mode (Off);

with Ada.Directories;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Interfaces;            use Interfaces;
with Interfaces.C;          use Interfaces.C;
with System;                use System;

package body Lunar_Game_Detect is

   type HKEY   is new Unsigned_64;
   type DWORD  is new Unsigned_32;
   type LONG   is new Integer_32;
   type REGSAM is new Unsigned_32;

   HKEY_CURRENT_USER  : constant HKEY   := 16#8000_0001#;
   HKEY_LOCAL_MACHINE : constant HKEY   := 16#8000_0002#;
   KEY_READ           : constant REGSAM := 16#0002_0019#;
   KEY_WOW64_32KEY    : constant REGSAM := 16#0000_0200#;
   KEY_WOW64_64KEY    : constant REGSAM := 16#0000_0100#;
   REG_SZ             : constant DWORD  := 1;
   REG_EXPAND_SZ      : constant DWORD  := 2;

   Game_Exe_Name : constant String := "FATAL_FRAME_MOL.exe";
   Steam_Rel_Dir : constant String := "\steamapps\common\FATAL FRAME MOL";

   function RegOpenKeyExW
     (Key     : HKEY;
      SubKey  : wchar_array;
      Opts    : DWORD;
      Desired : REGSAM;
      OutKey  : access HKEY) return LONG
     with Import, Convention => Stdcall, External_Name => "RegOpenKeyExW";

   function RegQueryValueExW
     (Key      : HKEY;
      ValName  : wchar_array;
      Reserved : Address;
      ValType  : access DWORD;
      Data     : Address;
      DataSize : access DWORD) return LONG
     with Import, Convention => Stdcall, External_Name => "RegQueryValueExW";

   function RegCloseKey (Key : HKEY) return LONG
     with Import, Convention => Stdcall, External_Name => "RegCloseKey";

   function GetLogicalDrives return DWORD
     with Import, Convention => Stdcall, External_Name => "GetLogicalDrives";

   function GetModuleFileNameW
     (HMod : Unsigned_64;
      Buf  : Address;
      Size : DWORD) return DWORD
     with Import, Convention => Stdcall, External_Name => "GetModuleFileNameW";

   function To_Wide (S : String) return wchar_array is
      Res : wchar_array (0 .. S'Length);
   begin
      for I in 0 .. S'Length - 1 loop
         Res (size_t (I)) := wchar_t'Val (Character'Pos (S (S'First + I)));
      end loop;
      Res (size_t (S'Length)) := wide_nul;
      return Res;
   end To_Wide;

   function Normalize_Path (S : String) return String is
      Out_S : String := S;
      Last  : Natural := Out_S'Last;
   begin
      for I in Out_S'Range loop
         if Out_S (I) = '/' then
            Out_S (I) := '\';
         end if;
      end loop;
      while Last >= Out_S'First and then Out_S (Last) = '\' loop
         Last := Last - 1;
      end loop;
      if Last < Out_S'First then
         return "";
      end if;
      return Out_S (Out_S'First .. Last);
   end Normalize_Path;

   function Is_Valid_Game_Dir (Dir : String) return Boolean is
      Clean : constant String := Normalize_Path (Dir);
   begin
      if Clean'Length = 0 then
         return False;
      end if;
      return Ada.Directories.Exists (Clean & "\" & Game_Exe_Name);
   exception
      when others =>
         return False;
   end Is_Valid_Game_Dir;

   function Read_Registry_String
     (Root    : HKEY;
      SubKey  : String;
      ValName : String;
      Flags   : REGSAM := KEY_READ) return String
   is
      H   : aliased HKEY := 0;
      Typ : aliased DWORD := 0;
      Buf : aliased wchar_array (0 .. 520) := [others => wide_nul];
      Sz  : aliased DWORD := Buf'Size / 8;
      RC  : LONG;
      Ign : LONG;
      pragma Unreferenced (Ign);
   begin
      RC := RegOpenKeyExW (Root, To_Wide (SubKey), 0, Flags, H'Access);
      if RC /= 0 or else H = 0 then
         return "";
      end if;

      RC := RegQueryValueExW
        (H, To_Wide (ValName), Null_Address, Typ'Access, Buf (0)'Address, Sz'Access);
      Ign := RegCloseKey (H);

      if RC /= 0 or else (Typ /= REG_SZ and then Typ /= REG_EXPAND_SZ) or else Sz < 2 then
         return "";
      end if;

      declare
         Chars : Natural := 0;
         Max_C : constant Natural := Natural (Sz / 2);
      begin
         while Chars < Max_C and then Chars <= 520 and then Buf (size_t (Chars)) /= wide_nul loop
            Chars := Chars + 1;
         end loop;
         if Chars = 0 then
            return "";
         end if;
         declare
            S : String (1 .. Chars);
         begin
            for I in 0 .. Chars - 1 loop
               declare
                  Code : constant Natural := wchar_t'Pos (Buf (size_t (I)));
               begin
                  S (I + 1) := (if Code <= 127 then Character'Val (Code) else '?');
               end;
            end loop;
            return Normalize_Path (S);
         end;
      end;
   exception
      when others =>
         return "";
   end Read_Registry_String;

   function Unescape_VDF_Path (Raw : String) return String is
      Res : Unbounded_String;
      I   : Positive := Raw'First;
   begin
      while I <= Raw'Last loop
         if Raw (I) = '\' and then I < Raw'Last and then Raw (I + 1) = '\' then
            Append (Res, '\');
            I := I + 2;
         elsif Raw (I) = '/' then
            Append (Res, '\');
            I := I + 1;
         else
            Append (Res, Raw (I));
            I := I + 1;
         end if;
      end loop;
      return Normalize_Path (To_String (Res));
   end Unescape_VDF_Path;

   function Search_Steam_Library_VDF (Steam_Root : String) return String is
      VDF : constant String := Steam_Root & "\steamapps\libraryfolders.vdf";
      F   : Ada.Text_IO.File_Type;
   begin
      if Is_Valid_Game_Dir (Steam_Root & Steam_Rel_Dir) then
         return Steam_Root & Steam_Rel_Dir;
      end if;

      if not Ada.Directories.Exists (VDF) then
         return "";
      end if;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, VDF);
      begin
         while not Ada.Text_IO.End_Of_File (F) loop
            declare
               Line : constant String := Ada.Text_IO.Get_Line (F);
               Q1, Q2, Q3, Q4 : Natural := 0;
            begin
               --  Extract two quoted tokens: "key" "value"
               for I in Line'Range loop
                  if Line (I) = '"' then
                     if Q1 = 0 then
                        Q1 := I;
                     elsif Q2 = 0 then
                        Q2 := I;
                     elsif Q3 = 0 then
                        Q3 := I;
                     elsif Q4 = 0 then
                        Q4 := I;
                        exit;
                     end if;
                  end if;
               end loop;

               if Q4 > Q3 + 1 and then Q2 > Q1 + 1 then
                  declare
                     Key : constant String := Line (Q1 + 1 .. Q2 - 1);
                     Val : constant String := Unescape_VDF_Path (Line (Q3 + 1 .. Q4 - 1));
                  begin
                     if (Key = "path" or else (Key'Length <= 2 and then Key (Key'First) in '0' .. '9'))
                       and then Val'Length >= 2
                     then
                        if Is_Valid_Game_Dir (Val & Steam_Rel_Dir) then
                           Ada.Text_IO.Close (F);
                           return Val & Steam_Rel_Dir;
                        end if;
                     end if;
                  end;
               end if;
            end;
         end loop;
         Ada.Text_IO.Close (F);
      exception
         when others =>
            if Ada.Text_IO.Is_Open (F) then
               Ada.Text_IO.Close (F);
            end if;
      end;

      return "";
   end Search_Steam_Library_VDF;

   function Get_Executable_Dir return String is
      Buf : aliased wchar_array (0 .. 520) := [others => wide_nul];
      Len : constant DWORD := GetModuleFileNameW (0, Buf (0)'Address, 520);
   begin
      if Len = 0 then
         return "";
      end if;
      declare
         S : String (1 .. Natural (Len));
      begin
         for I in 0 .. Natural (Len) - 1 loop
            declare
               Code : constant Natural := wchar_t'Pos (Buf (size_t (I)));
            begin
               S (I + 1) := (if Code <= 127 then Character'Val (Code) else '?');
            end;
         end loop;
         for I in reverse S'Range loop
            if S (I) = '\' or else S (I) = '/' then
               return S (S'First .. I - 1);
            end if;
         end loop;
         return "";
      end;
   exception
      when others =>
         return "";
   end Get_Executable_Dir;

   function Auto_Detect_Game_Dir return String is
      Self_Dir : constant String := Get_Executable_Dir;
      Cur_Dir  : constant String := Ada.Directories.Current_Directory;
   begin
      --  1) Co-located with executable or current working directory
      if Is_Valid_Game_Dir (Self_Dir) then
         return Self_Dir;
      end if;
      if Is_Valid_Game_Dir (Cur_Dir) then
         return Cur_Dir;
      end if;

      --  2) Steam AppID 2130460 Uninstall registry key (64-bit and 32-bit views)
      declare
         U64 : constant String := Read_Registry_String
           (HKEY_LOCAL_MACHINE,
            "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Steam App 2130460",
            "InstallLocation",
            KEY_READ or KEY_WOW64_64KEY);
         U32 : constant String := Read_Registry_String
           (HKEY_LOCAL_MACHINE,
            "SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Steam App 2130460",
            "InstallLocation",
            KEY_READ or KEY_WOW64_32KEY);
      begin
         if Is_Valid_Game_Dir (U64) then
            return U64;
         end if;
         if Is_Valid_Game_Dir (U32) then
            return U32;
         end if;
      end;

      --  3) Steam Registry paths + libraryfolders.vdf scan across all Steam libraries
      declare
         S_HKCU : constant String := Read_Registry_String
           (HKEY_CURRENT_USER, "Software\Valve\Steam", "SteamPath", KEY_READ);
         S_LM32 : constant String := Read_Registry_String
           (HKEY_LOCAL_MACHINE, "SOFTWARE\Valve\Steam", "InstallPath",
            KEY_READ or KEY_WOW64_32KEY);
         S_LM64 : constant String := Read_Registry_String
           (HKEY_LOCAL_MACHINE, "SOFTWARE\Valve\Steam", "InstallPath",
            KEY_READ or KEY_WOW64_64KEY);
      begin
         if S_HKCU'Length > 0 then
            declare
               Found : constant String := Search_Steam_Library_VDF (S_HKCU);
            begin
               if Found'Length > 0 then
                  return Found;
               end if;
            end;
         end if;
         if S_LM32'Length > 0 then
            declare
               Found : constant String := Search_Steam_Library_VDF (S_LM32);
            begin
               if Found'Length > 0 then
                  return Found;
               end if;
            end;
         end if;
         if S_LM64'Length > 0 then
            declare
               Found : constant String := Search_Steam_Library_VDF (S_LM64);
            begin
               if Found'Length > 0 then
                  return Found;
               end if;
            end;
         end if;
      end;

      --  4) Multi-drive fallback scan across mounted local drives (C:..Z:)
      declare
         Mask : constant DWORD := GetLogicalDrives;
      begin
         for D in 2 .. 25 loop --  Skip A: and B:
            if (Mask and Shift_Left (DWORD (1), D)) /= 0 then
               declare
                  Drv : constant String := Character'Val (Character'Pos ('A') + D) & ":";
               begin
                  if Is_Valid_Game_Dir (Drv & "\SteamLibrary" & Steam_Rel_Dir) then
                     return Drv & "\SteamLibrary" & Steam_Rel_Dir;
                  elsif Is_Valid_Game_Dir (Drv & "\Program Files (x86)\Steam" & Steam_Rel_Dir) then
                     return Drv & "\Program Files (x86)\Steam" & Steam_Rel_Dir;
                  elsif Is_Valid_Game_Dir (Drv & "\Program Files\Steam" & Steam_Rel_Dir) then
                     return Drv & "\Program Files\Steam" & Steam_Rel_Dir;
                  elsif Is_Valid_Game_Dir (Drv & "\Steam" & Steam_Rel_Dir) then
                     return Drv & "\Steam" & Steam_Rel_Dir;
                  elsif Is_Valid_Game_Dir (Drv & "\Games\Steam" & Steam_Rel_Dir) then
                     return Drv & "\Games\Steam" & Steam_Rel_Dir;
                  end if;
               end;
            end if;
         end loop;
      end;

      return "";
   end Auto_Detect_Game_Dir;

end Lunar_Game_Detect;
