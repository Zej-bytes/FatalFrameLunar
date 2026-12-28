pragma SPARK_Mode (Off);

with Ada.Containers.Generic_Array_Sort;
with Ada.Directories;
with Ada.Strings.Fixed;
with Interfaces;      use Interfaces;
with Lunar_Types;     use Lunar_Types;
with Lunar_GMPK_Core; use Lunar_GMPK_Core;
with Lunar_File_IO;   use Lunar_File_IO;

package body Lunar_GMPK_Tool is

   function Trim_Nat (N : Natural) return String is
      S : constant String := Natural'Image (N);
   begin
      if S'Length > 0 and then S (S'First) = ' ' then
         return S (S'First + 1 .. S'Last);
      end if;
      return S;
   end Trim_Nat;

   function Zero_Pad_3 (N : Natural) return String is
      S : constant String := Trim_Nat (N);
   begin
      if S'Length = 1 then
         return "00" & S;
      elsif S'Length = 2 then
         return "0" & S;
      else
         return S;
      end if;
   end Zero_Pad_3;

   function Model_ID_From_Rel (Rel_Path : String) return String is
      Last_Sep : Natural := 0;
      Last_Dot : Natural := 0;
   begin
      for I in Rel_Path'Range loop
         if Rel_Path (I) = '\' or else Rel_Path (I) = '/' then
            Last_Sep := I;
         elsif Rel_Path (I) = '.' then
            Last_Dot := I;
         end if;
      end loop;
      declare
         Start_I : constant Positive := (if Last_Sep > 0 then Last_Sep + 1 else Rel_Path'First);
         End_I   : constant Natural  := (if Last_Dot > Start_I then Last_Dot - 1 else Rel_Path'Last);
      begin
         if End_I >= Start_I then
            return Rel_Path (Start_I .. End_I);
         end if;
         return Rel_Path;
      end;
   end Model_ID_From_Rel;

   function List_Character_GMPKs (Game_Dir : String) return String_Vectors.Vector is
      Result   : String_Vectors.Vector;
      Char_Dir : constant String := Game_Dir & "\binary\character";

      procedure Scan (Dir_Path : String; Rel_Prefix : String) is
         Search : Ada.Directories.Search_Type;
         Item   : Ada.Directories.Directory_Entry_Type;
      begin
         Ada.Directories.Start_Search (Search, Dir_Path, "*");
         while Ada.Directories.More_Entries (Search) loop
            Ada.Directories.Get_Next_Entry (Search, Item);
            declare
               Name : constant String := Ada.Directories.Simple_Name (Item);
               Full : constant String := Ada.Directories.Full_Name (Item);
               Rel  : constant String :=
                 (if Rel_Prefix'Length = 0 then Name else Rel_Prefix & "\" & Name);
            begin
               if Name /= "." and then Name /= ".." then
                  case Ada.Directories.Kind (Item) is
                     when Ada.Directories.Directory =>
                        Scan (Full, Rel);
                     when Ada.Directories.Ordinary_File =>
                        if Name'Length > 5
                          and then Name (Name'Last - 4 .. Name'Last) = ".gmpk"
                        then
                           Result.Append (Rel);
                        end if;
                     when others =>
                        null;
                  end case;
               end if;
            end;
         end loop;
         Ada.Directories.End_Search (Search);
      exception
         when others =>
            null;
      end Scan;

      type Str_Array is array (Positive range <>) of Unbounded_String;
      procedure Sort_Strings is new Ada.Containers.Generic_Array_Sort
        (Index_Type => Positive, Element_Type => Unbounded_String, Array_Type => Str_Array);
   begin
      if Ada.Directories.Exists (Char_Dir) then
         Scan (Char_Dir, "");
      end if;

      if not Result.Is_Empty then
         declare
            Arr : Str_Array (1 .. Natural (Result.Length));
         begin
            for I in Arr'Range loop
               Arr (I) := To_Unbounded_String (Result (I));
            end loop;
            Sort_Strings (Arr);
            Result.Clear;
            for I in Arr'Range loop
               Result.Append (To_String (Arr (I)));
            end loop;
         end;
      end if;
      return Result;
   end List_Character_GMPKs;

   --  Extract human-readable NameMap part labels from the GMPK header (0 .. Header_Size - 1).
   function Extract_NameMap_Labels
     (Buf : Byte_Array;
      Hdr : GMPK_Header) return String_Vectors.Vector
   is
      Labels : String_Vectors.Vector;
      Lim    : constant Natural :=
        (if Hdr.Header_Size <= Buf'Last then Hdr.Header_Size else Buf'Last);
      Pos    : Natural := 0;
   begin
      --  Locate "NameMap\0" inside header
      while Pos + 8 < Lim loop
         if Buf (Pos) = Character'Pos ('N')
           and then Buf (Pos + 1) = Character'Pos ('a')
           and then Buf (Pos + 2) = Character'Pos ('m')
           and then Buf (Pos + 3) = Character'Pos ('e')
           and then Buf (Pos + 4) = Character'Pos ('M')
           and then Buf (Pos + 5) = Character'Pos ('a')
           and then Buf (Pos + 6) = Character'Pos ('p')
           and then Buf (Pos + 7) = 0
         then
            exit;
         end if;
         Pos := Pos + 1;
      end loop;

      if Pos + 16 >= Lim then
         return Labels;
      end if;

      --  Scan length-prefixed printable ASCII tokens in NameMap tail
      --  (skipping prefix tokens ending in '_' like "H_RUK_A_")
      declare
         I : Natural := Pos + 16;
      begin
         while I + 2 < Lim loop
            declare
               Len : constant Natural := Natural (Buf (I));
            begin
               if Len >= 4 and then Len <= 32 and then I + Len < Lim then
                  declare
                     All_Print : Boolean := True;
                     S         : String (1 .. Len);
                  begin
                     for K in 1 .. Len loop
                        declare
                           C : constant Unsigned_8 := Buf (I + K);
                        begin
                           if not ((C >= Character'Pos ('A') and then C <= Character'Pos ('Z'))
                                   or else (C >= Character'Pos ('a') and then C <= Character'Pos ('z'))
                                   or else (C >= Character'Pos ('0') and then C <= Character'Pos ('9'))
                                   or else C = Character'Pos ('_'))
                           then
                              All_Print := False;
                              exit;
                           end if;
                           S (K) := Character'Val (C);
                        end;
                     end loop;

                     if All_Print and then S (S'Last) /= '_'
                       and then S /= "NameMap" and then S /= "1DIN"
                     then
                        Labels.Append (S);
                        I := I + Len + 1;
                     else
                        I := I + 1;
                     end if;
                  end;
               else
                  I := I + 1;
               end if;
            end;
         end loop;
      end;

      return Labels;
   end Extract_NameMap_Labels;

   function Inspect_GMPK_Submeshes (GMPK_Path : String) return Submesh_Vectors.Vector is
      Result    : Submesh_Vectors.Vector;
      Buf       : Byte_Array_Access := Read_All_Bytes (GMPK_Path);
      Hdr       : GMPK_Header;
      Valid     : Boolean;
      Labels    : String_Vectors.Vector;
      Part_Idx  : Natural := 0;
   begin
      if Buf = null then
         return Result;
      end if;

      Parse_GMPK_Header (Buf.all, Hdr, Valid);
      if Valid then
         Labels := Extract_NameMap_Labels (Buf.all, Hdr);

         for E_Idx in 0 .. Hdr.Entry_Count - 1 loop
            declare
               Ent   : GMPK_Entry;
               E_Ok  : Boolean;
               T_Off : Natural;
               Cnt   : Natural;
               Strd  : Natural;
               Found : Boolean;
            begin
               Read_GMPK_Entry (Buf.all, Hdr, E_Idx, Ent, E_Ok);
               if E_Ok and then Ent.Size >= 32
                 and then Read_U32_LE (Buf.all, Ent.File_Offset) = Magic_G1M
               then
                  Find_G1MG_Submesh_Table
                    (Buf.all, Ent.File_Offset, Ent.Size, T_Off, Cnt, Strd, Found);
                  if Found and then Cnt > 0 then
                     Part_Idx := Part_Idx + 1;
                     declare
                        PName : constant String :=
                          (if Part_Idx <= Natural (Labels.Length)
                           then Labels (Part_Idx)
                           else "part_" & Trim_Nat (Part_Idx));
                     begin
                        for S_Idx in 0 .. Cnt - 1 loop
                           declare
                              Rec_Off  : constant Natural := T_Off + S_Idx * Strd;
                              Mat_Idx  : constant Natural :=
                                Natural (Read_U32_LE (Buf.all, Rec_Off + 20));
                              Idx_Cnt  : constant Natural :=
                                Natural (Read_U32_LE (Buf.all, Rec_Off + 52));
                              Desc     : Submesh_Desc;
                           begin
                              Desc.G1M_Entry    := E_Idx;
                              Desc.Sub_Index    := S_Idx;
                              Desc.Part_Name    := To_Unbounded_String (PName);
                              Desc.Tri_Count    := Idx_Cnt / 3;
                              Desc.Material_Idx := Mat_Idx;
                              Desc.Key          :=
                                To_Unbounded_String (Trim_Nat (E_Idx) & ":" & Trim_Nat (S_Idx));
                              Result.Append (Desc);
                           end;
                        end loop;
                     end;
                  end if;
               end if;
            end;
         end loop;
      end if;

      Free_Bytes (Buf);
      return Result;
   exception
      when others =>
         Free_Bytes (Buf);
         return Result;
   end Inspect_GMPK_Submeshes;

   function Count_GMPK_Textures (GMPK_Path : String) return Natural is
      Buf   : Byte_Array_Access := Read_All_Bytes (GMPK_Path);
      Hdr   : GMPK_Header;
      Valid : Boolean;
      Count : Natural := 0;
   begin
      if Buf = null then
         return 0;
      end if;

      Parse_GMPK_Header (Buf.all, Hdr, Valid);
      if Valid then
         for E_Idx in 0 .. Hdr.Entry_Count - 1 loop
            declare
               Ent   : GMPK_Entry;
               E_Ok  : Boolean;
               THdr  : G1T_Header;
               T_Ok  : Boolean;
            begin
               Read_GMPK_Entry (Buf.all, Hdr, E_Idx, Ent, E_Ok);
               if E_Ok and then Ent.Size >= 24
                 and then Read_U32_LE (Buf.all, Ent.File_Offset) = Magic_G1T
               then
                  Parse_G1T_Header (Buf.all, Ent.File_Offset, Ent.Size, THdr, T_Ok);
                  if T_Ok then
                     Count := THdr.Tex_Count;
                     exit;
                  end if;
               end if;
            end;
         end loop;
      end if;

      Free_Bytes (Buf);
      return Count;
   exception
      when others =>
         Free_Bytes (Buf);
         return 0;
   end Count_GMPK_Textures;

   procedure Extract_GMPK_Textures
     (GMPK_Path : String;
      Out_Dir   : String;
      Extracted : out Natural)
   is
      Buf   : Byte_Array_Access := Read_All_Bytes (GMPK_Path);
      Hdr   : GMPK_Header;
      Valid : Boolean;
   begin
      Extracted := 0;
      if Buf = null then
         return;
      end if;

      Parse_GMPK_Header (Buf.all, Hdr, Valid);
      if not Valid then
         Free_Bytes (Buf);
         return;
      end if;

      Ensure_Directory (Out_Dir);

      for E_Idx in 0 .. Hdr.Entry_Count - 1 loop
         declare
            Ent  : GMPK_Entry;
            E_Ok : Boolean;
            THdr : G1T_Header;
            T_Ok : Boolean;
         begin
            Read_GMPK_Entry (Buf.all, Hdr, E_Idx, Ent, E_Ok);
            if E_Ok and then Ent.Size >= 24
              and then Read_U32_LE (Buf.all, Ent.File_Offset) = Magic_G1T
            then
               Parse_G1T_Header (Buf.all, Ent.File_Offset, Ent.Size, THdr, T_Ok);
               if T_Ok then
                  for T_Idx in 0 .. THdr.Tex_Count - 1 loop
                     declare
                        Info : G1T_Tex_Info;
                        I_Ok : Boolean;
                        DHdr : DDS_Header_Buffer;
                        DLen : Natural;
                     begin
                        Parse_G1T_Tex_Info
                          (Buf.all, Ent.File_Offset, Ent.Size, THdr, T_Idx, Info, I_Ok);
                        if I_Ok and then Info.Fmt /= G1T_Unknown and then Info.Data_Size > 0 then
                           Build_DDS_Header
                             (Info.Width, Info.Height, Info.Mip_Count, Info.Fmt, DHdr, DLen);
                           declare
                              Out_Buf : Byte_Array_Access :=
                                new Byte_Array (0 .. DLen + Info.Data_Size - 1);
                              Out_Path : constant String :=
                                Out_Dir & "\tex_" & Zero_Pad_3 (T_Idx) & ".dds";
                           begin
                              Out_Buf (0 .. DLen - 1) := DHdr (0 .. DLen - 1);
                              Out_Buf (DLen .. DLen + Info.Data_Size - 1) :=
                                Buf (Info.Data_Off .. Info.Data_Off + Info.Data_Size - 1);
                              Write_All_Bytes (Out_Path, Out_Buf.all);
                              Free_Bytes (Out_Buf);
                              Extracted := Extracted + 1;
                           exception
                              when others =>
                                 Free_Bytes (Out_Buf);
                           end;
                        end if;
                     end;
                  end loop;
                  exit;
               end if;
            end if;
         end;
      end loop;

      Free_Bytes (Buf);
   exception
      when others =>
         Free_Bytes (Buf);
   end Extract_GMPK_Textures;

   function Contains_Key (Vec : String_Vectors.Vector; K : String) return Boolean is
   begin
      for S of Vec loop
         if S = K then
            return True;
         end if;
      end loop;
      return False;
   end Contains_Key;

   procedure Split_CSV (S : String; Out_Vec : in out String_Vectors.Vector) is
      Pos : Positive := S'First;
   begin
      while Pos <= S'Last loop
         declare
            End_P : Natural := Pos;
         begin
            while End_P <= S'Last and then S (End_P) /= ',' loop
               End_P := End_P + 1;
            end loop;
            declare
               Tok : constant String :=
                 Ada.Strings.Fixed.Trim (S (Pos .. End_P - 1), Ada.Strings.Both);
            begin
               if Tok'Length > 0 and then not Contains_Key (Out_Vec, Tok) then
                  Out_Vec.Append (Tok);
               end if;
            end;
            Pos := End_P + 1;
         end;
      end loop;
   end Split_CSV;

   function Load_Hidden_Submeshes
     (Rules_Path : String;
      Model_ID   : String) return String_Vectors.Vector
   is
      Result  : String_Vectors.Vector;
      Content : constant String := Read_Text_File (Rules_Path);
      In_Sec  : Boolean := False;
      Pos     : Positive := 1;
   begin
      if Content'Length = 0 then
         return Result;
      end if;

      while Pos <= Content'Last loop
         declare
            End_P : Natural := Pos;
         begin
            while End_P <= Content'Last
              and then Content (End_P) /= ASCII.LF
              and then Content (End_P) /= ASCII.CR
            loop
               End_P := End_P + 1;
            end loop;

            declare
               Line : constant String :=
                 Ada.Strings.Fixed.Trim (Content (Pos .. End_P - 1), Ada.Strings.Both);
            begin
               if Line'Length >= 3 and then Line (Line'First) = '['
                 and then Line (Line'Last) = ']'
               then
                  In_Sec := (Line (Line'First + 1 .. Line'Last - 1) = Model_ID);
               elsif In_Sec and then Line'Length > 5
                 and then Line (Line'First .. Line'First + 4) = "Hide="
               then
                  Split_CSV (Line (Line'First + 5 .. Line'Last), Result);
               end if;
            end;

            Pos := End_P + 1;
         end;
      end loop;

      return Result;
   end Load_Hidden_Submeshes;

   procedure Save_Hidden_Submeshes
     (Rules_Path  : String;
      Model_ID    : String;
      Hidden_Keys : String_Vectors.Vector)
   is
      Old_Text : constant String := Read_Text_File (Rules_Path);
      Out_Text : Unbounded_String;
      Skip_Sec : Boolean := False;
      Pos      : Positive := 1;
   begin
      --  Copy all existing sections except Model_ID
      while Pos <= Old_Text'Last loop
         declare
            End_P : Natural := Pos;
         begin
            while End_P <= Old_Text'Last
              and then Old_Text (End_P) /= ASCII.LF
              and then Old_Text (End_P) /= ASCII.CR
            loop
               End_P := End_P + 1;
            end loop;

            declare
               Line : constant String :=
                 Ada.Strings.Fixed.Trim (Old_Text (Pos .. End_P - 1), Ada.Strings.Both);
            begin
               if Line'Length >= 3 and then Line (Line'First) = '['
                 and then Line (Line'Last) = ']'
               then
                  Skip_Sec := (Line (Line'First + 1 .. Line'Last - 1) = Model_ID);
               end if;
               if not Skip_Sec and then Line'Length > 0 then
                  Append (Out_Text, Line & ASCII.LF);
               end if;
            end;

            Pos := End_P + 1;
         end;
      end loop;

      --  Append updated [Model_ID] section if any sub-meshes are hidden
      if not Hidden_Keys.Is_Empty then
         Append (Out_Text, "[" & Model_ID & "]" & ASCII.LF & "Hide=");
         for I in 1 .. Natural (Hidden_Keys.Length) loop
            if I > 1 then
               Append (Out_Text, ",");
            end if;
            Append (Out_Text, Hidden_Keys (I));
         end loop;
         Append (Out_Text, "" & ASCII.LF);
      end if;

      Ensure_Parent_Directory (Rules_Path);
      Write_Text_File (Rules_Path, To_String (Out_Text));
   end Save_Hidden_Submeshes;

   procedure Build_Patched_GMPK
     (Src_GMPK          : String;
      Dst_GMPK          : String;
      Hidden_Keys       : String_Vectors.Vector;
      Custom_Tex_Dir    : String;
      Hidden_Applied    : out Natural;
      Textures_Replaced : out Natural)
   is
      Buf      : Byte_Array_Access := Read_All_Bytes (Src_GMPK);
      Hdr      : GMPK_Header;
      Valid    : Boolean;
      G1T_EIdx : Integer := -1;
      G1T_Ent  : GMPK_Entry;
      THdr     : G1T_Header;
      T_Valid  : Boolean := False;
      New_G1T  : Byte_Array_Access := null;
   begin
      Hidden_Applied    := 0;
      Textures_Replaced := 0;
      if Buf = null then
         return;
      end if;

      Parse_GMPK_Header (Buf.all, Hdr, Valid);
      if not Valid then
         Free_Bytes (Buf);
         return;
      end if;

      --  Step 1: Hide requested G1MG sub-meshes in-place (Index_Count := 0)
      for E_Idx in 0 .. Hdr.Entry_Count - 1 loop
         declare
            Ent   : GMPK_Entry;
            E_Ok  : Boolean;
            T_Off : Natural;
            Cnt   : Natural;
            Strd  : Natural;
            Found : Boolean;
         begin
            Read_GMPK_Entry (Buf.all, Hdr, E_Idx, Ent, E_Ok);
            if E_Ok and then Ent.Size >= 24 then
               declare
                  Mag : constant Unsigned_32 := Read_U32_LE (Buf.all, Ent.File_Offset);
               begin
                  if Mag = Magic_G1M and then not Hidden_Keys.Is_Empty then
                     Find_G1MG_Submesh_Table
                       (Buf.all, Ent.File_Offset, Ent.Size, T_Off, Cnt, Strd, Found);
                     if Found then
                        for S_Idx in 0 .. Cnt - 1 loop
                           declare
                              Key_S : constant String :=
                                Trim_Nat (E_Idx) & ":" & Trim_Nat (S_Idx);
                           begin
                              if Contains_Key (Hidden_Keys, Key_S) then
                                 Write_U32_LE (Buf.all, T_Off + S_Idx * Strd + 52, 0);
                                 Hidden_Applied := Hidden_Applied + 1;
                              end if;
                           end;
                        end loop;
                     end if;
                  elsif Mag = Magic_G1T and then G1T_EIdx < 0 then
                     Parse_G1T_Header (Buf.all, Ent.File_Offset, Ent.Size, THdr, T_Valid);
                     if T_Valid then
                        G1T_EIdx := E_Idx;
                        G1T_Ent  := Ent;
                     end if;
                  end if;
               end;
            end if;
         end;
      end loop;

      --  Step 2: Full G1T repacking if any custom tex_NNN.dds files exist
      if G1T_EIdx >= 0 and then T_Valid
        and then Custom_Tex_Dir'Length > 0
        and then Ada.Directories.Exists (Custom_Tex_Dir)
      then
         declare
            type Tex_Slot_Array is array (0 .. THdr.Tex_Count - 1) of Byte_Array_Access;
            type Info_Array is array (0 .. THdr.Tex_Count - 1) of DDS_Header_Info;
            DDS_Files : Tex_Slot_Array := [others => null];
            DDS_Infos : Info_Array;
            Orig_Info : array (0 .. THdr.Tex_Count - 1) of G1T_Tex_Info;
            Orig_Ok   : array (0 .. THdr.Tex_Count - 1) of Boolean := [others => False];
            New_Total : Natural := THdr.Table_Off + THdr.Tex_Count * 4;
         begin
            for T_Idx in 0 .. THdr.Tex_Count - 1 loop
               Parse_G1T_Tex_Info
                 (Buf.all, G1T_Ent.File_Offset, G1T_Ent.Size, THdr,
                  T_Idx, Orig_Info (T_Idx), Orig_Ok (T_Idx));
               declare
                  Cand : constant String :=
                    Custom_Tex_Dir & "\tex_" & Zero_Pad_3 (T_Idx) & ".dds";
                  Raw  : Byte_Array_Access := null;
                  D_Ok : Boolean := False;
               begin
                  if Orig_Ok (T_Idx) and then Ada.Directories.Exists (Cand) then
                     Raw := Read_All_Bytes (Cand);
                     if Raw /= null then
                        Parse_DDS_Header (Raw.all, DDS_Infos (T_Idx), D_Ok);
                        if D_Ok then
                           DDS_Files (T_Idx) := Raw;
                           Textures_Replaced := Textures_Replaced + 1;
                        else
                           Free_Bytes (Raw);
                        end if;
                     end if;
                  end if;
               end;

               if DDS_Files (T_Idx) /= null then
                  New_Total := New_Total + Orig_Info (T_Idx).Header_Size
                               + DDS_Infos (T_Idx).Expected_Bytes;
               elsif Orig_Ok (T_Idx) then
                  New_Total := New_Total + Orig_Info (T_Idx).Header_Size
                               + Orig_Info (T_Idx).Data_Size;
               end if;
            end loop;

            if Textures_Replaced > 0 then
               declare
                  Cur_Off : Natural := THdr.Table_Off + THdr.Tex_Count * 4;
               begin
                  New_G1T := new Byte_Array (0 .. New_Total - 1);
                  New_G1T.all := [others => 0];
                  --  Copy original G1T header prefix up to Table_Off
                  New_G1T (0 .. THdr.Table_Off - 1) :=
                    Buf (G1T_Ent.File_Offset .. G1T_Ent.File_Offset + THdr.Table_Off - 1);
                  Write_U32_LE (New_G1T.all, 8, Unsigned_32 (New_Total));

                  for T_Idx in 0 .. THdr.Tex_Count - 1 loop
                     Write_U32_LE
                       (New_G1T.all, THdr.Table_Off + T_Idx * 4,
                        Unsigned_32 (Cur_Off - THdr.Table_Off));

                     if Orig_Ok (T_Idx) then
                        declare
                           HSz : constant Natural := Orig_Info (T_Idx).Header_Size;
                           HOf : constant Natural := Orig_Info (T_Idx).Header_Off;
                        begin
                           --  Copy original texture header + extended metadata bytes
                           New_G1T (Cur_Off .. Cur_Off + HSz - 1) :=
                             Buf (HOf .. HOf + HSz - 1);

                           if DDS_Files (T_Idx) /= null then
                              declare
                                 DI   : constant DDS_Header_Info := DDS_Infos (T_Idx);
                                 Low0 : constant Unsigned_8 := New_G1T (Cur_Off) and 16#0F#;
                                 LogW : constant Unsigned_8 := Unsigned_8 (Log2_Dim (DI.Width));
                                 LogH : constant Unsigned_8 := Unsigned_8 (Log2_Dim (DI.Height));
                              begin
                                 New_G1T (Cur_Off)     := Shift_Left (Unsigned_8 (DI.Mip_Count), 4) or Low0;
                                 New_G1T (Cur_Off + 1) := Encode_G1T_Format (DI.Fmt);
                                 New_G1T (Cur_Off + 2) := Shift_Left (LogH, 4) or LogW;
                                 New_G1T (Cur_Off + HSz .. Cur_Off + HSz + DI.Expected_Bytes - 1) :=
                                   DDS_Files (T_Idx) (DI.Data_Offset .. DI.Data_Offset + DI.Expected_Bytes - 1);
                                 Cur_Off := Cur_Off + HSz + DI.Expected_Bytes;
                              end;
                           else
                              declare
                                 DSz : constant Natural := Orig_Info (T_Idx).Data_Size;
                                 DOf : constant Natural := Orig_Info (T_Idx).Data_Off;
                              begin
                                 if DSz > 0 then
                                    New_G1T (Cur_Off + HSz .. Cur_Off + HSz + DSz - 1) :=
                                      Buf (DOf .. DOf + DSz - 1);
                                 end if;
                                 Cur_Off := Cur_Off + HSz + DSz;
                              end;
                           end if;
                        end;
                     end if;
                  end loop;
               end;
            end if;

            for T_Idx in 0 .. THdr.Tex_Count - 1 loop
               if DDS_Files (T_Idx) /= null then
                  Free_Bytes (DDS_Files (T_Idx));
               end if;
            end loop;
         exception
            when others =>
               for T_Idx in 0 .. THdr.Tex_Count - 1 loop
                  if DDS_Files (T_Idx) /= null then
                     Free_Bytes (DDS_Files (T_Idx));
                  end if;
               end loop;
               raise;
         end;
      end if;

      --  Step 3: Write final GMPK (repacked if New_G1T /= null, or in-place submesh buffer)
      if Hidden_Applied > 0 or else Textures_Replaced > 0 then
         Ensure_Parent_Directory (Dst_GMPK);
         if New_G1T = null then
            Write_All_Bytes (Dst_GMPK, Buf.all);
         else
            declare
               Table_Len : constant Natural := (Hdr.Entry_Count + 1) * 8;
               First_Rel : constant Natural := Align_Up_16 (Table_Len);
               Cur_Rel   : Natural := First_Rel;
               Entries   : array (0 .. Hdr.Entry_Count - 1) of GMPK_Entry;
               New_Rels  : array (0 .. Hdr.Entry_Count - 1) of Natural := [others => 0];
               New_Sizes : array (0 .. Hdr.Entry_Count - 1) of Natural := [others => 0];
               E_Ok      : Boolean;
            begin
               for E_Idx in 0 .. Hdr.Entry_Count - 1 loop
                  Read_GMPK_Entry (Buf.all, Hdr, E_Idx, Entries (E_Idx), E_Ok);
                  New_Rels (E_Idx) := Cur_Rel;
                  if E_Idx = G1T_EIdx then
                     New_Sizes (E_Idx) := New_G1T'Length;
                  else
                     New_Sizes (E_Idx) := Entries (E_Idx).Size;
                  end if;
                  Cur_Rel := Align_Up_16 (Cur_Rel + New_Sizes (E_Idx));
               end loop;

               declare
                  Final_Sz  : constant Natural := Hdr.Header_Size + Cur_Rel;
                  Final_Buf : Byte_Array_Access := new Byte_Array (0 .. Final_Sz - 1);
               begin
                  Final_Buf.all := [others => 0];
                  --  Copy GMPK1.1 header + EntryMap + NameMap untouched
                  Final_Buf (0 .. Hdr.Header_Size - 1) := Buf (0 .. Hdr.Header_Size - 1);

                  --  Write updated offset/size table + sentinel
                  for E_Idx in 0 .. Hdr.Entry_Count - 1 loop
                     Write_U32_LE
                       (Final_Buf.all, Hdr.Header_Size + E_Idx * 8,
                        Unsigned_32 (New_Rels (E_Idx)));
                     Write_U32_LE
                       (Final_Buf.all, Hdr.Header_Size + E_Idx * 8 + 4,
                        Unsigned_32 (New_Sizes (E_Idx)));

                     declare
                        Dst_Off : constant Natural := Hdr.Header_Size + New_Rels (E_Idx);
                        Sz      : constant Natural := New_Sizes (E_Idx);
                     begin
                        if E_Idx = G1T_EIdx then
                           Final_Buf (Dst_Off .. Dst_Off + Sz - 1) := New_G1T.all;
                        elsif Sz > 0 then
                           Final_Buf (Dst_Off .. Dst_Off + Sz - 1) :=
                             Buf (Entries (E_Idx).File_Offset .. Entries (E_Idx).File_Offset + Sz - 1);
                        end if;
                     end;
                  end loop;

                  Write_U32_LE
                    (Final_Buf.all, Hdr.Header_Size + Hdr.Entry_Count * 8,
                     Unsigned_32 (Cur_Rel));
                  Write_U32_LE
                    (Final_Buf.all, Hdr.Header_Size + Hdr.Entry_Count * 8 + 4, 0);

                  Write_All_Bytes (Dst_GMPK, Final_Buf.all);
                  Free_Bytes (Final_Buf);
               exception
                  when others =>
                     Free_Bytes (Final_Buf);
                     raise;
               end;
            end;
         end if;
      end if;

      Free_Bytes (New_G1T);
      Free_Bytes (Buf);
   exception
      when others =>
         Free_Bytes (New_G1T);
         Free_Bytes (Buf);
   end Build_Patched_GMPK;

   function Dir_Has_DDS_Files (Dir_Path : String) return Boolean is
      Search : Ada.Directories.Search_Type;
      Item   : Ada.Directories.Directory_Entry_Type;
      Found  : Boolean := False;
   begin
      if not Ada.Directories.Exists (Dir_Path) then
         return False;
      end if;
      Ada.Directories.Start_Search (Search, Dir_Path, "*.dds");
      if Ada.Directories.More_Entries (Search) then
         Ada.Directories.Get_Next_Entry (Search, Item);
         Found := True;
      end if;
      Ada.Directories.End_Search (Search);
      return Found;
   exception
      when others =>
         return False;
   end Dir_Has_DDS_Files;

   procedure Sync_All_GMPK_Overrides
     (Game_Dir        : String;
      VFS_Root        : String;
      Cfg             : Mod_Config;
      Models_Patched  : out Natural;
      Submeshes_Hid   : out Natural;
      Textures_Packed : out Natural)
   is
      Rules_Path : constant String := Game_Dir & "\lunar_mods\mesh_rules.ini";
      Tex_Root   : constant String := Game_Dir & "\lunar_mods\custom_textures";
      Models     : constant String_Vectors.Vector := List_Character_GMPKs (Game_Dir);
   begin
      Models_Patched  := 0;
      Submeshes_Hid   := 0;
      Textures_Packed := 0;

      for Rel of Models loop
         declare
            Model_ID : constant String := Model_ID_From_Rel (Rel);
            Src_Path : constant String := Game_Dir & "\binary\character\" & Rel;
            Dst_Path : constant String := VFS_Root & "\binary\character\" & Rel;
            Tex_Dir  : constant String := Tex_Root & "\" & Model_ID;
            Hidden   : String_Vectors.Vector;
            Has_Tex  : Boolean := False;
            H_Cnt    : Natural := 0;
            T_Cnt    : Natural := 0;
         begin
            if Cfg.Enable_VFS and then Cfg.Enable_Mesh_Overrides then
               Hidden  := Load_Hidden_Submeshes (Rules_Path, Model_ID);
               Has_Tex := Dir_Has_DDS_Files (Tex_Dir);
            end if;

            if not Hidden.Is_Empty or else Has_Tex then
               Build_Patched_GMPK
                 (Src_Path, Dst_Path, Hidden, Tex_Dir, H_Cnt, T_Cnt);
               if H_Cnt > 0 or else T_Cnt > 0 then
                  Models_Patched  := Models_Patched + 1;
                  Submeshes_Hid   := Submeshes_Hid + H_Cnt;
                  Textures_Packed := Textures_Packed + T_Cnt;
               else
                  Delete_If_Exists (Dst_Path);
               end if;
            else
               Delete_If_Exists (Dst_Path);
            end if;
         end;
      end loop;
   end Sync_All_GMPK_Overrides;

end Lunar_GMPK_Tool;
