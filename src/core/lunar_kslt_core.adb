pragma SPARK_Mode (On);

package body Lunar_KSLT_Core is

   procedure Parse_Header
     (Buf   : Byte_Array;
      Hdr   : out KSLT_Header;
      Valid : out Boolean)
   is
      Magic : constant String (1 .. 8) := "TLSK4100";
   begin
      Hdr   := (others => <>);
      Valid := False;

      if Buf'Length < KSLT_Header_Size then
         return;
      end if;

      for I in 0 .. 7 loop
         pragma Loop_Invariant (I in 0 .. 7);
         if Buf (I) /= Unsigned_8 (Character'Pos (Magic (1 + I))) then
            return;
         end if;
      end loop;

      declare
         Raw_N   : constant Unsigned_32 := Read_U32_LE (Buf, 8);
         Pay_Sz  : constant Unsigned_32 := Read_U32_LE (Buf, 12);
         T1_Sz   : constant Unsigned_32 := Read_U32_LE (Buf, 16);
         Str_Sz  : constant Unsigned_32 := Read_U32_LE (Buf, 20);
      begin
         if Raw_N = 0 or else Raw_N > Unsigned_32 (KSLT_Max_Entries) then
            return;
         end if;
         if T1_Sz > 1_048_576 or else Str_Sz > 1_048_576 then
            return;
         end if;

         declare
            N      : constant KSLT_Entry_Count := KSLT_Entry_Count (Raw_N);
            T2_Off : constant Natural := KSLT_Header_Size + Natural (T1_Sz);
            T2_Sz  : constant Natural := N * KSLT_Table2_Stride;
            S_Off  : constant Natural := T2_Off + T2_Sz;
            D_Off  : constant Natural := S_Off + Natural (Str_Sz);
         begin
            if D_Off > Buf'Length then
               return;
            end if;
            Hdr :=
              (Entry_Count    => N,
               Payload_Size   => Pay_Sz,
               Table1_Size    => T1_Sz,
               String_Size    => Str_Sz,
               Table2_Offset  => T2_Off,
               Strings_Offset => S_Off,
               Data_Start     => D_Off);
            Valid := True;
         end;
      end;
   end Parse_Header;

   procedure Get_Entry_Tex_Info
     (Buf   : Byte_Array;
      Hdr   : KSLT_Header;
      Index : Natural;
      Info  : out KSLT_Tex_Info;
      Valid : out Boolean)
   is
      T2_Pos : Natural;
   begin
      Info  := (others => <>);
      Valid := False;

      if Hdr.Table2_Offset > 16_777_216 - KSLT_Max_Entries * KSLT_Table2_Stride then
         return;
      end if;

      T2_Pos := Hdr.Table2_Offset + Index * KSLT_Table2_Stride;
      if T2_Pos > Buf'Length or else Buf'Length - T2_Pos < 4 then
         return;
      end if;

      declare
         Raw_Off : constant Unsigned_32 := Read_U32_LE (Buf, T2_Pos);
      begin
         if Raw_Off > Unsigned_32 (Buf'Length) then
            return;
         end if;
         declare
            Off : constant Natural := Natural (Raw_Off);
         begin
            if Off > Buf'Length or else Buf'Length - Off < KSLT_Tex_Header_Size then
               return;
            end if;
            declare
               Fmt     : constant Unsigned_32 := Read_U32_LE (Buf, Off);
               W       : constant Unsigned_16 := Read_U16_LE (Buf, Off + 4);
               H       : constant Unsigned_16 := Read_U16_LE (Buf, Off + 6);
               D_Sz    : constant Unsigned_32 := Read_U32_LE (Buf, Off + 28);
               R_Pitch : constant Unsigned_32 := Read_U32_LE (Buf, Off + 32);
               Pix_Off : constant Natural := Off + KSLT_Tex_Header_Size;
            begin
               if D_Sz > Unsigned_32 (Buf'Length - Pix_Off) then
                  return;
               end if;
               Info :=
                 (Pixel_Format => Fmt,
                  Width        => W,
                  Height       => H,
                  Data_Size    => D_Sz,
                  Row_Pitch    => R_Pitch,
                  Header_Off   => Off,
                  Pixel_Off    => Pix_Off);
               Valid := True;
            end;
         end;
      end;
   end Get_Entry_Tex_Info;

   function To_RGB565 (R, G, B : Unsigned_8) return Unsigned_16 is
      R5 : constant Unsigned_16 := Shift_Right (Unsigned_16 (R), 3);
      G6 : constant Unsigned_16 := Shift_Right (Unsigned_16 (G), 2);
      B5 : constant Unsigned_16 := Shift_Right (Unsigned_16 (B), 3);
   begin
      return Shift_Left (R5, 11) or Shift_Left (G6, 5) or B5;
   end To_RGB565;

   function Encode_BC3_Block (Block : RGBA_4x4_Block) return BC3_Block is
      Out_Blk : BC3_Block := [others => 0];
      Min_A   : Unsigned_8 := 255;
      Max_A   : Unsigned_8 := 0;
      Min_Lum : Natural := 1_000_000;
      Max_Lum : Natural := 0;
      Min_Px  : RGBA_Pixel := (0, 0, 0, 0);
      Max_Px  : RGBA_Pixel := (255, 255, 255, 255);
   begin
      for I in Block_Pixel_Index loop
         pragma Loop_Invariant (Max_Lum <= 255_000);
         pragma Loop_Invariant (Min_Lum <= 1_000_000);
         pragma Loop_Invariant
           (for all K in 0 .. I - 1 => Block (K).A <= Max_A and Block (K).A >= Min_A);
         declare
            Lum : constant Natural :=
              Natural (Block (I).R) * 299
              + Natural (Block (I).G) * 587
              + Natural (Block (I).B) * 114;
         begin
            if Block (I).A < Min_A then
               Min_A := Block (I).A;
            end if;
            if Block (I).A > Max_A then
               Max_A := Block (I).A;
            end if;
            if Block (I).A > 0 then
               if Lum <= Min_Lum then
                  Min_Lum := Lum;
                  Min_Px  := Block (I);
               end if;
               if Lum >= Max_Lum then
                  Max_Lum := Lum;
                  Max_Px  := Block (I);
               end if;
            end if;
         end;
      end loop;

      --  1) Encode BC3 alpha block (8 bytes): alpha0 >= alpha1 => 8-level ramp
      Out_Blk (0) := Max_A;
      Out_Blk (1) := Min_A;
      declare
         A_Bits : Unsigned_64 := 0;
         A_Span : constant Natural := Natural (Max_A) - Natural (Min_A);
      begin
         for I in Block_Pixel_Index loop
            pragma Loop_Invariant (I in Block_Pixel_Index);
            declare
               A_Val : constant Natural := Natural (Block (I).A);
               Code  : Unsigned_64;
            begin
               if A_Span = 0 then
                  Code := 0;
               else
                  declare
                     --  Level 0 = Max_A (7/7), Level 7 = Min_A (0/7)
                     Dist : constant Natural := Natural (Max_A) - A_Val;
                     Step : constant Natural := (Dist * 7 + A_Span / 2) / A_Span;
                  begin
                     case Step is
                        when 0      => Code := 0;
                        when 1      => Code := 2;
                        when 2      => Code := 3;
                        when 3      => Code := 4;
                        when 4      => Code := 5;
                        when 5      => Code := 6;
                        when 6      => Code := 7;
                        when others => Code := 1;
                     end case;
                  end;
               end if;
               A_Bits := A_Bits or Shift_Left (Code, I * 3);
            end;
         end loop;

         for B in 0 .. 5 loop
            pragma Loop_Invariant (B in 0 .. 5);
            Out_Blk (2 + B) :=
              Unsigned_8 (Shift_Right (A_Bits, B * 8) and 16#FF#);
         end loop;
      end;

      --  2) Encode BC3 color block (8 bytes): 4-color opaque mode (c0 > c1)
      declare
         C0 : Unsigned_16 := To_RGB565 (Max_Px.R, Max_Px.G, Max_Px.B);
         C1 : Unsigned_16 := To_RGB565 (Min_Px.R, Min_Px.G, Min_Px.B);
         C_Bits : Unsigned_32 := 0;
         C_Span : constant Natural :=
           (if Max_Lum > Min_Lum then Max_Lum - Min_Lum else 0);
      begin
         if C0 < C1 then
            declare
               Tmp : constant Unsigned_16 := C0;
            begin
               C0 := C1;
               C1 := Tmp;
            end;
         elsif C0 = C1 then
            if C0 > 0 then
               C1 := C0 - 1;
            else
               C0 := 1;
            end if;
         end if;

         Write_U16_LE (Out_Blk, 8, C0);
         Write_U16_LE (Out_Blk, 10, C1);

         for I in Block_Pixel_Index loop
            pragma Loop_Invariant (I in Block_Pixel_Index);
            declare
               P    : constant RGBA_Pixel := Block (I);
               Lum  : constant Natural :=
                 Natural (P.R) * 299 + Natural (P.G) * 587 + Natural (P.B) * 114;
               Code : Unsigned_32;
            begin
               if C_Span = 0 or else P.A = 0 then
                  Code := 0;
               else
                  declare
                     Clamped : constant Natural :=
                       (if Lum < Min_Lum then Min_Lum
                        elsif Lum > Max_Lum then Max_Lum
                        else Lum);
                     Dist    : constant Natural := Max_Lum - Clamped;
                     Step    : constant Natural := (Dist * 3 + C_Span / 2) / C_Span;
                  begin
                     case Step is
                        when 0      => Code := 0; --  c0
                        when 1      => Code := 2; --  2/3 c0 + 1/3 c1
                        when 2      => Code := 3; --  1/3 c0 + 2/3 c1
                        when others => Code := 1; --  c1
                     end case;
                  end;
               end if;
               C_Bits := C_Bits or Shift_Left (Code, I * 2);
            end;
         end loop;

         Write_U32_LE (Out_Blk, 12, C_Bits);
      end;

      return Out_Blk;
   end Encode_BC3_Block;

   function Hash_FNV1a_64 (Buf : Byte_Array) return Unsigned_64 is
      Hash  : Unsigned_64 := 16#CBF2_9CE4_8422_2325#;
      Prime : constant Unsigned_64 := 16#0000_0100_0000_01B3#;
   begin
      for I in Buf'Range loop
         Hash := (Hash xor Unsigned_64 (Buf (I))) * Prime;
      end loop;
      return Hash;
   end Hash_FNV1a_64;

end Lunar_KSLT_Core;
