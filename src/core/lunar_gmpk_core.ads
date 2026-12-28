pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_GMPK_Core is

   Max_GMPK_Entries : constant := 128;
   Max_G1T_Textures : constant := 256;
   Max_G1M_Submeshes : constant := 256;
   Max_Tex_Dim      : constant := 4096;
   Max_Mip_Levels   : constant := 13;

   --  Magics (little-endian Unsigned_32)
   Magic_GMPK_Lo : constant Unsigned_32 := 16#4B50_4D47#; --  "GMPK"
   Magic_GMPK_Hi : constant Unsigned_32 := 16#0031_2E31#; --  "1.1\0"
   Magic_G1M     : constant Unsigned_32 := 16#4731_4D5F#; --  "_M1G"
   Magic_G1MG    : constant Unsigned_32 := 16#4731_4D47#; --  "GM1G"
   Magic_G1T     : constant Unsigned_32 := 16#4731_5447#; --  "GT1G"
   Magic_DDS     : constant Unsigned_32 := 16#2053_4444#; --  "DDS "
   FourCC_DXT1   : constant Unsigned_32 := 16#3154_5844#; --  "DXT1"
   FourCC_DXT5   : constant Unsigned_32 := 16#3554_5844#; --  "DXT5"
   FourCC_DX10   : constant Unsigned_32 := 16#3031_5844#; --  "DX10"

   G1MG_Chunk_Submesh : constant Unsigned_32 := 16#0001_0008#;

   type G1T_Format_Kind is
     (G1T_RGBA8,
      G1T_BC1,
      G1T_BC3,
      G1T_BC7,
      G1T_Unknown);

   type GMPK_Header is record
      Header_Size : Natural := 0;
      Entry_Count : Natural := 0;
   end record;

   type GMPK_Entry is record
      Rel_Offset  : Natural := 0;
      Size        : Natural := 0;
      File_Offset : Natural := 0;
   end record;

   type G1T_Header is record
      Total_Size : Natural := 0;
      Table_Off  : Natural := 0;
      Tex_Count  : Natural := 0;
   end record;

   type G1T_Tex_Info is record
      Header_Off  : Natural := 0;
      Header_Size : Natural := 0;
      Data_Off    : Natural := 0;
      Data_Size   : Natural := 0;
      Width       : Positive := 1;
      Height      : Positive := 1;
      Mip_Count   : Positive := 1;
      Fmt         : G1T_Format_Kind := G1T_Unknown;
      Fmt_Byte    : Unsigned_8 := 0;
   end record;

   type DDS_Header_Info is record
      Width          : Positive := 1;
      Height         : Positive := 1;
      Mip_Count      : Positive := 1;
      Fmt            : G1T_Format_Kind := G1T_Unknown;
      Data_Offset    : Natural := 0;
      Expected_Bytes : Natural := 0;
   end record;

   subtype Valid_G1T_Header is G1T_Header
     with Dynamic_Predicate =>
       Valid_G1T_Header.Tex_Count in 1 .. Max_G1T_Textures
       and then Valid_G1T_Header.Total_Size >= 24
       and then Valid_G1T_Header.Table_Off in 20 .. Valid_G1T_Header.Total_Size
       and then Valid_G1T_Header.Total_Size - Valid_G1T_Header.Table_Off
                  >= Valid_G1T_Header.Tex_Count * 4;

   subtype Valid_G1T_Tex_Info is G1T_Tex_Info
     with Dynamic_Predicate =>
       Valid_G1T_Tex_Info.Header_Size >= 8
       and then Valid_G1T_Tex_Info.Header_Off <= Natural'Last - Valid_G1T_Tex_Info.Header_Size
       and then Valid_G1T_Tex_Info.Data_Off
                  = Valid_G1T_Tex_Info.Header_Off + Valid_G1T_Tex_Info.Header_Size
       and then Valid_G1T_Tex_Info.Width <= Max_Tex_Dim
       and then Valid_G1T_Tex_Info.Height <= Max_Tex_Dim
       and then Valid_G1T_Tex_Info.Mip_Count <= Max_Mip_Levels;

   subtype Valid_DDS_Header_Info is DDS_Header_Info
     with Dynamic_Predicate =>
       Valid_DDS_Header_Info.Width <= Max_Tex_Dim
       and then Valid_DDS_Header_Info.Height <= Max_Tex_Dim
       and then Valid_DDS_Header_Info.Mip_Count <= Max_Mip_Levels
       and then Valid_DDS_Header_Info.Fmt /= G1T_Unknown
       and then (Valid_DDS_Header_Info.Data_Offset = 128
                 or else Valid_DDS_Header_Info.Data_Offset = 148)
       and then Valid_DDS_Header_Info.Expected_Bytes >= 1;

   subtype DDS_Header_Buffer is Byte_Array (0 .. 147);

   function Align_Up_16 (V : Natural) return Natural
     renames Lunar_Types.Align_Up_16_Bytes;

   function Decode_G1T_Format (B : Unsigned_8) return G1T_Format_Kind
     with Global => null;

   function Encode_G1T_Format (F : G1T_Format_Kind) return Unsigned_8
     with Global => null;

   function Is_Valid_Power_Of_Two (Dim : Natural) return Boolean
     with Global => null;

   function Log2_Dim (Dim : Positive) return Natural
     with Global => null,
          Pre    => Is_Valid_Power_Of_Two (Dim),
          Post   => Log2_Dim'Result <= 12;

   function Compute_Mip_Chain_Bytes
     (Width  : Positive;
      Height : Positive;
      Mips   : Positive;
      Fmt    : G1T_Format_Kind) return Natural
     with Global => null,
          Pre    => Width <= Max_Tex_Dim
                    and then Height <= Max_Tex_Dim
                    and then Mips <= Max_Mip_Levels,
          Post   => Compute_Mip_Chain_Bytes'Result <= 100_000_000;

   procedure Parse_GMPK_Header
     (Buf   : Byte_Array;
      Hdr   : out GMPK_Header;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Hdr, Valid) => Buf),
          Pre     => Buf'First = 0 and then Buf'Length <= 512_000_000,
          Post    => (if Valid then
                         Hdr.Entry_Count >= 1
                         and then Hdr.Entry_Count <= Max_GMPK_Entries
                         and then Hdr.Header_Size >= 32
                         and then Hdr.Header_Size <= Buf'Last);

   procedure Read_GMPK_Entry
     (Buf   : Byte_Array;
      Hdr   : GMPK_Header;
      Index : Natural;
      Ent   : out GMPK_Entry;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Ent, Valid) => (Buf, Hdr, Index)),
          Pre     => Buf'First = 0
                     and then Buf'Length <= 512_000_000
                     and then Hdr.Entry_Count <= Max_GMPK_Entries
                     and then Hdr.Header_Size <= Buf'Last
                     and then Index < Hdr.Entry_Count,
          Post    => (if Valid then
                         Ent.File_Offset = Hdr.Header_Size + Ent.Rel_Offset
                         and then Ent.File_Offset <= Buf'Last
                         and then Ent.Size <= Buf'Last - Ent.File_Offset + 1);

   procedure Find_G1MG_Submesh_Table
     (Buf       : Byte_Array;
      G1M_Off   : Natural;
      G1M_Size  : Natural;
      Table_Off : out Natural;
      Count     : out Natural;
      Stride    : out Natural;
      Found     : out Boolean)
     with Global  => null,
          Depends => ((Table_Off, Count, Stride, Found) => (Buf, G1M_Off, G1M_Size)),
          Pre     => Buf'First = 0
                     and then Buf'Length <= 512_000_000
                     and then G1M_Off <= Buf'Last
                     and then G1M_Size <= Buf'Last - G1M_Off + 1,
          Post    => (if Found then
                         Count in 1 .. Max_G1M_Submeshes
                         and then Stride >= 56
                         and then Table_Off >= G1M_Off
                         and then Table_Off <= Buf'Last
                         and then Count * Stride <= Buf'Last - Table_Off + 1);

   procedure Parse_G1T_Header
     (Buf     : Byte_Array;
      G1T_Off : Natural;
      G1T_Len : Natural;
      Hdr     : out G1T_Header;
      Valid   : out Boolean)
     with Global  => null,
          Depends => ((Hdr, Valid) => (Buf, G1T_Off, G1T_Len)),
          Pre     => Buf'First = 0
                     and then Buf'Length <= 512_000_000
                     and then G1T_Off <= Buf'Last
                     and then G1T_Len <= Buf'Last - G1T_Off + 1,
          Post    => (if Valid then
                         Hdr in Valid_G1T_Header
                         and then Hdr.Total_Size <= G1T_Len);

   procedure Parse_G1T_Tex_Info
     (Buf     : Byte_Array;
      G1T_Off : Natural;
      G1T_Len : Natural;
      Hdr     : G1T_Header;
      Index   : Natural;
      Info    : out G1T_Tex_Info;
      Valid   : out Boolean)
     with Global  => null,
          Depends => ((Info, Valid) => (Buf, G1T_Off, G1T_Len, Hdr, Index)),
          Pre     => Buf'First = 0
                     and then Buf'Length <= 512_000_000
                     and then G1T_Off <= Buf'Last
                     and then G1T_Len <= Buf'Last - G1T_Off + 1
                     and then Hdr.Tex_Count <= Max_G1T_Textures
                     and then Index < Hdr.Tex_Count,
          Post    => (if Valid then
                         Info in Valid_G1T_Tex_Info
                         and then Info.Header_Off >= G1T_Off
                         and then Info.Data_Off <= G1T_Off + G1T_Len
                         and then Info.Data_Size <= G1T_Off + G1T_Len - Info.Data_Off);

   procedure Parse_DDS_Header
     (Buf   : Byte_Array;
      Info  : out DDS_Header_Info;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Info, Valid) => Buf),
          Pre     => Buf'First = 0 and then Buf'Length <= 256_000_000,
          Post    => (if Valid then
                         Info in Valid_DDS_Header_Info
                         and then Info.Expected_Bytes <= Buf'Length - Info.Data_Offset);

   procedure Build_DDS_Header
     (Width   : Positive;
      Height  : Positive;
      Mips    : Positive;
      Fmt     : G1T_Format_Kind;
      Out_Buf : out DDS_Header_Buffer;
      Out_Len : out Natural)
     with Global  => null,
          Depends => (Out_Buf => (Width, Height, Mips, Fmt),
                      Out_Len => Fmt),
          Pre     => Width <= Max_Tex_Dim
                     and then Height <= Max_Tex_Dim
                     and then Mips <= Max_Mip_Levels,
          Post    => Out_Len = 128 or else Out_Len = 148;

end Lunar_GMPK_Core;
