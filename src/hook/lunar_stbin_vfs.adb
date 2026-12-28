pragma SPARK_Mode (Off);

with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with Ada.Unchecked_Conversion;
with Interfaces;              use Interfaces;
with Interfaces.C;            use Interfaces.C;
with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;
with Lunar_Types;             use Lunar_Types;
with Lunar_Config;            use Lunar_Config;
with Lunar_KTSR_Core;         use Lunar_KTSR_Core;
with Lunar_Hook_State;        use Lunar_Hook_State;

package body Lunar_Stbin_VFS is

   Max_Map_Entries : constant := 256;
   Max_Open_Handles : constant := 16;

   type Stmap_Entry is record
      Virt_Off   : Unsigned_64 := 0; --  Virtual offset of KOVS header in .ktsl2stbin
      KOVS_Size  : Unsigned_64 := 0; --  32 + Ogg file byte length
      Loop_Start : Unsigned_32 := 0;
      Ogg_Path   : Bounded_Path;
   end record;

   type Stmap_Entry_Array is array (1 .. Max_Map_Entries) of Stmap_Entry;

   type Stmap_Bank is record
      Loaded      : Boolean     := False;
      Count       : Natural     := 0;
      Total_End   : Unsigned_64 := 0;
      Entries     : Stmap_Entry_Array;
   end record;

   type Open_Stbin_Slot is record
      In_Use      : Boolean     := False;
      Handle      : Win_Handle  := Null_Handle;
      Bank_Idx    : Positive range 1 .. 2 := 1;
      Retail_Size : Unsigned_64 := 0;
      Virt_Size   : Unsigned_64 := 0;
      Cursor      : Unsigned_64 := 0;
   end record;

   Stbin_Lock     : aliased CRITICAL_SECTION_Storage := [others => 0];
   Lock_Init      : Boolean := False;
   Banks          : array (1 .. 2) of Stmap_Bank; --  1 = SOUND_DDX, 2 = SOUND_STREAM
   Slots          : array (1 .. Max_Open_Handles) of Open_Stbin_Slot;

   Orig_GetFileSizeEx    : GetFileSizeEx_Fn    := null;
   Orig_SetFilePointerEx : SetFilePointerEx_Fn := null;
   Orig_ReadFile         : ReadFile_Fn         := null;
   Orig_CloseHandle      : CloseHandle_Fn      := null;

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

   function Detect_Stbin_Bank (Path : String) return Natural is
      Low : constant String := To_Lower_ASCII (Path);
   begin
      if Ada.Strings.Fixed.Index (Low, "sound_ddx.ktsl2stbin") > 0 then
         return 1;
      elsif Ada.Strings.Fixed.Index (Low, "sound_stream.ktsl2stbin") > 0 then
         return 2;
      else
         return 0;
      end if;
   end Detect_Stbin_Bank;

   procedure Load_Stmap_Locked (Bank_Idx : Positive) is
      VFS_Str  : constant String := To_String (Get_VFS_Root);
      Map_Name : constant String :=
        (if Bank_Idx = 1 then "SOUND_DDX.stmap" else "SOUND_STREAM.stmap");
      Map_Path : constant String := VFS_Str & "\binary\sound\" & Map_Name;
      F        : Ada.Text_IO.File_Type;
   begin
      Banks (Bank_Idx).Loaded    := True;
      Banks (Bank_Idx).Count     := 0;
      Banks (Bank_Idx).Total_End := 0;

      if VFS_Str'Length = 0 or else not Ada.Directories.Exists (Map_Path) then
         return;
      end if;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Map_Path);
      begin
         while not Ada.Text_IO.End_Of_File (F)
           and then Banks (Bank_Idx).Count < Max_Map_Entries
         loop
            declare
               Line : constant String :=
                 Ada.Strings.Fixed.Trim (Ada.Text_IO.Get_Line (F), Ada.Strings.Both);
               P1, P2, P3 : Natural;
            begin
               if Line'Length > 6 and then Line (Line'First) /= '#' then
                  P1 := Ada.Strings.Fixed.Index (Line, "|");
                  P2 := (if P1 > 0 and then P1 < Line'Last
                         then Ada.Strings.Fixed.Index (Line, "|", P1 + 1) else 0);
                  P3 := (if P2 > 0 and then P2 < Line'Last
                         then Ada.Strings.Fixed.Index (Line, "|", P2 + 1) else 0);
                  if P1 > Line'First and then P2 > P1 + 1 and then P3 > P2 + 1
                    and then P3 < Line'Last
                  then
                     declare
                        VOff  : constant Unsigned_64 :=
                          Unsigned_64'Value (Line (Line'First .. P1 - 1));
                        KSz   : constant Unsigned_64 :=
                          Unsigned_64'Value (Line (P1 + 1 .. P2 - 1));
                        LoopS : constant Unsigned_32 :=
                          Unsigned_32'Value (Line (P2 + 1 .. P3 - 1));
                        OggP  : constant String := Line (P3 + 1 .. Line'Last);
                        End_P : constant Unsigned_64 := VOff + KSz;
                     begin
                        if KSz > 32 and then OggP'Length <= Max_Path_Length
                          and then Ada.Directories.Exists (OggP)
                        then
                           Banks (Bank_Idx).Count := Banks (Bank_Idx).Count + 1;
                           Banks (Bank_Idx).Entries (Banks (Bank_Idx).Count) :=
                             (Virt_Off   => VOff,
                              KOVS_Size  => KSz,
                              Loop_Start => LoopS,
                              Ogg_Path   => Make_Bounded_Path (OggP));
                           if End_P > Banks (Bank_Idx).Total_End then
                              Banks (Bank_Idx).Total_End := End_P;
                           end if;
                        end if;
                     end;
                  end if;
               end if;
            exception
               when others =>
                  null;
            end;
         end loop;
         Ada.Text_IO.Close (F);
      exception
         when others =>
            if Ada.Text_IO.Is_Open (F) then
               Ada.Text_IO.Close (F);
            end if;
      end;

      if Banks (Bank_Idx).Count > 0 then
         Log_Line ("Loaded " & Map_Name & " ("
                   & Natural'Image (Banks (Bank_Idx).Count)
                   & " virtual-appended Ogg streams, 0 MB stbin copy)");
      end if;
   end Load_Stmap_Locked;

   function Find_Slot_Locked (H : Win_Handle) return Natural is
   begin
      if H = Null_Handle or else H = INVALID_HANDLE_VALUE then
         return 0;
      end if;
      for I in Slots'Range loop
         if Slots (I).In_Use and then Slots (I).Handle = H then
            return I;
         end if;
      end loop;
      return 0;
   end Find_Slot_Locked;

   procedure Maybe_Register_Stbin_Handle
     (Orig_Path : String;
      HFile     : Win_Handle)
   is
      Cfg      : constant Mod_Config := Current_Config;
      Bank_Idx : Natural;
      Real_Sz  : aliased Integer_64 := 0;
   begin
      if not Lock_Init or else HFile = Null_Handle or else HFile = INVALID_HANDLE_VALUE then
         return;
      end if;
      if not Cfg.Enable_VFS or else not Cfg.Enable_Audio_Swaps then
         return;
      end if;

      Bank_Idx := Detect_Stbin_Bank (Orig_Path);
      if Bank_Idx = 0 then
         return;
      end if;

      if GetFileSizeEx_Sys (HFile, Real_Sz'Access) = 0 or else Real_Sz <= 0 then
         return;
      end if;

      EnterCriticalSection (Stbin_Lock'Access);
      begin
         if not Banks (Bank_Idx).Loaded then
            Load_Stmap_Locked (Bank_Idx);
         end if;

         if Banks (Bank_Idx).Count > 0 then
            declare
               Virt_End : Unsigned_64 := Unsigned_64 (Real_Sz);
            begin
               if Banks (Bank_Idx).Total_End > Virt_End then
                  Virt_End := Banks (Bank_Idx).Total_End;
               end if;
               --  Pad virtual EOF to 16-byte boundary
               if Virt_End mod 16 /= 0 then
                  Virt_End := Virt_End + (16 - (Virt_End mod 16));
               end if;

               for I in Slots'Range loop
                  if not Slots (I).In_Use then
                     Slots (I) :=
                       (In_Use      => True,
                        Handle      => HFile,
                        Bank_Idx    => Bank_Idx,
                        Retail_Size => Unsigned_64 (Real_Sz),
                        Virt_Size   => Virt_End,
                        Cursor      => 0);
                     exit;
                  end if;
               end loop;
            end;
         end if;
      exception
         when others =>
            null;
      end;
      LeaveCriticalSection (Stbin_Lock'Access);
   end Maybe_Register_Stbin_Handle;

   procedure Read_Virtual_Range
     (Bank_Idx    : Positive;
      Start_Off   : Unsigned_64;
      Dst_Buf     : Address;
      Byte_Count  : Natural)
   is
      Dst : Byte_Array (0 .. Byte_Count - 1)
        with Address => Dst_Buf, Import;
      Pos : Natural := 0;
   begin
      Dst := [others => 0];

      while Pos < Byte_Count loop
         declare
            Cur_V   : constant Unsigned_64 := Start_Off + Unsigned_64 (Pos);
            Rem_B   : constant Natural := Byte_Count - Pos;
            Matched : Boolean := False;
            Ent     : Stmap_Entry;
         begin
            --  Snapshot matching entry under lock; never hold lock across disk I/O
            EnterCriticalSection (Stbin_Lock'Access);
            for E_Idx in 1 .. Banks (Bank_Idx).Count loop
               declare
                  Cand : Stmap_Entry renames Banks (Bank_Idx).Entries (E_Idx);
               begin
                  if Cur_V >= Cand.Virt_Off and then Cur_V < Cand.Virt_Off + Cand.KOVS_Size then
                     Ent     := Cand;
                     Matched := True;
                     exit;
                  end if;
               end;
            end loop;
            LeaveCriticalSection (Stbin_Lock'Access);

            if Matched then
               declare
                  Rel_In_KOVS : constant Unsigned_64 := Cur_V - Ent.Virt_Off;
                  Avail       : constant Unsigned_64 := Ent.KOVS_Size - Rel_In_KOVS;
                  Take        : constant Natural :=
                    (if Avail < Unsigned_64 (Rem_B)
                     then Natural (Avail) else Rem_B);
                  Ogg_Len     : constant Unsigned_32 := Unsigned_32 (Ent.KOVS_Size - 32);
                  KHdr        : KOVS_Header_Buffer;
                  Local_Off   : Natural := 0;
               begin
                  Build_KOVS_Header (Ogg_Len, Ent.Loop_Start, KHdr);

                  while Local_Off < Take and then Rel_In_KOVS + Unsigned_64 (Local_Off) < 32 loop
                     Dst (Pos + Local_Off) := KHdr (Natural (Rel_In_KOVS) + Local_Off);
                     Local_Off := Local_Off + 1;
                  end loop;

                  if Local_Off < Take then
                     declare
                        Ogg_Off  : constant Integer_64 :=
                          Integer_64 (Rel_In_KOVS + Unsigned_64 (Local_Off) - 32);
                        Ogg_Want : constant Natural := Take - Local_Off;
                        W_Ogg    : constant wchar_array :=
                          To_Wide_C (To_String (Ent.Ogg_Path));
                        HOgg     : constant Win_Handle :=
                          CreateFileW_Sys
                            (W_Ogg, GENERIC_READ, FILE_SHARE_READ, Null_Address,
                             OPEN_EXISTING, 0, Null_Handle);
                        New_P    : aliased Integer_64 := 0;
                        Got_B    : aliased Win_DWORD := 0;
                        Ign_B    : Win_BOOL;
                        pragma Unreferenced (Ign_B);
                     begin
                        if HOgg /= Null_Handle and then HOgg /= INVALID_HANDLE_VALUE then
                           Ign_B := SetFilePointerEx_Sys
                             (HOgg, Ogg_Off, New_P'Access, FILE_BEGIN);
                           Ign_B := ReadFile_Sys
                             (HOgg,
                              Dst (Pos + Local_Off)'Address,
                              Win_DWORD (Ogg_Want),
                              Got_B'Access,
                              Null_Address);
                           Ign_B := CloseHandle_Sys (HOgg);

                           if Ogg_Off < 256 and then Got_B > 0 then
                              declare
                                 First_Ogg : constant Natural := Natural (Ogg_Off);
                                 Max_Xor   : constant Natural :=
                                   Natural'Min (Natural (Got_B), 256 - First_Ogg);
                              begin
                                 for X in 0 .. Max_Xor - 1 loop
                                    Dst (Pos + Local_Off + X) :=
                                      Dst (Pos + Local_Off + X)
                                      xor Unsigned_8 (First_Ogg + X);
                                 end loop;
                              end;
                           end if;
                        end if;
                     end;
                  end if;

                  Pos := Pos + Take;
               end;
            else
               Pos := Pos + 1;
            end if;
         end;
      end loop;
   end Read_Virtual_Range;

   function Hooked_GetFileSizeEx
     (HFile    : Win_Handle;
      FileSize : access Integer_64) return Win_BOOL
     with Convention => Stdcall;

   function Hooked_GetFileSizeEx
     (HFile    : Win_Handle;
      FileSize : access Integer_64) return Win_BOOL
   is
      Idx  : Natural := 0;
      VSz  : Unsigned_64 := 0;
   begin
      if Lock_Init and then FileSize /= null then
         EnterCriticalSection (Stbin_Lock'Access);
         Idx := Find_Slot_Locked (HFile);
         if Idx > 0 then
            VSz := Slots (Idx).Virt_Size;
         end if;
         LeaveCriticalSection (Stbin_Lock'Access);

         if Idx > 0 then
            FileSize.all := Integer_64 (VSz);
            return 1;
         end if;
      end if;
      return Orig_GetFileSizeEx (HFile, FileSize);
   exception
      when others =>
         return Orig_GetFileSizeEx (HFile, FileSize);
   end Hooked_GetFileSizeEx;

   function Hooked_SetFilePointerEx
     (HFile      : Win_Handle;
      DistToMove : Integer_64;
      NewFilePtr : access Integer_64;
      MoveMethod : Win_DWORD) return Win_BOOL
     with Convention => Stdcall;

   function Hooked_SetFilePointerEx
     (HFile      : Win_Handle;
      DistToMove : Integer_64;
      NewFilePtr : access Integer_64;
      MoveMethod : Win_DWORD) return Win_BOOL
   is
      Idx     : Natural := 0;
      Target  : Integer_64 := 0;
      Real_Sz : Unsigned_64 := 0;
      Ign_P   : aliased Integer_64 := 0;
      Ign_B   : Win_BOOL;
      pragma Unreferenced (Ign_B);
   begin
      if Lock_Init then
         EnterCriticalSection (Stbin_Lock'Access);
         Idx := Find_Slot_Locked (HFile);
         if Idx > 0 then
            case MoveMethod is
               when FILE_BEGIN   => Target := DistToMove;
               when FILE_CURRENT => Target := Integer_64 (Slots (Idx).Cursor) + DistToMove;
               when FILE_END     => Target := Integer_64 (Slots (Idx).Virt_Size) + DistToMove;
               when others       => Target := DistToMove;
            end case;
            if Target < 0 then
               Target := 0;
            elsif Unsigned_64 (Target) > Slots (Idx).Virt_Size then
               Target := Integer_64 (Slots (Idx).Virt_Size);
            end if;
            Slots (Idx).Cursor := Unsigned_64 (Target);
            Real_Sz := Slots (Idx).Retail_Size;
         end if;
         LeaveCriticalSection (Stbin_Lock'Access);

         if Idx > 0 then
            if Unsigned_64 (Target) < Real_Sz then
               Ign_B := Orig_SetFilePointerEx (HFile, Target, Ign_P'Access, FILE_BEGIN);
            end if;
            if NewFilePtr /= null then
               NewFilePtr.all := Target;
            end if;
            return 1;
         end if;
      end if;
      return Orig_SetFilePointerEx (HFile, DistToMove, NewFilePtr, MoveMethod);
   exception
      when others =>
         return Orig_SetFilePointerEx (HFile, DistToMove, NewFilePtr, MoveMethod);
   end Hooked_SetFilePointerEx;

   function Hooked_ReadFile
     (HFile       : Win_Handle;
      Buffer      : Address;
      BytesToRead : Win_DWORD;
      BytesRead   : access Win_DWORD;
      Overlapped  : Address) return Win_BOOL
     with Convention => Stdcall;

   function Hooked_ReadFile
     (HFile       : Win_Handle;
      Buffer      : Address;
      BytesToRead : Win_DWORD;
      BytesRead   : access Win_DWORD;
      Overlapped  : Address) return Win_BOOL
   is
      Idx     : Natural := 0;
      Cur     : Unsigned_64 := 0;
      Real_Sz : Unsigned_64 := 0;
      Virt_Sz : Unsigned_64 := 0;
      Bank_I  : Positive := 1;
   begin
      if Lock_Init and then Overlapped = Null_Address and then Buffer /= Null_Address then
         EnterCriticalSection (Stbin_Lock'Access);
         Idx := Find_Slot_Locked (HFile);
         if Idx > 0 then
            Cur     := Slots (Idx).Cursor;
            Real_Sz := Slots (Idx).Retail_Size;
            Virt_Sz := Slots (Idx).Virt_Size;
            Bank_I  := Slots (Idx).Bank_Idx;
         end if;
         LeaveCriticalSection (Stbin_Lock'Access);

         if Idx > 0 then
            if Cur >= Virt_Sz or else BytesToRead = 0 then
               if BytesRead /= null then
                  BytesRead.all := 0;
               end if;
               return 1;
            end if;

            declare
               Max_Avail : constant Unsigned_64 := Virt_Sz - Cur;
               Want_Tot  : constant Natural :=
                 (if Max_Avail < Unsigned_64 (BytesToRead)
                  then Natural (Max_Avail) else Natural (BytesToRead));
               Done_Tot  : Natural := 0;
            begin
               --  1. Retail portion (< Retail_Size)
               if Cur < Real_Sz then
                  declare
                     Real_Want : constant Natural :=
                       (if Real_Sz - Cur < Unsigned_64 (Want_Tot)
                        then Natural (Real_Sz - Cur) else Want_Tot);
                     Got_R     : aliased Win_DWORD := 0;
                     New_P     : aliased Integer_64 := 0;
                     Ok_R      : Win_BOOL;
                  begin
                     Ok_R := Orig_SetFilePointerEx (HFile, Integer_64 (Cur), New_P'Access, FILE_BEGIN);
                     Ok_R := Orig_ReadFile
                       (HFile, Buffer, Win_DWORD (Real_Want), Got_R'Access, Null_Address);
                     if Ok_R = 0 then
                        return 0;
                     end if;
                     Done_Tot := Natural (Got_R);
                  end;
               end if;

               --  2. Virtual-appended portion (>= Retail_Size)
               if Done_Tot < Want_Tot then
                  declare
                     Virt_Start : constant Unsigned_64 := Cur + Unsigned_64 (Done_Tot);
                     Virt_Want  : constant Natural := Want_Tot - Done_Tot;
                  begin
                     Read_Virtual_Range
                       (Bank_I, Virt_Start, Buffer + Storage_Offset (Done_Tot), Virt_Want);
                     Done_Tot := Done_Tot + Virt_Want;
                  end;
               end if;

               EnterCriticalSection (Stbin_Lock'Access);
               if Find_Slot_Locked (HFile) = Idx then
                  Slots (Idx).Cursor := Cur + Unsigned_64 (Done_Tot);
               end if;
               LeaveCriticalSection (Stbin_Lock'Access);

               if BytesRead /= null then
                  BytesRead.all := Win_DWORD (Done_Tot);
               end if;
               return 1;
            end;
         end if;
      end if;
      return Orig_ReadFile (HFile, Buffer, BytesToRead, BytesRead, Overlapped);
   exception
      when others =>
         return Orig_ReadFile (HFile, Buffer, BytesToRead, BytesRead, Overlapped);
   end Hooked_ReadFile;

   function Hooked_CloseHandle (HObject : Win_Handle) return Win_BOOL
     with Convention => Stdcall;

   function Hooked_CloseHandle (HObject : Win_Handle) return Win_BOOL is
      Idx : Natural;
   begin
      if Lock_Init then
         EnterCriticalSection (Stbin_Lock'Access);
         Idx := Find_Slot_Locked (HObject);
         if Idx > 0 then
            Slots (Idx).In_Use := False;
            Slots (Idx).Handle := Null_Handle;
         end if;
         LeaveCriticalSection (Stbin_Lock'Access);
      end if;
      return Orig_CloseHandle (HObject);
   exception
      when others =>
         return Orig_CloseHandle (HObject);
   end Hooked_CloseHandle;

   procedure Install_Stbin_VFS_Hooks is
      Orig_Addr : Address := Null_Address;
      function To_GFS is new Ada.Unchecked_Conversion (Address, GetFileSizeEx_Fn);
      function To_SFP is new Ada.Unchecked_Conversion (Address, SetFilePointerEx_Fn);
      function To_RF  is new Ada.Unchecked_Conversion (Address, ReadFile_Fn);
      function To_CH  is new Ada.Unchecked_Conversion (Address, CloseHandle_Fn);
   begin
      if not Lock_Init then
         InitializeCriticalSection (Stbin_Lock'Access);
         Lock_Init := True;
      end if;

      if Hook_IAT_By_Name
        ("KERNEL32.dll", "GetFileSizeEx", Hooked_GetFileSizeEx'Address, Orig_Addr)
      then
         Orig_GetFileSizeEx := To_GFS (Orig_Addr);
      end if;
      if Hook_IAT_By_Name
        ("KERNEL32.dll", "SetFilePointerEx", Hooked_SetFilePointerEx'Address, Orig_Addr)
      then
         Orig_SetFilePointerEx := To_SFP (Orig_Addr);
      end if;
      if Hook_IAT_By_Name
        ("KERNEL32.dll", "ReadFile", Hooked_ReadFile'Address, Orig_Addr)
      then
         Orig_ReadFile := To_RF (Orig_Addr);
      end if;
      if Hook_IAT_By_Name
        ("KERNEL32.dll", "CloseHandle", Hooked_CloseHandle'Address, Orig_Addr)
      then
         Orig_CloseHandle := To_CH (Orig_Addr);
      end if;

      Log_Line ("Virtual-Append .ktsl2stbin audio stream hooks installed (0 MB copy)");
   end Install_Stbin_VFS_Hooks;

end Lunar_Stbin_VFS;
