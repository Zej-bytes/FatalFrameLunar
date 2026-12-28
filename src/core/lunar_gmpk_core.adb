pragma SPARK_Mode (On);

package body Lunar_GMPK_Core is

   function Decode_G1T_Format (B : Unsigned_8) return G1T_Format_Kind is
   begin
      case B is
         when 16#01# => return G1T_RGBA8;
         when 16#59# => return G1T_BC1;
         when 16#5B# => return G1T_BC3;
         when 16#5F# => return G1T_BC7;
         when others => return G1T_Unknown;
      end case;
   end Decode_G1T_Format;

   function Encode_G1T_Format (F : G1T_Format_Kind) return Unsigned_8 is
   begin
      case F is
         when G1T_RGBA8   => return 16#01#;
         when G1T_BC1     => return 16#59#;
         when G1T_BC3     => return 16#5B#;
         when G1T_BC7     => return 16#5F#;
         when G1T_Unknown => return 16#00#;
      end case;
   end Encode_G1T_Format;

   function Is_Valid_Power_Of_Two (Dim : Natural) return Boolean is
   begin
      return Dim = 1 or else Dim = 2 or else Dim = 4 or else Dim = 8
        or else Dim = 16 or else Dim = 32 or else Dim = 64 or else Dim = 128
        or else Dim = 256 or else Dim = 512 or else Dim = 1024
        or else Dim = 2048 or else Dim = 4096;
   end Is_Valid_Power_Of_Two;

   function Log2_Dim (Dim : Positive) return Natural is
   begin
      case Dim is
         when 1    => return 0;
         when 2    => return 1;
         when 4    => return 2;
         when 8    => return 3;
         when 16   => return 4;
         when 32   => return 5;
         when 64   => return 6;
         when 128  => return 7;
         when 256  => return 8;
         when 512  => return 9;
         when 1024 => return 10;
         when 2048 => return 11;
         when 4096 => return 12;
         when others => return 0;
      end case;
   end Log2_Dim;

   function Compute_Mip_Chain_Bytes
     (Width  : Positive;
      Height : Positive;
      Mips   : Positive;
      Fmt    : G1T_Format_Kind) return Natural
   is
      CW    : Positive := Width;
      CH    : Positive := Height;
      Total : Integer_64 := 0;
      Level : Integer_64;
      BW, BH : Integer_64;
   begin
      if Fmt = G1T_Unknown then
         return 0;
      end if;

      for M in 1 .. Mips loop
         pragma Loop_Invariant (CW <= Max_Tex_Dim and CH <= Max_Tex_Dim);
         pragma Loop_Invariant (Total >= 0 and Total <= Integer_64 (M - 1) * 67_108_864);
         if Fmt = G1T_RGBA8 then
            Level := Integer_64 (CW) * Integer_64 (CH) * 4;
         else
            BW := Integer_64 ((CW + 3) / 4);
            BH := Integer_64 ((CH + 3) / 4);
            if Fmt = G1T_BC1 then
               Level := BW * BH * 8;
            else
               Level := BW * BH * 16;
            end if;
         end if;

         if Total <= 100_000_000 - Level then
            Total := Total + Level;
         else
            return 100_000_000;
         end if;

         if CW > 1 then
            CW := CW / 2;
         end if;
         if CH > 1 then
            CH := CH / 2;
         end if;
      end loop;

      return Natural (Total);
   end Compute_Mip_Chain_Bytes;

   procedure Parse_GMPK_Header
     (Buf   : Byte_Array;
      Hdr   : out GMPK_Header;
      Valid : out Boolean)
   is
      M0, M1, Hdr_U, Cnt_U : Unsigned_32;
      Table_Bytes          : Natural;
   begin
      Hdr   := (0, 0);
      Valid := False;
      if Buf'Length < 48 then
         return;
      end if;

      M0 := Read_U32_LE (Buf, 0);
      M1 := Read_U32_LE (Buf, 4);
      if M0 /= Magic_GMPK_Lo or else M1 /= Magic_GMPK_Hi then
         return;
      end if;

      Hdr_U := Read_U32_LE (Buf, 12);
      Cnt_U := Read_U32_LE (Buf, 28);
      if Hdr_U < 32 or else Hdr_U > Unsigned_32 (Buf'Last) then
         return;
      end if;
      if Cnt_U = 0 or else Cnt_U > Max_GMPK_Entries then
         return;
      end if;

      Table_Bytes := (Natural (Cnt_U) + 1) * 8;
      if Natural (Hdr_U) > Buf'Last - Table_Bytes + 1 then
         return;
      end if;

      Hdr :=
        (Header_Size => Natural (Hdr_U),
         Entry_Count => Natural (Cnt_U));
      Valid := True;
   end Parse_GMPK_Header;

   procedure Read_GMPK_Entry
     (Buf   : Byte_Array;
      Hdr   : GMPK_Header;
      Index : Natural;
      Ent   : out GMPK_Entry;
      Valid : out Boolean)
   is
      Slot_Off : Natural;
      Rel_U    : Unsigned_32;
      Sz_U     : Unsigned_32;
   begin
      Ent   := (0, 0, 0);
      Valid := False;
      if Index > Natural'Last / 8 - 2 then
         return;
      end if;
      if Hdr.Header_Size > Buf'Last - (Index + 1) * 8 + 1 then
         return;
      end if;

      Slot_Off := Hdr.Header_Size + Index * 8;
      if Slot_Off > Buf'Last - 7 then
         return;
      end if;

      Rel_U := Read_U32_LE (Buf, Slot_Off);
      Sz_U  := Read_U32_LE (Buf, Slot_Off + 4);

      if Rel_U > Unsigned_32 (Buf'Last - Hdr.Header_Size) then
         return;
      end if;

      declare
         F_Off : constant Natural := Hdr.Header_Size + Natural (Rel_U);
      begin
         if Sz_U > Unsigned_32 (Buf'Last - F_Off + 1) then
            return;
         end if;
         Ent :=
           (Rel_Offset  => Natural (Rel_U),
            Size        => Natural (Sz_U),
            File_Offset => F_Off);
         Valid := True;
      end;
   end Read_GMPK_Entry;

   procedure Find_G1MG_Submesh_Table
     (Buf       : Byte_Array;
      G1M_Off   : Natural;
      G1M_Size  : Natural;
      Table_Off : out Natural;
      Count     : out Natural;
      Stride    : out Natural;
      Found     : out Boolean)
   is
      G1M_End : Natural;
      Hdr_Sz  : Unsigned_32;
      Sec_Cnt : Unsigned_32;
      Cur     : Natural;
   begin
      Table_Off := 0;
      Count     := 0;
      Stride    := 0;
      Found     := False;

      if G1M_Size < 32 then
         return;
      end if;
      G1M_End := G1M_Off + G1M_Size - 1;

      if Read_U32_LE (Buf, G1M_Off) /= Magic_G1M then
         return;
      end if;

      Hdr_Sz  := Read_U32_LE (Buf, G1M_Off + 12);
      Sec_Cnt := Read_U32_LE (Buf, G1M_Off + 20);
      if Hdr_Sz < 24 or else Hdr_Sz > Unsigned_32 (G1M_Size) or else Sec_Cnt > 64 then
         return;
      end if;

      Cur := G1M_Off + Natural (Hdr_Sz);
      for SI in 1 .. Natural (Sec_Cnt) loop
         pragma Loop_Invariant (Cur >= G1M_Off and Cur <= G1M_End + 1);
         if Cur > G1M_End or else G1M_End - Cur + 1 < 12 then
            return;
         end if;

         declare
            Sec_Magic : constant Unsigned_32 := Read_U32_LE (Buf, Cur);
            Sec_Sz_U  : constant Unsigned_32 := Read_U32_LE (Buf, Cur + 8);
            Sec_End   : Natural;
         begin
            if Sec_Sz_U < 12 or else Sec_Sz_U > Unsigned_32 (G1M_End - Cur + 1) then
               return;
            end if;
            Sec_End := Cur + Natural (Sec_Sz_U) - 1;

            if Sec_Magic = Magic_G1MG and then Sec_Sz_U >= 16#30# then
               declare
                  Sub_Cnt_U : constant Unsigned_32 := Read_U32_LE (Buf, Cur + 16#2C#);
                  SC        : Natural := Cur + 16#30#;
               begin
                  if Sub_Cnt_U <= 64 then
                     for J in 1 .. Natural (Sub_Cnt_U) loop
                        pragma Loop_Invariant (SC >= Cur + 16#30# and SC <= Sec_End + 1);
                        if SC > Sec_End or else Sec_End - SC + 1 < 12 then
                           exit;
                        end if;
                        declare
                           CType : constant Unsigned_32 := Read_U32_LE (Buf, SC);
                           CSize : constant Unsigned_32 := Read_U32_LE (Buf, SC + 4);
                           CCnt  : constant Unsigned_32 := Read_U32_LE (Buf, SC + 8);
                        begin
                           if CSize < 12 or else CSize > Unsigned_32 (Sec_End - SC + 1) then
                              exit;
                           end if;
                           if CType = G1MG_Chunk_Submesh
                             and then CCnt > 0
                             and then CCnt <= Max_G1M_Submeshes
                           then
                              declare
                                 Payload : constant Natural := Natural (CSize) - 12;
                                 Strd    : constant Natural := Payload / Natural (CCnt);
                              begin
                                 if Strd >= 56 and then Strd * Natural (CCnt) = Payload then
                                    pragma Assert (Natural (CCnt) * Strd = Payload);
                                    Table_Off := SC + 12;
                                    Count     := Natural (CCnt);
                                    Stride    := Strd;
                                    Found     := True;
                                    return;
                                 end if;
                              end;
                           end if;
                           SC := SC + Natural (CSize);
                        end;
                     end loop;
                  end if;
               end;
            end if;

            Cur := Cur + Natural (Sec_Sz_U);
         end;
      end loop;
   end Find_G1MG_Submesh_Table;

   procedure Parse_G1T_Header
     (Buf     : Byte_Array;
      G1T_Off : Natural;
      G1T_Len : Natural;
      Hdr     : out G1T_Header;
      Valid   : out Boolean)
   is
      Tot_U, Tbl_U, Cnt_U : Unsigned_32;
   begin
      Hdr   := (0, 0, 0);
      Valid := False;
      if G1T_Len < 24 then
         return;
      end if;

      if Read_U32_LE (Buf, G1T_Off) /= Magic_G1T then
         return;
      end if;

      Tot_U := Read_U32_LE (Buf, G1T_Off + 8);
      Tbl_U := Read_U32_LE (Buf, G1T_Off + 12);
      Cnt_U := Read_U32_LE (Buf, G1T_Off + 16);

      if Tot_U < 24 or else Tot_U > Unsigned_32 (G1T_Len) then
         return;
      end if;
      if Cnt_U = 0 or else Cnt_U > Max_G1T_Textures then
         return;
      end if;
      if Tbl_U < 20 or else Tbl_U > Tot_U then
         return;
      end if;
      if Natural (Tot_U) - Natural (Tbl_U) < Natural (Cnt_U) * 4 then
         return;
      end if;

      Hdr :=
        (Total_Size => Natural (Tot_U),
         Table_Off  => Natural (Tbl_U),
         Tex_Count  => Natural (Cnt_U));
      Valid := True;
   end Parse_G1T_Header;

   procedure Parse_G1T_Tex_Info
     (Buf     : Byte_Array;
      G1T_Off : Natural;
      G1T_Len : Natural;
      Hdr     : G1T_Header;
      Index   : Natural;
      Info    : out G1T_Tex_Info;
      Valid   : out Boolean)
   is
      G1T_End : Natural;
      Tbl_Abs : Natural;
      Rel_0   : Unsigned_32;
      Rel_1   : Unsigned_32;
      Span    : Natural;
      H_Abs   : Natural;
      H_Sz    : Natural := 8;
      Mip_Raw : Natural;
      W_Log   : Natural;
      H_Log   : Natural;
      W_Val   : Positive;
      H_Val   : Positive;
      Fmt_B   : Unsigned_8;
      Fmt_K   : G1T_Format_Kind;
   begin
      Info  := (0, 0, 0, 0, 1, 1, 1, G1T_Unknown, 0);
      Valid := False;

      if G1T_Len < 24 or else Hdr.Total_Size > G1T_Len
        or else Hdr.Table_Off > Hdr.Total_Size
        or else Hdr.Total_Size - Hdr.Table_Off < Hdr.Tex_Count * 4
      then
         return;
      end if;

      G1T_End := G1T_Off + Hdr.Total_Size - 1;
      Tbl_Abs := G1T_Off + Hdr.Table_Off;
      Rel_0   := Read_U32_LE (Buf, Tbl_Abs + Index * 4);

      if Index + 1 < Hdr.Tex_Count then
         Rel_1 := Read_U32_LE (Buf, Tbl_Abs + (Index + 1) * 4);
      else
         Rel_1 := Unsigned_32 (Hdr.Total_Size - Hdr.Table_Off);
      end if;

      if Rel_1 <= Rel_0 or else Rel_1 > Unsigned_32 (Hdr.Total_Size - Hdr.Table_Off) then
         return;
      end if;

      Span  := Natural (Rel_1 - Rel_0);
      H_Abs := Tbl_Abs + Natural (Rel_0);
      if Span < 8 or else H_Abs > G1T_End - 7 then
         return;
      end if;

      --  Check bit 4 (0x10) of byte 7 for extended G1T texture header
      if (Buf (H_Abs + 7) and 16#10#) /= 0 then
         if Span < 12 or else H_Abs > G1T_End - 11 then
            return;
         end if;
         declare
            Ext_U : constant Unsigned_32 := Read_U32_LE (Buf, H_Abs + 8);
         begin
            if Ext_U < 4 or else Ext_U > 256 or else Natural (Ext_U) > Span - 8 then
               return;
            end if;
            H_Sz := 8 + Natural (Ext_U);
         end;
      end if;

      --  Retail G1T assets occasionally store 0 in the upper mip nibble to
      --  denote a single base surface; clamp out-of-range nibbles defensively.
      Mip_Raw := Natural (Shift_Right (Buf (H_Abs), 4));
      if Mip_Raw = 0 or else Mip_Raw > Max_Mip_Levels then
         Mip_Raw := 1;
      end if;

      Fmt_B := Buf (H_Abs + 1);
      Fmt_K := Decode_G1T_Format (Fmt_B);

      W_Log := Natural (Buf (H_Abs + 2) and 16#0F#);
      H_Log := Natural (Shift_Right (Buf (H_Abs + 2), 4));
      if W_Log > 12 or else H_Log > 12 then
         return;
      end if;

      declare
         type Pow2_Lut is array (0 .. 12) of Positive;
         Pow2 : constant Pow2_Lut :=
           [1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096];
      begin
         W_Val := Pow2 (W_Log);
         H_Val := Pow2 (H_Log);
      end;

      Info :=
        (Header_Off  => H_Abs,
         Header_Size => H_Sz,
         Data_Off    => H_Abs + H_Sz,
         Data_Size   => Span - H_Sz,
         Width       => W_Val,
         Height      => H_Val,
         Mip_Count   => Mip_Raw,
         Fmt         => Fmt_K,
         Fmt_Byte    => Fmt_B);
      Valid := True;
   end Parse_G1T_Tex_Info;

   procedure Parse_DDS_Header
     (Buf   : Byte_Array;
      Info  : out DDS_Header_Info;
      Valid : out Boolean)
   is
      H_U, W_U, Mip_U, PF_Flags, FourCC, Bit_Cnt : Unsigned_32;
      Fmt   : G1T_Format_Kind;
      D_Off : Natural := 128;
      Mips  : Positive := 1;
      Exp   : Natural;
   begin
      Info  := (1, 1, 1, G1T_Unknown, 0, 0);
      Valid := False;

      if Buf'Length < 128 then
         return;
      end if;
      if Read_U32_LE (Buf, 0) /= Magic_DDS or else Read_U32_LE (Buf, 4) /= 124 then
         return;
      end if;

      H_U      := Read_U32_LE (Buf, 12);
      W_U      := Read_U32_LE (Buf, 16);
      Mip_U    := Read_U32_LE (Buf, 28);
      PF_Flags := Read_U32_LE (Buf, 80);
      FourCC   := Read_U32_LE (Buf, 84);
      Bit_Cnt  := Read_U32_LE (Buf, 88);

      if W_U = 0 or else W_U > Max_Tex_Dim or else H_U = 0 or else H_U > Max_Tex_Dim then
         return;
      end if;
      if not Is_Valid_Power_Of_Two (Natural (W_U))
        or else not Is_Valid_Power_Of_Two (Natural (H_U))
      then
         return;
      end if;

      if Mip_U >= 1 and then Mip_U <= Max_Mip_Levels then
         Mips := Positive (Mip_U);
      elsif Mip_U > Max_Mip_Levels then
         return;
      end if;

      if (PF_Flags and 16#04#) /= 0 then
         if FourCC = FourCC_DXT1 then
            Fmt := G1T_BC1;
         elsif FourCC = FourCC_DXT5 then
            Fmt := G1T_BC3;
         elsif FourCC = FourCC_DX10 then
            if Buf'Length < 148 then
               return;
            end if;
            D_Off := 148;
            declare
               DXGI_Fmt : constant Unsigned_32 := Read_U32_LE (Buf, 128);
            begin
               case DXGI_Fmt is
                  when 28 | 29 => Fmt := G1T_RGBA8;
                  when 71 | 72 => Fmt := G1T_BC1;
                  when 77 | 78 => Fmt := G1T_BC3;
                  when 98 | 99 => Fmt := G1T_BC7;
                  when others  => return;
               end case;
            end;
         else
            return;
         end if;
      elsif (PF_Flags and 16#40#) /= 0 and then Bit_Cnt = 32 then
         Fmt := G1T_RGBA8;
      else
         return;
      end if;

      Exp := Compute_Mip_Chain_Bytes (Positive (W_U), Positive (H_U), Mips, Fmt);
      if Exp = 0 or else Buf'Length - D_Off < Exp then
         return;
      end if;

      Info :=
        (Width          => Positive (W_U),
         Height         => Positive (H_U),
         Mip_Count      => Mips,
         Fmt            => Fmt,
         Data_Offset    => D_Off,
         Expected_Bytes => Exp);
      Valid := True;
   end Parse_DDS_Header;

   procedure Build_DDS_Header
     (Width   : Positive;
      Height  : Positive;
      Mips    : Positive;
      Fmt     : G1T_Format_Kind;
      Out_Buf : out DDS_Header_Buffer;
      Out_Len : out Natural)
   is
      Pitch_Or_Lin : Unsigned_32;
      Flags        : Unsigned_32 := 16#0000_1007#; --  CAPS | HEIGHT | WIDTH | PIXELFORMAT
      Caps         : Unsigned_32 := 16#0000_1000#; --  TEXTURE
   begin
      Out_Buf := [others => 0];
      Out_Len := 128;

      if Mips > 1 then
         Flags := Flags or 16#0002_0000#; --  MIPMAPCOUNT
         Caps  := Caps  or 16#0040_0008#; --  COMPLEX | MIPMAP
      end if;

      if Fmt = G1T_RGBA8 then
         Flags        := Flags or 16#0000_0008#; --  PITCH
         Pitch_Or_Lin := Unsigned_32 (Width) * 4;
      else
         Flags := Flags or 16#0008_0000#; --  LINEARSIZE
         declare
            BW  : constant Unsigned_32 := Unsigned_32 ((Width + 3) / 4);
            BH  : constant Unsigned_32 := Unsigned_32 ((Height + 3) / 4);
            Bsz : constant Unsigned_32 := (if Fmt = G1T_BC1 then 8 else 16);
         begin
            Pitch_Or_Lin := BW * BH * Bsz;
         end;
      end if;

      Write_U32_LE (Out_Buf, 0, Magic_DDS);
      Write_U32_LE (Out_Buf, 4, 124);
      Write_U32_LE (Out_Buf, 8, Flags);
      Write_U32_LE (Out_Buf, 12, Unsigned_32 (Height));
      Write_U32_LE (Out_Buf, 16, Unsigned_32 (Width));
      Write_U32_LE (Out_Buf, 20, Pitch_Or_Lin);
      Write_U32_LE (Out_Buf, 28, Unsigned_32 (Mips));
      Write_U32_LE (Out_Buf, 76, 32); --  ddspf.dwSize

      case Fmt is
         when G1T_BC1 =>
            Write_U32_LE (Out_Buf, 80, 16#04#); --  DDPF_FOURCC
            Write_U32_LE (Out_Buf, 84, FourCC_DXT1);
         when G1T_BC3 =>
            Write_U32_LE (Out_Buf, 80, 16#04#);
            Write_U32_LE (Out_Buf, 84, FourCC_DXT5);
         when G1T_BC7 =>
            Write_U32_LE (Out_Buf, 80, 16#04#);
            Write_U32_LE (Out_Buf, 84, FourCC_DX10);
            Write_U32_LE (Out_Buf, 128, 98); --  DXGI_FORMAT_BC7_UNORM
            Write_U32_LE (Out_Buf, 132, 3);  --  D3D10_RESOURCE_DIMENSION_TEXTURE2D
            Write_U32_LE (Out_Buf, 140, 1);  --  arraySize
            Out_Len := 148;
         when G1T_RGBA8 | G1T_Unknown =>
            Write_U32_LE (Out_Buf, 80, 16#41#); --  DDPF_RGB | DDPF_ALPHAPIXELS
            Write_U32_LE (Out_Buf, 88, 32);
            Write_U32_LE (Out_Buf, 92, 16#0000_00FF#);
            Write_U32_LE (Out_Buf, 96, 16#0000_FF00#);
            Write_U32_LE (Out_Buf, 100, 16#00FF_0000#);
            Write_U32_LE (Out_Buf, 104, 16#FF00_0000#);
      end case;

      Write_U32_LE (Out_Buf, 108, Caps);
   end Build_DDS_Header;

end Lunar_GMPK_Core;
