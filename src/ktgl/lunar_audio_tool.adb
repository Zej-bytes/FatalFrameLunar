pragma SPARK_Mode (Off);

with Ada.Directories;
with Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Strings.Fixed;
with Lunar_Types;     use Lunar_Types;
with Lunar_KTSR_Core; use Lunar_KTSR_Core;

package body Lunar_Audio_Tool is

   function Trim_Nat (N : Natural) return String is
      S : constant String := Natural'Image (N);
   begin
      if S'Length > 0 and then S (S'First) = ' ' then
         return S (S'First + 1 .. S'Last);
      end if;
      return S;
   end Trim_Nat;

   function Zero_Pad_4 (N : Natural) return String is
      S : constant String := Trim_Nat (N);
   begin
      if S'Length = 1 then
         return "000" & S;
      elsif S'Length = 2 then
         return "00" & S;
      elsif S'Length = 3 then
         return "0" & S;
      else
         return S;
      end if;
   end Zero_Pad_4;

   function Hex32_Str (V : Unsigned_32) return String is
      Hex : constant String (1 .. 16) := "0123456789ABCDEF";
      Res : String (1 .. 8) := "00000000";
      Cur : Unsigned_32 := V;
   begin
      for I in reverse 1 .. 8 loop
         Res (I) := Hex (Integer (Cur and 16#F#) + 1);
         Cur := Shift_Right (Cur, 4);
      end loop;
      return Res;
   end Hex32_Str;

   function Bank_Stem (B : Audio_Bank_Kind) return String is
   begin
      case B is
         when Bank_DDX_BGM      => return "SOUND_DDX";
         when Bank_Stream_Voice => return "SOUND_STREAM";
         when Bank_SFX1         => return "SOUND_SFX1";
         when Bank_SFX2         => return "SOUND_SFX2";
         when Bank_SFX3         => return "SOUND_SFX3";
         when Bank_SFX4         => return "SOUND_SFX4";
         when Bank_SFX5         => return "SOUND_SFX5";
      end case;
   end Bank_Stem;

   function Bank_Display_Name (B : Audio_Bank_Kind) return String is
   begin
      case B is
         when Bank_DDX_BGM      => return "SOUND_DDX  (BGM & Ambient Streams - .ogg)";
         when Bank_Stream_Voice => return "SOUND_STREAM  (Voices & Cutscene Streams - .ogg)";
         when Bank_SFX1         => return "SOUND_SFX1  (Resident SFX Bank 1 - .wav)";
         when Bank_SFX2         => return "SOUND_SFX2  (Resident SFX Bank 2 - .wav)";
         when Bank_SFX3         => return "SOUND_SFX3  (Resident SFX Bank 3 - .wav)";
         when Bank_SFX4         => return "SOUND_SFX4  (Resident SFX Bank 4 - .wav)";
         when Bank_SFX5         => return "SOUND_SFX5  (Resident SFX Bank 5 - .wav)";
      end case;
   end Bank_Display_Name;

   function Bank_Is_Stream (B : Audio_Bank_Kind) return Boolean is
     (B = Bank_DDX_BGM or else B = Bank_Stream_Voice);

   function Parse_Bank_Name (S : String; B : out Audio_Bank_Kind) return Boolean is
      Up : String := S;
   begin
      for I in Up'Range loop
         if Up (I) in 'a' .. 'z' then
            Up (I) := Character'Val (Character'Pos (Up (I)) - 32);
         end if;
      end loop;
      if Up = "SOUND_DDX" or else Up = "DDX" or else Up = "BGM" then
         B := Bank_DDX_BGM; return True;
      elsif Up = "SOUND_STREAM" or else Up = "STREAM" or else Up = "VOICE" then
         B := Bank_Stream_Voice; return True;
      elsif Up = "SOUND_SFX1" or else Up = "SFX1" then
         B := Bank_SFX1; return True;
      elsif Up = "SOUND_SFX2" or else Up = "SFX2" then
         B := Bank_SFX2; return True;
      elsif Up = "SOUND_SFX3" or else Up = "SFX3" then
         B := Bank_SFX3; return True;
      elsif Up = "SOUND_SFX4" or else Up = "SFX4" then
         B := Bank_SFX4; return True;
      elsif Up = "SOUND_SFX5" or else Up = "SFX5" then
         B := Bank_SFX5; return True;
      else
         B := Bank_DDX_BGM;
         return False;
      end if;
   end Parse_Bank_Name;

   function Find_Custom_Audio_File
     (Game_Dir  : String;
      Bank      : Audio_Bank_Kind;
      Track_Idx : Natural;
      UID       : Unsigned_32) return String
   is
      Ext  : constant String := (if Bank_Is_Stream (Bank) then ".ogg" else ".wav");
      Dir  : constant String := Game_Dir & "\lunar_mods\custom_audio\" & Bank_Stem (Bank);
      HexU : constant String := Hex32_Str (UID);
      C1   : constant String := Dir & "\" & Zero_Pad_4 (Track_Idx) & "_" & HexU & Ext;
      C2   : constant String := Dir & "\" & HexU & Ext;
      C3   : constant String := Dir & "\0x" & HexU & Ext;
   begin
      if Ada.Directories.Exists (C1) then
         return C1;
      elsif Ada.Directories.Exists (C2) then
         return C2;
      elsif Ada.Directories.Exists (C3) then
         return C3;
      else
         return "";
      end if;
   end Find_Custom_Audio_File;

   --  Read an arbitrary byte range from a large file (e.g., 724 MB .ktsl2stbin)
   --  using 64 KB chunked streaming with zero full-file allocation.
   function Read_File_Slice
     (Path   : String;
      Offset : Unsigned_64;
      Length : Natural) return Byte_Array_Access
   is
      use Ada.Streams;
      use Ada.Streams.Stream_IO;
      Chunk_Size : constant := 65_536;
      F          : File_Type;
      Res        : Byte_Array_Access := null;
   begin
      if Length = 0 or else Length > 256_000_000
        or else not Ada.Directories.Exists (Path)
      then
         return null;
      end if;

      Res := new Byte_Array (0 .. Length - 1);
      Open (F, In_File, Path);
      begin
         Set_Index (F, Positive_Count (Offset + 1));
         declare
            Chunk  : Stream_Element_Array (1 .. Chunk_Size);
            Last   : Stream_Element_Offset;
            Done   : Natural := 0;
         begin
            while Done < Length loop
               declare
                  Want : constant Stream_Element_Offset :=
                    Stream_Element_Offset (Natural'Min (Chunk_Size, Length - Done));
               begin
                  Read (F, Chunk (1 .. Want), Last);
                  if Last = 0 then
                     exit;
                  end if;
                  for I in 1 .. Natural (Last) loop
                     Res (Done + I - 1) := Unsigned_8 (Chunk (Stream_Element_Offset (I)));
                  end loop;
                  Done := Done + Natural (Last);
               end;
            end loop;
         end;
         Close (F);
      exception
         when others =>
            if Is_Open (F) then
               Close (F);
            end if;
            Free_Bytes (Res);
            return null;
      end;
      return Res;
   end Read_File_Slice;

   --  Decode a retail inline planar MS-ADPCM entry into a complete in-memory PCM16 .wav buffer
   function Decode_Inline_ADPCM_To_WAV
     (Asbin_Buf : Byte_Array;
      Info      : KTSR_Audio_Info) return Byte_Array_Access
   is
      Blocks0 : constant Natural := Info.Ch0_Size / ADPCM_Block_Bytes;
      Blocks1 : constant Natural :=
        (if Info.Channels = 2 then Info.Ch1_Size / ADPCM_Block_Bytes else 0);
      N_Blks  : constant Natural :=
        (if Info.Channels = 2 then Natural'Min (Blocks0, Blocks1) else Blocks0);
   begin
      if N_Blks = 0 then
         return null;
      end if;

      declare
         Total_Frames : constant Natural := N_Blks * ADPCM_Block_Samples;
         PCM_Bytes    : constant Natural := Total_Frames * Info.Channels * 2;
         WAV_Buf      : Byte_Array_Access := new Byte_Array (0 .. 44 + PCM_Bytes - 1);
         Hdr          : WAV_Header_Buffer;
         Out_P        : Natural := 44;
      begin
         Build_WAV_PCM16_Header
           (Info.Channels, Info.Sample_Rate, Unsigned_32 (PCM_Bytes), Hdr);
         WAV_Buf (0 .. 43) := Hdr;

         for B_Idx in 0 .. N_Blks - 1 loop
            declare
               Blk0 : ADPCM_Block_262;
               PCM0 : PCM_Block_512;
               Blk1 : ADPCM_Block_262;
               PCM1 : PCM_Block_512;
               O0   : constant Natural := Info.Ch0_Off + B_Idx * ADPCM_Block_Bytes;
            begin
               Blk0 := Asbin_Buf (O0 .. O0 + ADPCM_Block_Bytes - 1);
               Decode_MSADPCM_Block (Blk0, PCM0);

               if Info.Channels = 1 then
                  for S in 0 .. ADPCM_Block_Samples - 1 loop
                     declare
                        V : constant Integer_16 := PCM0 (S);
                        U : constant Unsigned_16 :=
                          (if V < 0 then Unsigned_16 (Integer_32 (V) + 65_536)
                           else Unsigned_16 (V));
                     begin
                        Write_U16_LE (WAV_Buf.all, Out_P, U);
                        Out_P := Out_P + 2;
                     end;
                  end loop;
               else
                  declare
                     O1 : constant Natural := Info.Ch1_Off + B_Idx * ADPCM_Block_Bytes;
                  begin
                     Blk1 := Asbin_Buf (O1 .. O1 + ADPCM_Block_Bytes - 1);
                     Decode_MSADPCM_Block (Blk1, PCM1);
                     for S in 0 .. ADPCM_Block_Samples - 1 loop
                        declare
                           V0 : constant Integer_16 := PCM0 (S);
                           U0 : constant Unsigned_16 :=
                             (if V0 < 0 then Unsigned_16 (Integer_32 (V0) + 65_536)
                              else Unsigned_16 (V0));
                           V1 : constant Integer_16 := PCM1 (S);
                           U1 : constant Unsigned_16 :=
                             (if V1 < 0 then Unsigned_16 (Integer_32 (V1) + 65_536)
                              else Unsigned_16 (V1));
                        begin
                           Write_U16_LE (WAV_Buf.all, Out_P, U0);
                           Write_U16_LE (WAV_Buf.all, Out_P + 2, U1);
                           Out_P := Out_P + 4;
                        end;
                     end loop;
                  end;
               end if;
            end;
         end loop;

         return WAV_Buf;
      exception
         when others =>
            Free_Bytes (WAV_Buf);
            return null;
      end;
   end Decode_Inline_ADPCM_To_WAV;

   function List_Bank_Tracks
     (Game_Dir : String;
      Bank     : Audio_Bank_Kind) return Track_Vectors.Vector
   is
      Result  : Track_Vectors.Vector;
      As_Path : constant String :=
        Game_Dir & "\binary\sound\" & Bank_Stem (Bank) & ".ktsl2asbin";
      Buf     : Byte_Array_Access := Read_All_Bytes (As_Path);
      Tot_Sz  : Natural;
      Valid   : Boolean;
      Off     : Natural := 64;
      Idx     : Natural := 0;
   begin
      if Buf = null then
         return Result;
      end if;

      Parse_KTSR_Header (Buf.all, Tot_Sz, Valid);
      if Valid then
         while Off + 16 <= Tot_Sz loop
            declare
               CID  : constant Unsigned_32 := Read_U32_LE (Buf.all, Off);
               CSzU : constant Unsigned_32 := Read_U32_LE (Buf.all, Off + 4);
            begin
               exit when CSzU = 0 or else CSzU > Unsigned_32 (Tot_Sz - Off);
               if CID = Chunk_Audio_Entry then
                  declare
                     Info : KTSR_Audio_Info;
                     Ok   : Boolean;
                  begin
                     Parse_KTSR_Audio_Entry (Buf.all, Off, Natural (CSzU), Info, Ok);
                     if Ok then
                        declare
                           Desc : Audio_Track_Desc;
                           Dur  : constant Unsigned_64 :=
                             (Unsigned_64 (Info.Num_Samples) * 10)
                             / Unsigned_64 (Info.Sample_Rate);
                        begin
                           Desc.Index           := Idx;
                           Desc.UID             := Info.UID;
                           Desc.Is_Stream       := Info.Is_Stream;
                           Desc.Channels        := Info.Channels;
                           Desc.Sample_Rate     := Info.Sample_Rate;
                           Desc.Num_Samples     := Info.Num_Samples;
                           Desc.Loop_Start      := Info.Loop_Start;
                           Desc.Duration_Tenths := Natural (Dur);
                           Desc.Has_Custom      :=
                             Find_Custom_Audio_File (Game_Dir, Bank, Idx, Info.UID)'Length > 0;
                           Desc.Stream_KOVS_Off := Info.Stream_KOVS_Off;
                           Desc.Stream_KOVS_Sz  := Info.Stream_KOVS_Size;
                           Result.Append (Desc);
                           Idx := Idx + 1;
                        end;
                     end if;
                  end;
               end if;
               Off := Off + Natural (CSzU);
            end;
         end loop;
      end if;

      Free_Bytes (Buf);
      return Result;
   exception
      when others =>
         Free_Bytes (Buf);
         return Result;
   end List_Bank_Tracks;

   function Extract_Stream_Ogg_Memory
     (Game_Dir : String;
      Bank     : Audio_Bank_Kind;
      Info     : KTSR_Audio_Info) return Byte_Array_Access
   is
      St_Path : constant String :=
        Game_Dir & "\binary\sound\" & Bank_Stem (Bank) & ".ktsl2stbin";
      KOVS    : Byte_Array_Access;
   begin
      if Info.Stream_KOVS_Size <= 32 then
         return null;
      end if;
      KOVS := Read_File_Slice
        (St_Path, Unsigned_64 (Info.Stream_KOVS_Off), Info.Stream_KOVS_Size);
      if KOVS = null then
         return null;
      end if;
      if KOVS'Length <= 32 or else Read_U32_LE (KOVS.all, 0) /= Magic_KOVS then
         Free_Bytes (KOVS);
         return null;
      end if;

      declare
         Ogg_Len : constant Natural := Natural (Read_U32_LE (KOVS.all, 4));
         Use_Len : constant Natural := Natural'Min (Ogg_Len, KOVS'Length - 32);
         Ogg_Buf : Byte_Array_Access := new Byte_Array (0 .. Use_Len - 1);
      begin
         Ogg_Buf.all := KOVS (32 .. 32 + Use_Len - 1);
         Apply_KOVS_XOR (Ogg_Buf.all, 0, Ogg_Buf'Length);
         Free_Bytes (KOVS);
         return Ogg_Buf;
      exception
         when others =>
            Free_Bytes (Ogg_Buf);
            Free_Bytes (KOVS);
            return null;
      end;
   end Extract_Stream_Ogg_Memory;

   function Find_Audio_Entry_By_Index
     (Buf       : Byte_Array;
      Tot_Sz    : Natural;
      Track_Idx : Natural;
      Info      : out KTSR_Audio_Info) return Boolean
   is
      Off : Natural := 64;
      Cur : Natural := 0;
   begin
      Info := (0, 0, 0, False, 1, 48_000, 0, -1, 0, 0, 0, 0, 0, 0);
      while Off + 16 <= Tot_Sz loop
         declare
            CID  : constant Unsigned_32 := Read_U32_LE (Buf, Off);
            CSzU : constant Unsigned_32 := Read_U32_LE (Buf, Off + 4);
         begin
            exit when CSzU = 0 or else CSzU > Unsigned_32 (Tot_Sz - Off);
            if CID = Chunk_Audio_Entry then
               declare
                  Tmp : KTSR_Audio_Info;
                  Ok  : Boolean;
               begin
                  Parse_KTSR_Audio_Entry (Buf, Off, Natural (CSzU), Tmp, Ok);
                  if Ok then
                     if Cur = Track_Idx then
                        Info := Tmp;
                        return True;
                     end if;
                     Cur := Cur + 1;
                  end if;
               end;
            end if;
            Off := Off + Natural (CSzU);
         end;
      end loop;
      return False;
   end Find_Audio_Entry_By_Index;

   procedure Extract_Single_Track
     (Game_Dir  : String;
      Bank      : Audio_Bank_Kind;
      Track_Idx : Natural;
      Out_Dir   : String;
      Out_Path  : out Unbounded_String;
      Success   : out Boolean)
   is
      As_Path : constant String :=
        Game_Dir & "\binary\sound\" & Bank_Stem (Bank) & ".ktsl2asbin";
      Buf     : Byte_Array_Access := Read_All_Bytes (As_Path);
      Tot_Sz  : Natural;
      Valid   : Boolean;
      Info    : KTSR_Audio_Info;
   begin
      Out_Path := Null_Unbounded_String;
      Success  := False;
      if Buf = null then
         return;
      end if;

      Parse_KTSR_Header (Buf.all, Tot_Sz, Valid);
      if Valid and then Find_Audio_Entry_By_Index (Buf.all, Tot_Sz, Track_Idx, Info) then
         Ensure_Directory (Out_Dir);
         declare
            Ext  : constant String := (if Info.Is_Stream then ".ogg" else ".wav");
            Dst  : constant String :=
              Out_Dir & "\" & Zero_Pad_4 (Track_Idx) & "_" & Hex32_Str (Info.UID) & Ext;
            Data : Byte_Array_Access :=
              (if Info.Is_Stream
               then Extract_Stream_Ogg_Memory (Game_Dir, Bank, Info)
               else Decode_Inline_ADPCM_To_WAV (Buf.all, Info));
         begin
            if Data /= null then
               Write_All_Bytes (Dst, Data.all);
               Free_Bytes (Data);
               Out_Path := To_Unbounded_String (Dst);
               Success  := True;
            end if;
         end;
      end if;

      Free_Bytes (Buf);
   exception
      when others =>
         Free_Bytes (Buf);
   end Extract_Single_Track;

   procedure Extract_Whole_Bank
     (Game_Dir  : String;
      Bank      : Audio_Bank_Kind;
      Out_Dir   : String;
      Extracted : out Natural)
   is
      As_Path : constant String :=
        Game_Dir & "\binary\sound\" & Bank_Stem (Bank) & ".ktsl2asbin";
      Buf     : Byte_Array_Access := Read_All_Bytes (As_Path);
      Tot_Sz  : Natural;
      Valid   : Boolean;
      Off     : Natural := 64;
      Idx     : Natural := 0;
   begin
      Extracted := 0;
      if Buf = null then
         return;
      end if;

      Parse_KTSR_Header (Buf.all, Tot_Sz, Valid);
      if Valid then
         Ensure_Directory (Out_Dir);
         while Off + 16 <= Tot_Sz loop
            declare
               CID  : constant Unsigned_32 := Read_U32_LE (Buf.all, Off);
               CSzU : constant Unsigned_32 := Read_U32_LE (Buf.all, Off + 4);
            begin
               exit when CSzU = 0 or else CSzU > Unsigned_32 (Tot_Sz - Off);
               if CID = Chunk_Audio_Entry then
                  declare
                     Info : KTSR_Audio_Info;
                     Ok   : Boolean;
                  begin
                     Parse_KTSR_Audio_Entry (Buf.all, Off, Natural (CSzU), Info, Ok);
                     if Ok then
                        declare
                           Ext  : constant String := (if Info.Is_Stream then ".ogg" else ".wav");
                           Dst  : constant String :=
                             Out_Dir & "\" & Zero_Pad_4 (Idx) & "_" & Hex32_Str (Info.UID) & Ext;
                           Data : Byte_Array_Access :=
                             (if Info.Is_Stream
                              then Extract_Stream_Ogg_Memory (Game_Dir, Bank, Info)
                              else Decode_Inline_ADPCM_To_WAV (Buf.all, Info));
                        begin
                           if Data /= null then
                              Write_All_Bytes (Dst, Data.all);
                              Free_Bytes (Data);
                              Extracted := Extracted + 1;
                           end if;
                        end;
                        Idx := Idx + 1;
                     end if;
                  end;
               end if;
               Off := Off + Natural (CSzU);
            end;
         end loop;
      end if;

      Free_Bytes (Buf);
   exception
      when others =>
         Free_Bytes (Buf);
   end Extract_Whole_Bank;

   procedure Read_Track_Preview_Bytes
     (Game_Dir  : String;
      Bank      : Audio_Bank_Kind;
      Track_Idx : Natural;
      Is_Ogg    : out Boolean;
      Raw_Buf   : out Byte_Array_Access)
   is
      As_Path : constant String :=
        Game_Dir & "\binary\sound\" & Bank_Stem (Bank) & ".ktsl2asbin";
      Buf     : Byte_Array_Access := Read_All_Bytes (As_Path);
      Tot_Sz  : Natural;
      Valid   : Boolean;
      Info    : KTSR_Audio_Info;
   begin
      Is_Ogg  := Bank_Is_Stream (Bank);
      Raw_Buf := null;
      if Buf = null then
         return;
      end if;

      Parse_KTSR_Header (Buf.all, Tot_Sz, Valid);
      if Valid and then Find_Audio_Entry_By_Index (Buf.all, Tot_Sz, Track_Idx, Info) then
         declare
            Custom_P : constant String :=
              Find_Custom_Audio_File (Game_Dir, Bank, Track_Idx, Info.UID);
         begin
            Is_Ogg := Info.Is_Stream;
            if Custom_P'Length > 0 then
               Raw_Buf := Read_All_Bytes (Custom_P);
            elsif Info.Is_Stream then
               Raw_Buf := Extract_Stream_Ogg_Memory (Game_Dir, Bank, Info);
            else
               Raw_Buf := Decode_Inline_ADPCM_To_WAV (Buf.all, Info);
            end if;
         end;
      end if;

      Free_Bytes (Buf);
   exception
      when others =>
         Free_Bytes (Buf);
   end Read_Track_Preview_Bytes;

   function Load_Custom_Loop
     (Loops_Ini : String;
      UID       : Unsigned_32;
      Fallback  : Integer_32) return Integer_32
   is
      Content : constant String := Read_Text_File (Loops_Ini);
      Key     : constant String := Hex32_Str (UID) & "=";
      Pos     : Positive := 1;
   begin
      if Content'Length = 0 then
         return Fallback;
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
               if Line'Length > Key'Length
                 and then Line (Line'First .. Line'First + Key'Length - 1) = Key
               then
                  return Integer_32'Value (Line (Line'First + Key'Length .. Line'Last));
               end if;
            exception
               when others =>
                  null;
            end;
            Pos := End_P + 1;
         end;
      end loop;
      return Fallback;
   end Load_Custom_Loop;

   procedure Save_Custom_Loop
     (Loops_Ini  : String;
      UID        : Unsigned_32;
      Loop_Start : Integer_32)
   is
      Old_Text : constant String := Read_Text_File (Loops_Ini);
      Key      : constant String := Hex32_Str (UID) & "=";
      Out_Text : Unbounded_String;
      Pos      : Positive := 1;
   begin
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
               if Line'Length > 0
                 and then not (Line'Length > Key'Length
                               and then Line (Line'First .. Line'First + Key'Length - 1) = Key)
               then
                  Append (Out_Text, Line & ASCII.LF);
               end if;
            end;
            Pos := End_P + 1;
         end;
      end loop;

      declare
         Img : constant String :=
           Ada.Strings.Fixed.Trim (Integer_32'Image (Loop_Start), Ada.Strings.Both);
      begin
         Append (Out_Text, Key & Img & ASCII.LF);
      end;

      Ensure_Parent_Directory (Loops_Ini);
      Write_Text_File (Loops_Ini, To_String (Out_Text));
   end Save_Custom_Loop;

   --  Build a replacement 0x70cbccc5 (0xe96fd86a) inline planar MS-ADPCM chunk from PCM16 WAV
   function Build_Inline_ADPCM_Chunk
     (Orig_Chunk : Byte_Array;
      WAV_Buf    : Byte_Array;
      WInfo      : WAV_PCM16_Info;
      Loop_Start : Integer_32) return Byte_Array_Access
   is
      N_Blks     : constant Natural := (WInfo.Num_Samples + ADPCM_Block_Samples - 1) / ADPCM_Block_Samples;
      Ch_Bytes   : constant Natural := N_Blks * ADPCM_Block_Bytes;
      Ch0_Rel    : constant Natural := 16#50#;
      Ch1_Rel    : constant Natural := Align_Up_16 (Ch0_Rel + Ch_Bytes);
      Inner_Sz   : constant Natural :=
        Align_Up_16 ((if WInfo.Channels = 2 then Ch1_Rel + Ch_Bytes else Ch0_Rel + Ch_Bytes));
      Chunk_Sz   : constant Natural := 32 + Inner_Sz;
      Out_Buf    : Byte_Array_Access := new Byte_Array (0 .. Chunk_Sz - 1);
      Loop_U     : constant Unsigned_32 :=
        (if Loop_Start < 0 then 16#FFFF_FFFF# else Unsigned_32 (Loop_Start));
   begin
      Out_Buf.all := [others => 0];
      --  Copy 32-byte 0x70cbccc5 outer header + 0x50 inner header template from original chunk
      Out_Buf (0 .. 31) := Orig_Chunk (Orig_Chunk'First .. Orig_Chunk'First + 31);
      Out_Buf (32 .. 32 + 16#4F#) :=
        Orig_Chunk (Orig_Chunk'First + 32 .. Orig_Chunk'First + 32 + 16#4F#);

      --  Patch outer chunk size
      Write_U32_LE (Out_Buf.all, 4, Unsigned_32 (Chunk_Sz));

      --  Patch inner 0xe96fd86a metadata (starts at Out_Buf offset 32)
      Write_U32_LE (Out_Buf.all, 32 + 4, Unsigned_32 (Inner_Sz));
      Write_U32_LE (Out_Buf.all, 32 + 12, Unsigned_32 (WInfo.Channels));
      Write_U32_LE (Out_Buf.all, 32 + 20, Unsigned_32 (WInfo.Sample_Rate));
      Write_U32_LE (Out_Buf.all, 32 + 24, Unsigned_32 (N_Blks * ADPCM_Block_Samples));
      Write_U32_LE (Out_Buf.all, 32 + 32, Loop_U);
      Write_U32_LE (Out_Buf.all, 32 + 40, 16#38#);  --  extra info offset
      Write_U32_LE (Out_Buf.all, 32 + 44, 4);       --  extra info size
      Write_U32_LE (Out_Buf.all, 32 + 48, 16#3C#);  --  ch offset array
      Write_U32_LE (Out_Buf.all, 32 + 52, (if WInfo.Channels = 2 then 16#44# else 16#40#));
      Write_U32_LE (Out_Buf.all, 32 + 56, 16#0106_0200#); --  512 smp/blk, 262 B/blk

      if WInfo.Channels = 1 then
         Write_U32_LE (Out_Buf.all, 32 + 16#3C#, Unsigned_32 (Ch0_Rel));
         Write_U32_LE (Out_Buf.all, 32 + 16#40#, Unsigned_32 (Ch_Bytes));
      else
         Write_U32_LE (Out_Buf.all, 32 + 16#3C#, Unsigned_32 (Ch0_Rel));
         Write_U32_LE (Out_Buf.all, 32 + 16#40#, Unsigned_32 (Ch1_Rel));
         Write_U32_LE (Out_Buf.all, 32 + 16#44#, Unsigned_32 (Ch_Bytes));
         Write_U32_LE (Out_Buf.all, 32 + 16#48#, Unsigned_32 (Ch_Bytes));
      end if;

      --  Encode planar MS-ADPCM blocks
      for Ch in 0 .. WInfo.Channels - 1 loop
         declare
            Ch_Base : constant Natural :=
              32 + (if Ch = 0 then Ch0_Rel else Ch1_Rel);
         begin
            for B_Idx in 0 .. N_Blks - 1 loop
               declare
                  PCM : PCM_Block_512 := [others => 0];
                  Blk : ADPCM_Block_262;
               begin
                  for S in 0 .. ADPCM_Block_Samples - 1 loop
                     declare
                        Frame : constant Natural := B_Idx * ADPCM_Block_Samples + S;
                     begin
                        if Frame < WInfo.Num_Samples then
                           declare
                              BOff : constant Natural :=
                                WInfo.Data_Off + (Frame * WInfo.Channels + Ch) * 2;
                              U    : constant Unsigned_16 := Read_U16_LE (WAV_Buf, BOff);
                           begin
                              PCM (S) :=
                                (if U >= 32_768 then Integer_16 (Integer_32 (U) - 65_536)
                                 else Integer_16 (U));
                           end;
                        end if;
                     end;
                  end loop;
                  Encode_MSADPCM_Block (PCM, Blk);
                  Out_Buf (Ch_Base + B_Idx * ADPCM_Block_Bytes ..
                           Ch_Base + (B_Idx + 1) * ADPCM_Block_Bytes - 1) := Blk;
               end;
            end loop;
         end;
      end loop;

      return Out_Buf;
   exception
      when others =>
         Free_Bytes (Out_Buf);
         return null;
   end Build_Inline_ADPCM_Chunk;

   procedure Sync_Stream_Bank
     (Game_Dir       : String;
      VFS_Root       : String;
      Bank           : Audio_Bank_Kind;
      Enabled        : Boolean;
      Loops_Ini      : String;
      Swapped_Count  : out Natural)
   is
      Stem       : constant String := Bank_Stem (Bank);
      Src_Asbin  : constant String := Game_Dir & "\binary\sound\" & Stem & ".ktsl2asbin";
      Src_Stbin  : constant String := Game_Dir & "\binary\sound\" & Stem & ".ktsl2stbin";
      Dst_Asbin  : constant String := VFS_Root & "\binary\sound\" & Stem & ".ktsl2asbin";
      Dst_Stmap  : constant String := VFS_Root & "\binary\sound\" & Stem & ".stmap";
      Buf        : Byte_Array_Access := null;
      Tot_Sz     : Natural;
      Valid      : Boolean;
      Stmap_Text : Unbounded_String;
      Virt_Cur   : Unsigned_64;
   begin
      Swapped_Count := 0;
      if not Enabled or else not Ada.Directories.Exists (Src_Asbin)
        or else not Ada.Directories.Exists (Src_Stbin)
      then
         Delete_If_Exists (Dst_Asbin);
         Delete_If_Exists (Dst_Stmap);
         return;
      end if;

      Buf := Read_All_Bytes (Src_Asbin);
      if Buf = null then
         return;
      end if;

      Parse_KTSR_Header (Buf.all, Tot_Sz, Valid);
      if not Valid then
         Free_Bytes (Buf);
         return;
      end if;

      Virt_Cur := Unsigned_64 (Ada.Directories.Size (Src_Stbin));
      if Virt_Cur mod 16 /= 0 then
         Virt_Cur := Virt_Cur + (16 - (Virt_Cur mod 16));
      end if;

      declare
         Off : Natural := 64;
         Idx : Natural := 0;
      begin
         while Off + 16 <= Tot_Sz loop
            declare
               CID  : constant Unsigned_32 := Read_U32_LE (Buf.all, Off);
               CSzU : constant Unsigned_32 := Read_U32_LE (Buf.all, Off + 4);
            begin
               exit when CSzU = 0 or else CSzU > Unsigned_32 (Tot_Sz - Off);
               if CID = Chunk_Audio_Entry then
                  declare
                     Info : KTSR_Audio_Info;
                     Ok   : Boolean;
                  begin
                     Parse_KTSR_Audio_Entry (Buf.all, Off, Natural (CSzU), Info, Ok);
                     if Ok and then Info.Is_Stream then
                        declare
                           Cust_P : constant String :=
                             Find_Custom_Audio_File (Game_Dir, Bank, Idx, Info.UID);
                        begin
                           if Cust_P'Length > 0 then
                              declare
                                 Ogg_B : Byte_Array_Access := Read_All_Bytes (Cust_P);
                                 OInfo : Ogg_Vorbis_Info;
                                 O_Ok  : Boolean;
                              begin
                                 if Ogg_B /= null then
                                    Parse_Ogg_Vorbis_Info (Ogg_B.all, OInfo, O_Ok);
                                    if O_Ok then
                                       declare
                                          KOVS_Sz : constant Unsigned_64 :=
                                            32 + Unsigned_64 (Ogg_B'Length);
                                          Loop_I  : constant Integer_32 :=
                                            Load_Custom_Loop (Loops_Ini, Info.UID, Info.Loop_Start);
                                          Loop_U  : constant Unsigned_32 :=
                                            (if Loop_I < 0 then 0 else Unsigned_32 (Loop_I));
                                          Inn     : constant Natural := Off + 32;
                                       begin
                                          if Virt_Cur <= Unsigned_64 (Unsigned_32'Last) then
                                             Write_U32_LE (Buf.all, Inn + 12, Unsigned_32 (OInfo.Channels));
                                             Write_U32_LE (Buf.all, Inn + 24, Unsigned_32 (OInfo.Sample_Rate));
                                             if OInfo.Total_Samples > 0 then
                                                Write_U32_LE (Buf.all, Inn + 28, Unsigned_32 (OInfo.Total_Samples));
                                             end if;
                                             Write_U32_LE (Buf.all, Inn + 36, Loop_U);
                                             Write_U32_LE (Buf.all, Inn + 52, Unsigned_32 (Virt_Cur));
                                             Write_U32_LE (Buf.all, Inn + 56, Unsigned_32 (KOVS_Sz));

                                             Append
                                               (Stmap_Text,
                                                Ada.Strings.Fixed.Trim (Unsigned_64'Image (Virt_Cur), Ada.Strings.Both)
                                                & "|"
                                                & Ada.Strings.Fixed.Trim (Unsigned_64'Image (KOVS_Sz), Ada.Strings.Both)
                                                & "|"
                                                & Ada.Strings.Fixed.Trim (Unsigned_32'Image (Loop_U), Ada.Strings.Both)
                                                & "|" & Cust_P & ASCII.LF);

                                             Virt_Cur := Virt_Cur + KOVS_Sz;
                                             if Virt_Cur mod 16 /= 0 then
                                                Virt_Cur := Virt_Cur + (16 - (Virt_Cur mod 16));
                                             end if;
                                             Swapped_Count := Swapped_Count + 1;
                                          end if;
                                       end;
                                    end if;
                                    Free_Bytes (Ogg_B);
                                 end if;
                              end;
                           end if;
                        end;
                        Idx := Idx + 1;
                     end if;
                  end;
               end if;
               Off := Off + Natural (CSzU);
            end;
         end loop;
      end;

      if Swapped_Count > 0 then
         Ensure_Parent_Directory (Dst_Asbin);
         Write_All_Bytes (Dst_Asbin, Buf.all);
         Write_Text_File (Dst_Stmap, To_String (Stmap_Text));
      else
         Delete_If_Exists (Dst_Asbin);
         Delete_If_Exists (Dst_Stmap);
      end if;

      Free_Bytes (Buf);
   exception
      when others =>
         Free_Bytes (Buf);
   end Sync_Stream_Bank;

   procedure Sync_SFX_Bank
     (Game_Dir      : String;
      VFS_Root      : String;
      Bank          : Audio_Bank_Kind;
      Enabled       : Boolean;
      Loops_Ini     : String;
      Swapped_Count : out Natural)
   is
      Stem      : constant String := Bank_Stem (Bank);
      Src_Asbin : constant String := Game_Dir & "\binary\sound\" & Stem & ".ktsl2asbin";
      Dst_Asbin : constant String := VFS_Root & "\binary\sound\" & Stem & ".ktsl2asbin";
      Buf       : Byte_Array_Access := null;
      Tot_Sz    : Natural;
      Valid     : Boolean;
   begin
      Swapped_Count := 0;
      if not Enabled or else not Ada.Directories.Exists (Src_Asbin) then
         Delete_If_Exists (Dst_Asbin);
         return;
      end if;

      --  Quick pre-check: skip loading 50 MB SFX bank if custom_audio\<Bank>\ has no .wav files
      declare
         Cust_Dir : constant String := Game_Dir & "\lunar_mods\custom_audio\" & Stem;
         Search   : Ada.Directories.Search_Type;
         Item     : Ada.Directories.Directory_Entry_Type;
         Has_Wav  : Boolean := False;
      begin
         if Ada.Directories.Exists (Cust_Dir) then
            Ada.Directories.Start_Search (Search, Cust_Dir, "*.wav");
            if Ada.Directories.More_Entries (Search) then
               Ada.Directories.Get_Next_Entry (Search, Item);
               Has_Wav := True;
            end if;
            Ada.Directories.End_Search (Search);
         end if;
         if not Has_Wav then
            Delete_If_Exists (Dst_Asbin);
            return;
         end if;
      exception
         when others =>
            null;
      end;

      Buf := Read_All_Bytes (Src_Asbin);
      if Buf = null then
         return;
      end if;

      Parse_KTSR_Header (Buf.all, Tot_Sz, Valid);
      if not Valid then
         Free_Bytes (Buf);
         return;
      end if;

      --  Pass 1: count chunks and build replacements for matching custom .wav files
      declare
         type Chunk_Rec is record
            Orig_Off : Natural := 0;
            Orig_Sz  : Natural := 0;
            Replaced : Byte_Array_Access := null;
         end record;
         package Chunk_Vec is new Ada.Containers.Indefinite_Vectors (Positive, Chunk_Rec);
         Chunks   : Chunk_Vec.Vector;
         Off      : Natural := 64;
         Idx      : Natural := 0;
         New_Size : Natural := 64;
      begin
         while Off + 16 <= Tot_Sz loop
            declare
               CID  : constant Unsigned_32 := Read_U32_LE (Buf.all, Off);
               CSzU : constant Unsigned_32 := Read_U32_LE (Buf.all, Off + 4);
               Rec  : Chunk_Rec;
            begin
               exit when CSzU = 0 or else CSzU > Unsigned_32 (Tot_Sz - Off);
               Rec.Orig_Off := Off;
               Rec.Orig_Sz  := Natural (CSzU);

               if CID = Chunk_Audio_Entry then
                  declare
                     Info : KTSR_Audio_Info;
                     Ok   : Boolean;
                  begin
                     Parse_KTSR_Audio_Entry (Buf.all, Off, Natural (CSzU), Info, Ok);
                     if Ok and then not Info.Is_Stream then
                        declare
                           Cust_P : constant String :=
                             Find_Custom_Audio_File (Game_Dir, Bank, Idx, Info.UID);
                        begin
                           if Cust_P'Length > 0 then
                              declare
                                 WBuf  : Byte_Array_Access := Read_All_Bytes (Cust_P);
                                 WInfo : WAV_PCM16_Info;
                                 W_Ok  : Boolean;
                              begin
                                 if WBuf /= null then
                                    Parse_WAV_PCM16 (WBuf.all, WInfo, W_Ok);
                                    if W_Ok then
                                       declare
                                          Loop_I : constant Integer_32 :=
                                            Load_Custom_Loop (Loops_Ini, Info.UID, Info.Loop_Start);
                                          Rep    : constant Byte_Array_Access :=
                                            Build_Inline_ADPCM_Chunk
                                              (Buf (Off .. Off + Natural (CSzU) - 1),
                                               WBuf.all, WInfo, Loop_I);
                                       begin
                                          if Rep /= null then
                                             Rec.Replaced  := Rep;
                                             Swapped_Count := Swapped_Count + 1;
                                          end if;
                                       end;
                                    end if;
                                    Free_Bytes (WBuf);
                                 end if;
                              end;
                           end if;
                        end;
                        Idx := Idx + 1;
                     end if;
                  end;
               end if;

               New_Size := New_Size +
                 (if Rec.Replaced /= null then Rec.Replaced'Length else Rec.Orig_Sz);
               Chunks.Append (Rec);
               Off := Off + Natural (CSzU);
            end;
         end loop;

         --  Pass 2: assemble rebuilt .ktsl2asbin if any tracks were swapped
         if Swapped_Count > 0 then
            declare
               Out_Buf : Byte_Array_Access := new Byte_Array (0 .. New_Size - 1);
               Dst_P   : Natural := 64;
            begin
               Out_Buf (0 .. 63) := Buf (0 .. 63);
               Write_U32_LE (Out_Buf.all, 24, Unsigned_32 (New_Size));
               Write_U32_LE (Out_Buf.all, 28, Unsigned_32 (New_Size));

               for C of Chunks loop
                  if C.Replaced /= null then
                     Out_Buf (Dst_P .. Dst_P + C.Replaced'Length - 1) := C.Replaced.all;
                     Dst_P := Dst_P + C.Replaced'Length;
                  else
                     Out_Buf (Dst_P .. Dst_P + C.Orig_Sz - 1) :=
                       Buf (C.Orig_Off .. C.Orig_Off + C.Orig_Sz - 1);
                     Dst_P := Dst_P + C.Orig_Sz;
                  end if;
               end loop;

               Ensure_Parent_Directory (Dst_Asbin);
               Write_All_Bytes (Dst_Asbin, Out_Buf.all);
               Free_Bytes (Out_Buf);
            exception
               when others =>
                  Free_Bytes (Out_Buf);
                  raise;
            end;
         else
            Delete_If_Exists (Dst_Asbin);
         end if;

         for I in 1 .. Natural (Chunks.Length) loop
            declare
               R : Chunk_Rec := Chunks (I);
            begin
               if R.Replaced /= null then
                  Free_Bytes (R.Replaced);
               end if;
            end;
         end loop;
      end;

      Free_Bytes (Buf);
   exception
      when others =>
         Free_Bytes (Buf);
   end Sync_SFX_Bank;

   procedure Sync_All_Audio_Overrides
     (Game_Dir       : String;
      VFS_Root       : String;
      Cfg            : Mod_Config;
      Banks_Patched  : out Natural;
      Tracks_Swapped : out Natural)
   is
      Enabled   : constant Boolean := Cfg.Enable_VFS and then Cfg.Enable_Audio_Swaps;
      Loops_Ini : constant String  := Game_Dir & "\lunar_mods\audio_loops.ini";
      Sw        : Natural;
   begin
      Banks_Patched  := 0;
      Tracks_Swapped := 0;

      for B in Audio_Bank_Kind loop
         if Bank_Is_Stream (B) then
            Sync_Stream_Bank (Game_Dir, VFS_Root, B, Enabled, Loops_Ini, Sw);
         else
            Sync_SFX_Bank (Game_Dir, VFS_Root, B, Enabled, Loops_Ini, Sw);
         end if;
         if Sw > 0 then
            Banks_Patched  := Banks_Patched + 1;
            Tracks_Swapped := Tracks_Swapped + Sw;
         end if;
      end loop;
   end Sync_All_Audio_Overrides;

end Lunar_Audio_Tool;
