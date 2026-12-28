pragma SPARK_Mode (Off);

with Ada.Calendar;
with Ada.Calendar.Formatting;
with Ada.Containers.Generic_Array_Sort;
with Ada.Directories;
with Interfaces;    use Interfaces;
with Interfaces.C;  use Interfaces.C;
with System;        use System;
with Lunar_File_IO; use Lunar_File_IO;

package body Lunar_Backup is

   CSIDL_PERSONAL : constant Integer_32 := 16#0005#; --  Documents folder

   function SHGetFolderPathW
     (HwndOwner : Unsigned_64;
      Folder    : Integer_32;
      Token     : Unsigned_64;
      Flags     : Unsigned_32;
      OutPath   : Address) return Integer_32
     with Import, Convention => Stdcall, External_Name => "SHGetFolderPathW";

   function Get_SaveData_Dir return String is
      Buf : aliased wchar_array (0 .. 260) := [others => wide_nul];
      HR  : constant Integer_32 :=
        SHGetFolderPathW (0, CSIDL_PERSONAL, 0, 0, Buf (0)'Address);
   begin
      if HR < 0 then
         return "";
      end if;
      declare
         Len : Natural := 0;
      begin
         while Len <= 260 and then Buf (size_t (Len)) /= wide_nul loop
            Len := Len + 1;
         end loop;
         if Len = 0 then
            return "";
         end if;
         declare
            Docs : String (1 .. Len);
         begin
            for I in 0 .. Len - 1 loop
               declare
                  Code : constant Natural := wchar_t'Pos (Buf (size_t (I)));
               begin
                  Docs (I + 1) := (if Code <= 127 then Character'Val (Code) else '?');
               end;
            end loop;
            return Docs & "\KoeiTecmo\FATAL FRAME MOL\SAVEDATA";
         end;
      end;
   exception
      when others =>
         return "";
   end Get_SaveData_Dir;

   function Make_Timestamp return String is
      Img : constant String := Ada.Calendar.Formatting.Image (Ada.Calendar.Clock);
      --  "YYYY-MM-DD HH:MM:SS" -> "YYYYMMDD_HHMMSS"
      Res : String (1 .. 15);
   begin
      if Img'Length >= 19 then
         Res (1 .. 4)   := Img (1 .. 4);
         Res (5 .. 6)   := Img (6 .. 7);
         Res (7 .. 8)   := Img (9 .. 10);
         Res (9)        := '_';
         Res (10 .. 11) := Img (12 .. 13);
         Res (12 .. 13) := Img (15 .. 16);
         Res (14 .. 15) := Img (18 .. 19);
         return Res;
      end if;
      return "00000000_000000";
   end Make_Timestamp;

   function Sanitize_Tag (Tag : String) return String is
      Res : Unbounded_String;
   begin
      for C of Tag loop
         if C in 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '-' then
            Append (Res, C);
         end if;
      end loop;
      if Length (Res) = 0 then
         return "manual";
      end if;
      return To_String (Res);
   end Sanitize_Tag;

   procedure Copy_Dir_Files
     (Src_Dir : String;
      Dst_Dir : String;
      Copied  : in out Natural)
   is
      use Ada.Directories;
      Search : Search_Type;
      Item   : Directory_Entry_Type;
   begin
      if Src_Dir'Length = 0 or else not Exists (Src_Dir) then
         return;
      end if;
      Ensure_Directory (Dst_Dir);
      Start_Search (Search, Src_Dir, "*", [Ordinary_File => True, others => False]);
      begin
         while More_Entries (Search) loop
            Get_Next_Entry (Search, Item);
            declare
               Name : constant String := Simple_Name (Item);
            begin
               if Copy_File_Overwrite (Full_Name (Item), Dst_Dir & "\" & Name) then
                  Copied := Copied + 1;
               end if;
            end;
         end loop;
         End_Search (Search);
      exception
         when others =>
            End_Search (Search);
      end;
   end Copy_Dir_Files;

   procedure Create_Backup
     (Game_Dir     : String;
      Tag          : String;
      Backup_Name  : out Unbounded_String;
      Files_Copied : out Natural)
   is
      Base_Name : constant String := Make_Timestamp & "_" & Sanitize_Tag (Tag);
      Root_Dir  : constant String := Game_Dir & "\lunar_mods\backups";
      Slot_Name : Unbounded_String := To_Unbounded_String (Base_Name);
      Slot_Dir  : Unbounded_String;
      Suffix    : Natural := 1;
   begin
      Files_Copied := 0;
      Ensure_Directory (Root_Dir);

      --  Ensure uniqueness if two backups occur within the same second
      while Ada.Directories.Exists (Root_Dir & "\" & To_String (Slot_Name)) loop
         Suffix := Suffix + 1;
         declare
            Img : constant String := Natural'Image (Suffix);
         begin
            Slot_Name := To_Unbounded_String
              (Base_Name & "_" & Img (Img'First + 1 .. Img'Last));
         end;
      end loop;

      Backup_Name := Slot_Name;
      Slot_Dir    := To_Unbounded_String (Root_Dir & "\" & To_String (Slot_Name));
      Ensure_Directory (To_String (Slot_Dir));

      --  1) Back up lunar_mods.ini
      if Copy_File_Overwrite
        (Game_Dir & "\lunar_mods.ini", To_String (Slot_Dir) & "\lunar_mods.ini")
      then
         Files_Copied := Files_Copied + 1;
      end if;

      --  2) Back up original retail files corresponding to all VFS overrides
      declare
         type Rel_Arr is array (Positive range <>) of Unbounded_String;
         Targets : constant Rel_Arr :=
           [To_Unbounded_String ("binary\boot\master.lad"),
            To_Unbounded_String ("binary\boot\local_light.xml"),
            To_Unbounded_String ("binary\effect\face_bloom_effect_data.fbe"),
            To_Unbounded_String ("binary\effect\effect_light_data.eld"),
            To_Unbounded_String ("binary\layout\btn_texture\btn_tex.kslt"),
            To_Unbounded_String ("binary\layout\en\company_layout.kscl")];
      begin
         for R of Targets loop
            declare
               Rel : constant String := To_String (R);
            begin
               if Copy_File_Overwrite
                 (Game_Dir & "\" & Rel, To_String (Slot_Dir) & "\retail\" & Rel)
               then
                  Files_Copied := Files_Copied + 1;
               end if;
            end;
         end loop;
      end;

      --  3) Back up user SAVEDATA (SYSDATA, AUTODATA, GAMEDATA00..04)
      Copy_Dir_Files (Get_SaveData_Dir, To_String (Slot_Dir) & "\savedata", Files_Copied);
   end Create_Backup;

   function List_Backups (Game_Dir : String) return String_Vectors.Vector is
      use Ada.Directories;
      Root_Dir : constant String := Game_Dir & "\lunar_mods\backups";
      Raw      : String_Vectors.Vector;
      Search   : Search_Type;
      Item     : Directory_Entry_Type;
   begin
      if not Exists (Root_Dir) then
         return Raw;
      end if;

      Start_Search (Search, Root_Dir, "*", [Directory => True, others => False]);
      begin
         while More_Entries (Search) loop
            Get_Next_Entry (Search, Item);
            declare
               Name : constant String := Simple_Name (Item);
            begin
               if Name /= "." and then Name /= ".." then
                  Raw.Append (Name);
               end if;
            end;
         end loop;
         End_Search (Search);
      exception
         when others =>
            End_Search (Search);
      end;

      if Natural (Raw.Length) <= 1 then
         return Raw;
      end if;

      --  Sort descending (newest timestamp first)
      declare
         N : constant Natural := Natural (Raw.Length);
         type Str_Arr is array (Positive range <>) of Unbounded_String;
         Arr : Str_Arr (1 .. N);
         function Desc_LT (L, R : Unbounded_String) return Boolean is (L > R);
         procedure Sort_Desc is new Ada.Containers.Generic_Array_Sort
           (Index_Type => Positive, Element_Type => Unbounded_String,
            Array_Type => Str_Arr, "<" => Desc_LT);
         Sorted : String_Vectors.Vector;
      begin
         for I in 1 .. N loop
            Arr (I) := To_Unbounded_String (Raw (I));
         end loop;
         Sort_Desc (Arr);
         for I in 1 .. N loop
            Sorted.Append (To_String (Arr (I)));
         end loop;
         return Sorted;
      end;
   end List_Backups;

   procedure Restore_Backup
     (Game_Dir       : String;
      Backup_Name    : String;
      Restore_Saves  : Boolean;
      Restored_Files : out Natural)
   is
      Slot_Dir : constant String := Game_Dir & "\lunar_mods\backups\" & Backup_Name;
      Pre_Name : Unbounded_String;
      Pre_Cnt  : Natural;
   begin
      Restored_Files := 0;
      if Backup_Name'Length = 0 or else not Ada.Directories.Exists (Slot_Dir) then
         return;
      end if;

      --  Always snapshot current state before restoring so nothing can be lost
      Create_Backup (Game_Dir, "pre_restore", Pre_Name, Pre_Cnt);

      if Copy_File_Overwrite (Slot_Dir & "\lunar_mods.ini", Game_Dir & "\lunar_mods.ini") then
         Restored_Files := Restored_Files + 1;
      end if;

      if Restore_Saves then
         declare
            Save_Dir : constant String := Get_SaveData_Dir;
         begin
            if Save_Dir'Length > 0 then
               Copy_Dir_Files (Slot_Dir & "\savedata", Save_Dir, Restored_Files);
            end if;
         end;
      end if;
   end Restore_Backup;

   function Delete_Backup (Game_Dir : String; Backup_Name : String) return Boolean is
      Slot_Dir : constant String := Game_Dir & "\lunar_mods\backups\" & Backup_Name;
   begin
      if Backup_Name'Length = 0 or else not Ada.Directories.Exists (Slot_Dir) then
         return False;
      end if;
      Ada.Directories.Delete_Tree (Slot_Dir);
      return True;
   exception
      when others =>
         return False;
   end Delete_Backup;

end Lunar_Backup;
