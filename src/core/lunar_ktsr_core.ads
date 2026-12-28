pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_KTSR_Core is

   Magic_KTSR : constant Unsigned_32 := 16#5253_544B#; --  "KTSR"
   Magic_KOVS : constant Unsigned_32 := 16#5356_4F4B#; --  "KOVS"
   Magic_OggS : constant Unsigned_32 := 16#5367_674F#; --  "OggS"
   Magic_RIFF : constant Unsigned_32 := 16#4646_4952#; --  "RIFF"
   Magic_WAVE : constant Unsigned_32 := 16#4556_4157#; --  "WAVE"
   Magic_Fmt  : constant Unsigned_32 := 16#2074_6D66#; --  "fmt "
   Magic_Data : constant Unsigned_32 := 16#6174_6164#; --  "data"

   Chunk_Cue_Entry      : constant Unsigned_32 := 16#368C_88BD#;
   Chunk_Audio_Entry    : constant Unsigned_32 := 16#70CB_CCC5#;
   Chunk_Stream_Payload : constant Unsigned_32 := 16#15F4_D409#;

   Subtype_Stream_KOVS  : constant Unsigned_32 := 16#7D43_D038#;
   Subtype_Inline_ADPCM : constant Unsigned_32 := 16#E96F_D86A#;
   Codec_ID_ADPCM       : constant Unsigned_32 := 16#D2DB_2960#;

   ADPCM_Block_Samples : constant := 512;
   ADPCM_Block_Bytes   : constant := 262;

   subtype KOVS_Header_Buffer is Byte_Array (0 .. 31);
   subtype WAV_Header_Buffer  is Byte_Array (0 .. 43);
   subtype ADPCM_Block_262    is Byte_Array (0 .. ADPCM_Block_Bytes - 1);
   type PCM_Block_512         is array (0 .. ADPCM_Block_Samples - 1) of Integer_16;

   type KTSR_Audio_Info is record
      Chunk_Off        : Natural     := 0;
      Chunk_Size       : Natural     := 0;
      UID              : Unsigned_32 := 0;
      Is_Stream        : Boolean     := False;
      Channels         : Positive    := 1;
      Sample_Rate      : Positive    := 48_000;
      Num_Samples      : Natural     := 0;
      Loop_Start       : Integer_32  := -1;
      --  Stream KOVS fields (when Is_Stream = True)
      Stream_KOVS_Off  : Natural     := 0;
      Stream_KOVS_Size : Natural     := 0;
      --  Inline planar MS-ADPCM channel fields (when Is_Stream = False)
      Ch0_Off          : Natural     := 0;
      Ch0_Size         : Natural     := 0;
      Ch1_Off          : Natural     := 0;
      Ch1_Size         : Natural     := 0;
   end record;

   type Ogg_Vorbis_Info is record
      Channels      : Positive := 2;
      Sample_Rate   : Positive := 48_000;
      Total_Samples : Natural  := 0;
   end record;

   type WAV_PCM16_Info is record
      Channels    : Positive := 1;
      Sample_Rate : Positive := 48_000;
      Data_Off    : Natural  := 0;
      Data_Size   : Natural  := 0;
      Num_Samples : Natural  := 0;
   end record;

   function Align_Up_16 (V : Natural) return Natural
     renames Lunar_Types.Align_Up_16_Bytes;

   procedure Parse_KTSR_Header
     (Buf        : Byte_Array;
      Total_Size : out Natural;
      Valid      : out Boolean)
     with Global  => null,
          Depends => ((Total_Size, Valid) => Buf),
          Pre     => Buf'First = 0 and then Buf'Length <= 512_000_000,
          Post    => (if Valid then Total_Size in 64 .. Buf'Length);

   procedure Parse_KTSR_Audio_Entry
     (Buf        : Byte_Array;
      Chunk_Off  : Natural;
      Chunk_Size : Natural;
      Info       : out KTSR_Audio_Info;
      Valid      : out Boolean)
     with Global  => null,
          Depends => ((Info, Valid) => (Buf, Chunk_Off, Chunk_Size)),
          Pre     => Buf'First = 0
                     and then Buf'Length <= 512_000_000
                     and then Chunk_Off <= Buf'Last
                     and then Chunk_Size <= Buf'Last - Chunk_Off + 1,
          Post    => (if Valid then
                         Info.Chunk_Off = Chunk_Off
                         and then Info.Chunk_Size = Chunk_Size
                         and then Info.Channels <= 8
                         and then Info.Sample_Rate in 8_000 .. 192_000
                         and then (if not Info.Is_Stream then
                                     Info.Channels <= 2
                                     and then Info.Ch0_Off >= Chunk_Off + 32
                                     and then Info.Ch0_Off <= Chunk_Off + Chunk_Size
                                     and then Info.Ch0_Size <= Chunk_Off + Chunk_Size - Info.Ch0_Off
                                     and then (if Info.Channels = 2 then
                                                 Info.Ch1_Off >= Chunk_Off + 32
                                                 and then Info.Ch1_Off <= Chunk_Off + Chunk_Size
                                                 and then Info.Ch1_Size <= Chunk_Off + Chunk_Size - Info.Ch1_Off)));

   --  Symmetric XOR obfuscation on the first min(256, Count) bytes of a KOVS Ogg payload
   procedure Apply_KOVS_XOR
     (Buf        : in out Byte_Array;
      First_Byte : Natural;
      Count      : Natural)
     with Global  => null,
          Depends => (Buf =>+ (First_Byte, Count)),
          Pre     => Buf'First = 0
                     and then First_Byte <= Buf'Last
                     and then Count <= Buf'Last - First_Byte + 1;

   procedure Build_KOVS_Header
     (Ogg_Size   : Unsigned_32;
      Loop_Start : Unsigned_32;
      Out_Hdr    : out KOVS_Header_Buffer)
     with Global  => null,
          Depends => (Out_Hdr => (Ogg_Size, Loop_Start));

   procedure Parse_Ogg_Vorbis_Info
     (Buf   : Byte_Array;
      Info  : out Ogg_Vorbis_Info;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Info, Valid) => Buf),
          Pre     => Buf'First = 0 and then Buf'Length <= 256_000_000,
          Post    => (if Valid then
                         Info.Channels <= 8
                         and then Info.Sample_Rate in 8_000 .. 192_000);

   procedure Parse_WAV_PCM16
     (Buf   : Byte_Array;
      Info  : out WAV_PCM16_Info;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Info, Valid) => Buf),
          Pre     => Buf'First = 0 and then Buf'Length <= 256_000_000,
          Post    => (if Valid then
                         Info.Channels <= 2
                         and then Info.Sample_Rate in 8_000 .. 192_000
                         and then Info.Data_Off <= Buf'Length
                         and then Info.Data_Size <= Buf'Length - Info.Data_Off
                         and then Info.Data_Size >= Info.Channels * 2);

   procedure Build_WAV_PCM16_Header
     (Channels    : Positive;
      Sample_Rate : Positive;
      Data_Bytes  : Unsigned_32;
      Out_Hdr     : out WAV_Header_Buffer)
     with Global  => null,
          Depends => (Out_Hdr => (Channels, Sample_Rate, Data_Bytes)),
          Pre     => Channels <= 2
                     and then Sample_Rate <= 192_000
                     and then Data_Bytes <= Unsigned_32'Last - 36;

   --  Exact Microsoft MS-ADPCM 262-byte mono block <-> 512 PCM16 samples
   procedure Decode_MSADPCM_Block
     (Blk     : ADPCM_Block_262;
      Out_PCM : out PCM_Block_512)
     with Global  => null,
          Depends => (Out_PCM => Blk);

   procedure Encode_MSADPCM_Block
     (In_PCM  : PCM_Block_512;
      Out_Blk : out ADPCM_Block_262)
     with Global  => null,
          Depends => (Out_Blk => In_PCM);

end Lunar_KTSR_Core;
