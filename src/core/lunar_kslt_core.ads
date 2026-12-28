pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_KSLT_Core is

   KSLT_Header_Size     : constant := 64;  --  0x40
   KSLT_Table1_Stride   : constant := 56;  --  0x38
   KSLT_Table2_Stride   : constant := 20;  --  0x14
   KSLT_Tex_Header_Size : constant := 72;  --  0x48
   KSLT_Max_Entries     : constant := 4096;

   subtype KSLT_Entry_Count is Natural range 0 .. KSLT_Max_Entries;

   type KSLT_Header is record
      Entry_Count    : KSLT_Entry_Count := 0;
      Payload_Size   : Unsigned_32 := 0;
      Table1_Size    : Unsigned_32 := 0;
      String_Size    : Unsigned_32 := 0;
      Table2_Offset  : Natural := 0;
      Strings_Offset : Natural := 0;
      Data_Start     : Natural := 0;
   end record;

   type KSLT_Tex_Info is record
      Pixel_Format : Unsigned_32 := 0; --  3 = BC3 / DXT5
      Width        : Unsigned_16 := 0;
      Height       : Unsigned_16 := 0;
      Data_Size    : Unsigned_32 := 0;
      Row_Pitch    : Unsigned_32 := 0;
      Header_Off   : Natural := 0;
      Pixel_Off    : Natural := 0;
   end record;

   type RGBA_Pixel is record
      R, G, B, A : Unsigned_8 := 0;
   end record;

   subtype Block_Pixel_Index is Natural range 0 .. 15;
   type RGBA_4x4_Block is array (Block_Pixel_Index) of RGBA_Pixel;
   subtype BC3_Block is Byte_Array (0 .. 15);

   --  Validate and parse a TLSK4100 container header.
   procedure Parse_Header
     (Buf   : Byte_Array;
      Hdr   : out KSLT_Header;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Hdr, Valid) => Buf),
          Pre     => Buf'First = 0 and then Buf'Length <= 16_777_216,
          Post    => (if Valid then
                         Hdr.Entry_Count in 1 .. KSLT_Max_Entries
                         and then Hdr.Table2_Offset <= Hdr.Strings_Offset
                         and then Hdr.Strings_Offset <= Hdr.Data_Start
                         and then Hdr.Data_Start <= Buf'Length);

   --  Read texture entry metadata for Index in 0 .. Hdr.Entry_Count - 1.
   procedure Get_Entry_Tex_Info
     (Buf   : Byte_Array;
      Hdr   : KSLT_Header;
      Index : Natural;
      Info  : out KSLT_Tex_Info;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Info, Valid) => (Buf, Hdr, Index)),
          Pre     => Buf'First = 0
                     and then Buf'Length <= 16_777_216
                     and then Hdr.Entry_Count > 0
                     and then Index < Hdr.Entry_Count,
          Post    => (if Valid then
                         Info.Pixel_Off = Info.Header_Off + KSLT_Tex_Header_Size
                         and then Info.Pixel_Off <= Buf'Length
                         and then Info.Data_Size <= Unsigned_32 (Buf'Length - Info.Pixel_Off));

   --  Pure-SPARK BC3 (DXT5) 4x4 block encoder for crisp UI glyph synthesis.
   function Encode_BC3_Block (Block : RGBA_4x4_Block) return BC3_Block
     with Global => null;

   --  FNV-1a 64-bit hash used for DXBC pixel shader & texture identification.
   function Hash_FNV1a_64 (Buf : Byte_Array) return Unsigned_64
     with Global => null;

end Lunar_KSLT_Core;
