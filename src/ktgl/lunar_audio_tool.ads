pragma SPARK_Mode (Off);

with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces;            use Interfaces;
with Lunar_Config;          use Lunar_Config;
with Lunar_File_IO;         use Lunar_File_IO;

package Lunar_Audio_Tool is

   type Audio_Bank_Kind is
     (Bank_DDX_BGM,
      Bank_Stream_Voice,
      Bank_SFX1,
      Bank_SFX2,
      Bank_SFX3,
      Bank_SFX4,
      Bank_SFX5);

   type Audio_Track_Desc is record
      Index           : Natural     := 0;
      UID             : Unsigned_32 := 0;
      Is_Stream       : Boolean     := False;
      Channels        : Positive    := 1;
      Sample_Rate     : Positive    := 48_000;
      Num_Samples     : Natural     := 0;
      Loop_Start      : Integer_32  := -1;
      Duration_Tenths : Natural     := 0; --  e.g., 2006 = 200.6s
      Has_Custom      : Boolean     := False;
      Stream_KOVS_Off : Natural     := 0;
      Stream_KOVS_Sz  : Natural     := 0;
   end record;

   package Track_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive, Element_Type => Audio_Track_Desc);

   function Bank_Stem (B : Audio_Bank_Kind) return String;
   function Bank_Display_Name (B : Audio_Bank_Kind) return String;
   function Bank_Is_Stream (B : Audio_Bank_Kind) return Boolean;
   function Parse_Bank_Name (S : String; B : out Audio_Bank_Kind) return Boolean;
   function Hex32_Str (V : Unsigned_32) return String;

   --  Lists all audio tracks inside the selected retail sound bank
   function List_Bank_Tracks
     (Game_Dir : String;
      Bank     : Audio_Bank_Kind) return Track_Vectors.Vector;

   --  Extracts a single track (index 0-based) to playable .ogg (BGM/Voice) or .wav (SFX)
   procedure Extract_Single_Track
     (Game_Dir  : String;
      Bank      : Audio_Bank_Kind;
      Track_Idx : Natural;
      Out_Dir   : String;
      Out_Path  : out Unbounded_String;
      Success   : out Boolean);

   --  Extracts every track in Bank to Out_Dir
   procedure Extract_Whole_Bank
     (Game_Dir  : String;
      Bank      : Audio_Bank_Kind;
      Out_Dir   : String;
      Extracted : out Natural);

   --  Reads a single track into memory for instant preview (uses custom replacement if present).
   --  When Is_Ogg = True, Raw_Buf holds standard Ogg Vorbis bytes; when False, PCM16 WAV bytes.
   --  Caller must call Free_Bytes (Raw_Buf).
   procedure Read_Track_Preview_Bytes
     (Game_Dir  : String;
      Bank      : Audio_Bank_Kind;
      Track_Idx : Natural;
      Is_Ogg    : out Boolean;
      Raw_Buf   : out Byte_Array_Access);

   --  Reads/writes optional custom loop start (in samples) for a track UID in lunar_mods\audio_loops.ini
   function Load_Custom_Loop
     (Loops_Ini : String;
      UID       : Unsigned_32;
      Fallback  : Integer_32) return Integer_32;

   procedure Save_Custom_Loop
     (Loops_Ini  : String;
      UID        : Unsigned_32;
      Loop_Start : Integer_32);

   --  Syncs all custom audio overrides from lunar_mods\custom_audio\<Bank>\ into VFS_Root:
   --   - SOUND_DDX / SOUND_STREAM: patches tiny .ktsl2asbin + emits .stmap (0 MB stbin copy!)
   --   - SOUND_SFX1..5: encodes 16-bit PCM .wav -> planar MS-ADPCM inside .ktsl2asbin
   procedure Sync_All_Audio_Overrides
     (Game_Dir       : String;
      VFS_Root       : String;
      Cfg            : Mod_Config;
      Banks_Patched  : out Natural;
      Tracks_Swapped : out Natural);

end Lunar_Audio_Tool;
