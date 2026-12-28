pragma SPARK_Mode (On);

package body Lunar_KTSR_Core is

   subtype Adapt_Val is Integer_64 range 230 .. 768;
   subtype Coeff_Val is Integer_64 range -512 .. 512;
   type Adapt_Table_T is array (0 .. 15) of Adapt_Val;
   type Coeff_Table_T is array (0 .. 6) of Coeff_Val;

   Adaption_Table : constant Adapt_Table_T :=
     [230, 230, 230, 230, 307, 409, 512, 614,
      768, 614, 512, 409, 307, 230, 230, 230];

   Adapt_Coeff1 : constant Coeff_Table_T := [256, 512, 0, 192, 240, 460, 392];
   Adapt_Coeff2 : constant Coeff_Table_T := [0, -256, 0, 64, 0, -208, -232];

   procedure Write_I16_LE (Buf : in out Byte_Array; Off : Natural; Val : Integer_16)
     with Global  => null,
          Depends => (Buf =>+ (Off, Val)),
          Pre     => Off >= Buf'First and then Off <= Buf'Last - 1
   is
      U : Unsigned_16;
   begin
      if Val < 0 then
         U := Unsigned_16 (Integer_32 (Val) + 65_536);
      else
         U := Unsigned_16 (Val);
      end if;
      Write_U16_LE (Buf, Off, U);
   end Write_I16_LE;

   function Clamp_I16 (V : Integer_64) return Integer_64 is
     (if V < -32_768 then -32_768
      elsif V > 32_767 then 32_767
      else V);

   function Clamp_Delta (D : Integer_64) return Integer_64 is
     (if D < 16 then 16
      elsif D > 32_767 then 32_767
      else D);

   function To_Signed_32 (U : Unsigned_32) return Integer_32 is
     (if U >= 16#8000_0000# then
        Integer_32 (Integer_64 (U) - 4_294_967_296)
      else
        Integer_32 (U));

   procedure Parse_KTSR_Header
     (Buf        : Byte_Array;
      Total_Size : out Natural;
      Valid      : out Boolean)
   is
      Sz_U : Unsigned_32;
   begin
      Total_Size := 0;
      Valid      := False;
      if Buf'Length < 64 then
         return;
      end if;
      if Read_U32_LE (Buf, 0) /= Magic_KTSR then
         return;
      end if;
      Sz_U := Read_U32_LE (Buf, 24);
      if Sz_U < 64 or else Sz_U > Unsigned_32 (Buf'Length) then
         return;
      end if;
      Total_Size := Natural (Sz_U);
      Valid      := True;
   end Parse_KTSR_Header;

   procedure Parse_KTSR_Audio_Entry
     (Buf        : Byte_Array;
      Chunk_Off  : Natural;
      Chunk_Size : Natural;
      Info       : out KTSR_Audio_Info;
      Valid      : out Boolean)
   is
      CID, UID, Subtype_Tag : Unsigned_32;
      Inn_Off, Inn_Len      : Natural;
   begin
      Info  := (0, 0, 0, False, 1, 48_000, 0, -1, 0, 0, 0, 0, 0, 0);
      Valid := False;

      if Chunk_Size < 96 then
         return;
      end if;

      CID := Read_U32_LE (Buf, Chunk_Off);
      if CID /= Chunk_Audio_Entry then
         return;
      end if;
      UID := Read_U32_LE (Buf, Chunk_Off + 8);

      Inn_Off := Chunk_Off + 32;
      Inn_Len := Chunk_Size - 32;
      Subtype_Tag := Read_U32_LE (Buf, Inn_Off);

      if Subtype_Tag = Subtype_Stream_KOVS then
         declare
            Ch_U   : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 12);
            SR_U   : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 24);
            Smp_U  : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 28);
            Loop_U : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 36);
            KOff_U : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 52);
            KSz_U  : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 56);
         begin
            if Ch_U < 1 or else Ch_U > 8 or else SR_U < 8_000 or else SR_U > 192_000 then
               return;
            end if;
            if KOff_U > Unsigned_32 (Natural'Last) or else KSz_U > Unsigned_32 (Natural'Last)
              or else Smp_U > Unsigned_32 (Natural'Last)
            then
               return;
            end if;
            Info :=
              (Chunk_Off        => Chunk_Off,
               Chunk_Size       => Chunk_Size,
               UID              => UID,
               Is_Stream        => True,
               Channels         => Positive (Ch_U),
               Sample_Rate      => Positive (SR_U),
               Num_Samples      => Natural (Smp_U),
               Loop_Start       => To_Signed_32 (Loop_U),
               Stream_KOVS_Off  => Natural (KOff_U),
               Stream_KOVS_Size => Natural (KSz_U),
               Ch0_Off          => 0,
               Ch0_Size         => 0,
               Ch1_Off          => 0,
               Ch1_Size         => 0);
            Valid := True;
         end;

      elsif Subtype_Tag = Subtype_Inline_ADPCM then
         if Inn_Len < 80 then
            return;
         end if;
         declare
            Ch_U      : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 12);
            SR_U      : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 20);
            Smp_U     : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 24);
            Loop_U    : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 32);
            Off_Arr_U : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 48);
            Sz_Arr_U  : constant Unsigned_32 := Read_U32_LE (Buf, Inn_Off + 52);
            C0_Off    : Natural;
            C0_Sz     : Natural;
            C1_Off    : Natural := 0;
            C1_Sz     : Natural := 0;
         begin
            if Ch_U < 1 or else Ch_U > 2 or else SR_U < 8_000 or else SR_U > 192_000 then
               return;
            end if;
            if Smp_U > Unsigned_32 (Natural'Last) then
               return;
            end if;
            if Off_Arr_U > Unsigned_32 (Inn_Len - 8)
              or else Sz_Arr_U > Unsigned_32 (Inn_Len - 8)
            then
               return;
            end if;

            declare
               O0_U : constant Unsigned_32 :=
                 Read_U32_LE (Buf, Inn_Off + Natural (Off_Arr_U));
               S0_U : constant Unsigned_32 :=
                 Read_U32_LE (Buf, Inn_Off + Natural (Sz_Arr_U));
            begin
               if O0_U > Unsigned_32 (Inn_Len)
                 or else S0_U > Unsigned_32 (Inn_Len - Natural (O0_U))
               then
                  return;
               end if;
               C0_Off := Inn_Off + Natural (O0_U);
               C0_Sz  := Natural (S0_U);
               pragma Assert (Natural (S0_U) <= Inn_Len - Natural (O0_U));
               pragma Assert (C0_Off <= Chunk_Off + Chunk_Size);
               pragma Assert (C0_Sz <= Chunk_Off + Chunk_Size - C0_Off);
            end;

            if Ch_U = 2 then
               declare
                  O1_U : constant Unsigned_32 :=
                    Read_U32_LE (Buf, Inn_Off + Natural (Off_Arr_U) + 4);
                  S1_U : constant Unsigned_32 :=
                    Read_U32_LE (Buf, Inn_Off + Natural (Sz_Arr_U) + 4);
               begin
                  if O1_U > Unsigned_32 (Inn_Len)
                    or else S1_U > Unsigned_32 (Inn_Len - Natural (O1_U))
                  then
                     return;
                  end if;
                  C1_Off := Inn_Off + Natural (O1_U);
                  C1_Sz  := Natural (S1_U);
                  pragma Assert (Natural (S1_U) <= Inn_Len - Natural (O1_U));
                  pragma Assert (C1_Off <= Chunk_Off + Chunk_Size);
                  pragma Assert (C1_Sz <= Chunk_Off + Chunk_Size - C1_Off);
               end;
            end if;

            Info :=
              (Chunk_Off        => Chunk_Off,
               Chunk_Size       => Chunk_Size,
               UID              => UID,
               Is_Stream        => False,
               Channels         => Positive (Ch_U),
               Sample_Rate      => Positive (SR_U),
               Num_Samples      => Natural (Smp_U),
               Loop_Start       => To_Signed_32 (Loop_U),
               Stream_KOVS_Off  => 0,
               Stream_KOVS_Size => 0,
               Ch0_Off          => C0_Off,
               Ch0_Size         => C0_Sz,
               Ch1_Off          => C1_Off,
               Ch1_Size         => C1_Sz);
            Valid := True;
         end;
      end if;
   end Parse_KTSR_Audio_Entry;

   procedure Apply_KOVS_XOR
     (Buf        : in out Byte_Array;
      First_Byte : Natural;
      Count      : Natural)
   is
      Lim : constant Natural := (if Count < 256 then Count else 256);
   begin
      if Lim = 0 then
         return;
      end if;
      for I in 0 .. Lim - 1 loop
         Buf (First_Byte + I) := Buf (First_Byte + I) xor Unsigned_8 (I);
      end loop;
   end Apply_KOVS_XOR;

   procedure Build_KOVS_Header
     (Ogg_Size   : Unsigned_32;
      Loop_Start : Unsigned_32;
      Out_Hdr    : out KOVS_Header_Buffer)
   is
   begin
      Out_Hdr := [others => 0];
      Write_U32_LE (Out_Hdr, 0, Magic_KOVS);
      Write_U32_LE (Out_Hdr, 4, Ogg_Size);
      Write_U32_LE (Out_Hdr, 8, Loop_Start);
      Write_U32_LE (Out_Hdr, 12, 3);
   end Build_KOVS_Header;

   procedure Parse_Ogg_Vorbis_Info
     (Buf   : Byte_Array;
      Info  : out Ogg_Vorbis_Info;
      Valid : out Boolean)
   is
      N_Seg     : Natural;
      Hdr_Off   : Natural;
      Ch_B      : Unsigned_8;
      SR_U      : Unsigned_32;
      Scan_From : Natural;
      Max_Gran  : Unsigned_64 := 0;
   begin
      Info  := (2, 48_000, 0);
      Valid := False;

      if Buf'Length < 58 then
         return;
      end if;
      if Read_U32_LE (Buf, 0) /= Magic_OggS then
         return;
      end if;

      N_Seg   := Natural (Buf (26));
      Hdr_Off := 27 + N_Seg;
      if Hdr_Off > Buf'Last - 29 then
         return;
      end if;

      --  Verify Vorbis I identification packet: 0x01 "vorbis"
      if Buf (Hdr_Off) /= 1
        or else Buf (Hdr_Off + 1) /= Character'Pos ('v')
        or else Buf (Hdr_Off + 2) /= Character'Pos ('o')
        or else Buf (Hdr_Off + 3) /= Character'Pos ('r')
        or else Buf (Hdr_Off + 4) /= Character'Pos ('b')
        or else Buf (Hdr_Off + 5) /= Character'Pos ('i')
        or else Buf (Hdr_Off + 6) /= Character'Pos ('s')
      then
         return;
      end if;

      Ch_B := Buf (Hdr_Off + 11);
      SR_U := Read_U32_LE (Buf, Hdr_Off + 12);
      if Ch_B < 1 or else Ch_B > 8 or else SR_U < 8_000 or else SR_U > 192_000 then
         return;
      end if;

      --  Scan last 65,536 bytes for the final OggS page granule_position (total PCM samples)
      Scan_From := (if Buf'Length > 65_536 then Buf'Length - 65_536 else 0);
      if Buf'Last >= 14 and then Scan_From <= Buf'Last - 14 then
         for P in Scan_From .. Buf'Last - 14 loop
            if Read_U32_LE (Buf, P) = Magic_OggS then
               declare
                  Lo : constant Unsigned_32 := Read_U32_LE (Buf, P + 6);
                  Hi : constant Unsigned_32 := Read_U32_LE (Buf, P + 10);
                  G  : constant Unsigned_64 :=
                    Unsigned_64 (Lo) or Shift_Left (Unsigned_64 (Hi), 32);
               begin
                  if G /= 16#FFFF_FFFF_FFFF_FFFF# and then G > Max_Gran then
                     Max_Gran := G;
                  end if;
               end;
            end if;
         end loop;
      end if;

      Info :=
        (Channels      => Positive (Ch_B),
         Sample_Rate   => Positive (SR_U),
         Total_Samples =>
           (if Max_Gran <= Unsigned_64 (Natural'Last)
            then Natural (Max_Gran)
            else Natural'Last));
      Valid := True;
   end Parse_Ogg_Vorbis_Info;

   procedure Parse_WAV_PCM16
     (Buf   : Byte_Array;
      Info  : out WAV_PCM16_Info;
      Valid : out Boolean)
   is
      Pos      : Natural := 12;
      Got_Fmt  : Boolean := False;
      Got_Data : Boolean := False;
      Ch       : Positive range 1 .. 2 := 1;
      SR       : Positive range 8_000 .. 192_000 := 48_000;
      D_Off    : Natural := 0;
      D_Sz     : Natural := 0;
   begin
      Info  := (1, 48_000, 0, 0, 0);
      Valid := False;

      if Buf'Length < 44 then
         return;
      end if;
      if Read_U32_LE (Buf, 0) /= Magic_RIFF or else Read_U32_LE (Buf, 8) /= Magic_WAVE then
         return;
      end if;

      for Step in 1 .. 64 loop
         pragma Loop_Invariant
           (if Got_Data then D_Off <= Buf'Length and then D_Sz <= Buf'Length - D_Off);
         exit when Pos > Buf'Last - 7;
         declare
            CID  : constant Unsigned_32 := Read_U32_LE (Buf, Pos);
            CSzU : constant Unsigned_32 := Read_U32_LE (Buf, Pos + 4);
         begin
            exit when CSzU > Unsigned_32 (Buf'Last - Pos - 7);
            declare
               CSz : constant Natural := Natural (CSzU);
               Pay : constant Natural := Pos + 8;
            begin
               if CID = Magic_Fmt and then CSz >= 16 then
                  declare
                     Tag : constant Unsigned_16 := Read_U16_LE (Buf, Pay);
                     ChU : constant Unsigned_16 := Read_U16_LE (Buf, Pay + 2);
                     SRU : constant Unsigned_32 := Read_U32_LE (Buf, Pay + 4);
                     BPS : constant Unsigned_16 := Read_U16_LE (Buf, Pay + 14);
                  begin
                     if Tag = 1 and then BPS = 16
                       and then ChU >= 1 and then ChU <= 2
                       and then SRU >= 8_000 and then SRU <= 192_000
                     then
                        Ch      := Positive (ChU);
                        SR      := Positive (SRU);
                        Got_Fmt := True;
                     end if;
                  end;
               elsif CID = Magic_Data then
                  D_Off    := Pay;
                  D_Sz     := CSz;
                  Got_Data := True;
               end if;

               exit when Got_Fmt and then Got_Data;
               if CSz > Buf'Last - Pay then
                  exit;
               end if;
               Pos := Pay + CSz;
               if Pos mod 2 = 1 and then Pos <= Buf'Last then
                  Pos := Pos + 1;
               end if;
            end;
         end;
      end loop;

      if Got_Fmt and then Got_Data and then D_Sz >= Ch * 2 then
         Info :=
           (Channels    => Ch,
            Sample_Rate => SR,
            Data_Off    => D_Off,
            Data_Size   => D_Sz,
            Num_Samples => D_Sz / (Ch * 2));
         Valid := True;
      end if;
   end Parse_WAV_PCM16;

   procedure Build_WAV_PCM16_Header
     (Channels    : Positive;
      Sample_Rate : Positive;
      Data_Bytes  : Unsigned_32;
      Out_Hdr     : out WAV_Header_Buffer)
   is
      Block_Align : constant Unsigned_16 := Unsigned_16 (Channels * 2);
      Byte_Rate   : constant Unsigned_32 :=
        Unsigned_32 (Sample_Rate) * Unsigned_32 (Block_Align);
   begin
      Out_Hdr := [others => 0];
      Write_U32_LE (Out_Hdr, 0, Magic_RIFF);
      Write_U32_LE (Out_Hdr, 4, Data_Bytes + 36);
      Write_U32_LE (Out_Hdr, 8, Magic_WAVE);
      Write_U32_LE (Out_Hdr, 12, Magic_Fmt);
      Write_U32_LE (Out_Hdr, 16, 16);
      Write_U16_LE (Out_Hdr, 20, 1); --  PCM
      Write_U16_LE (Out_Hdr, 22, Unsigned_16 (Channels));
      Write_U32_LE (Out_Hdr, 24, Unsigned_32 (Sample_Rate));
      Write_U32_LE (Out_Hdr, 28, Byte_Rate);
      Write_U16_LE (Out_Hdr, 32, Block_Align);
      Write_U16_LE (Out_Hdr, 34, 16);
      Write_U32_LE (Out_Hdr, 36, Magic_Data);
      Write_U32_LE (Out_Hdr, 40, Data_Bytes);
   end Build_WAV_PCM16_Header;

   procedure Decode_MSADPCM_Block
     (Blk     : ADPCM_Block_262;
      Out_PCM : out PCM_Block_512)
   is
      Pred_Idx : Natural := Natural (Blk (0));
      C1, C2     : Integer_64;
      Step_Delta : Integer_64;
      S1, S2     : Integer_64;

      procedure Step_Nibble (Nib : Natural; Out_Idx : Natural)
        with Global  => (Input  => (C1, C2),
                         In_Out => (S1, S2, Step_Delta, Out_PCM)),
             Depends => (S2         => S1,
                         S1         => (S1, S2, C1, C2, Nib, Step_Delta),
                         Step_Delta =>+ Nib,
                         Out_PCM    =>+ (Out_Idx, S1, S2, C1, C2, Nib, Step_Delta)),
             Pre     => Nib <= 15 and then Out_Idx < ADPCM_Block_Samples
                        and then Step_Delta >= 16 and then Step_Delta <= 32_767
                        and then S1 >= -32_768 and then S1 <= 32_767
                        and then S2 >= -32_768 and then S2 <= 32_767
                        and then C1 >= -512 and then C1 <= 512
                        and then C2 >= -512 and then C2 <= 512,
             Post    => Step_Delta >= 16 and then Step_Delta <= 32_767
                        and then S1 >= -32_768 and then S1 <= 32_767
                        and then S2 >= -32_768 and then S2 <= 32_767
      is
         SNib  : constant Integer_64 :=
           (if Nib >= 8 then Integer_64 (Nib) - 16 else Integer_64 (Nib));
         Pred  : constant Integer_64 := (S1 * C1 + S2 * C2) / 256;
         New_S : constant Integer_64 := Clamp_I16 (Pred + SNib * Step_Delta);
      begin
         S2 := S1;
         S1 := New_S;
         Step_Delta := Clamp_Delta ((Step_Delta * Adaption_Table (Nib)) / 256);
         Out_PCM (Out_Idx) := Integer_16 (New_S);
      end Step_Nibble;
   begin
      Out_PCM := [others => 0];
      --  Defensive fallback: clamp malformed MS-ADPCM block predictor index to 0
      --  (matching reference decoder tolerance for glitchy retail audio frames).
      if Pred_Idx > 6 then
         Pred_Idx := 0;
      end if;

      C1         := Adapt_Coeff1 (Pred_Idx);
      C2         := Adapt_Coeff2 (Pred_Idx);
      Step_Delta := Clamp_Delta (Integer_64 (Read_I16_LE (Blk, 1)));
      S1         := Integer_64 (Read_I16_LE (Blk, 3));
      S2         := Integer_64 (Read_I16_LE (Blk, 5));

      Out_PCM (0) := Integer_16 (S2);
      Out_PCM (1) := Integer_16 (S1);

      for I in 0 .. 254 loop
         pragma Loop_Invariant (Step_Delta >= 16 and Step_Delta <= 32_767);
         pragma Loop_Invariant (S1 >= -32_768 and S1 <= 32_767);
         pragma Loop_Invariant (S2 >= -32_768 and S2 <= 32_767);
         declare
            B  : constant Unsigned_8 := Blk (7 + I);
            Hi : constant Natural := Natural (Shift_Right (B, 4));
            Lo : constant Natural := Natural (B and 16#0F#);
         begin
            Step_Nibble (Hi, 2 + I * 2);
            Step_Nibble (Lo, 3 + I * 2);
         end;
      end loop;
   end Decode_MSADPCM_Block;

   procedure Encode_MSADPCM_Block
     (In_PCM  : PCM_Block_512;
      Out_Blk : out ADPCM_Block_262)
   is
      Best_Err : Integer_64 := Integer_64'Last;
   begin
      Out_Blk := [others => 0];

      --  Evaluate all 7 standard MS-ADPCM predictors closed-loop and keep lowest L1 error
      for P in 0 .. 6 loop
         declare
            C1         : constant Coeff_Val := Adapt_Coeff1 (P);
            C2         : constant Coeff_Val := Adapt_Coeff2 (P);
            Est_Sum    : Integer_64 := 0;
            Step_Delta : Integer_64;
            S1, S2     : Integer_64;
            Cand       : ADPCM_Block_262 := [others => 0];
            Tot_Err    : Integer_64 := 0;

            procedure Encode_One (Target : Integer_16; Nib : out Natural)
              with Global  => (Input  => (C1, C2),
                               In_Out => (S1, S2, Step_Delta, Tot_Err)),
                   Depends => (Nib        => (Target, S1, S2, C1, C2, Step_Delta),
                               S2         => S1,
                               S1         => (Target, S1, S2, C1, C2, Step_Delta),
                               Step_Delta =>+ (Target, S1, S2, C1, C2),
                               Tot_Err    =>+ (Target, S1, S2, C1, C2, Step_Delta)),
                   Pre     => Step_Delta >= 16 and then Step_Delta <= 32_767
                              and then S1 >= -32_768 and then S1 <= 32_767
                              and then S2 >= -32_768 and then S2 <= 32_767
                              and then Tot_Err >= 0 and then Tot_Err <= 512 * 65_536,
                   Post    => Nib <= 15
                              and then Step_Delta >= 16 and then Step_Delta <= 32_767
                              and then S1 >= -32_768 and then S1 <= 32_767
                              and then S2 >= -32_768 and then S2 <= 32_767
                              and then Tot_Err >= 0 and then Tot_Err <= Tot_Err'Old + 65_536
            is
               Pred : constant Integer_64 := (S1 * C1 + S2 * C2) / 256;
               Diff : constant Integer_64 := Integer_64 (Target) - Pred;
               Q    : Integer_64;
               Rec  : Integer_64;
               Err  : Integer_64;
            begin
               if Diff >= 0 then
                  Q := (Diff + Step_Delta / 2) / Step_Delta;
               else
                  Q := (Diff - Step_Delta / 2) / Step_Delta;
               end if;

               if Q > 7 then
                  Q := 7;
               elsif Q < -8 then
                  Q := -8;
               end if;

               Nib := (if Q < 0 then Natural (Q + 16) else Natural (Q));
               Rec := Clamp_I16 (Pred + Q * Step_Delta);
               Err := abs (Integer_64 (Target) - Rec);
               Tot_Err := Tot_Err + Err;
               S2  := S1;
               S1  := Rec;
               Step_Delta := Clamp_Delta ((Step_Delta * Adaption_Table (Nib)) / 256);
            end Encode_One;
         begin
            --  Estimate initial step size from first 16 sample residuals
            for K in 2 .. 17 loop
               pragma Loop_Invariant (Est_Sum >= 0 and Est_Sum <= Integer_64 (K - 2) * 100_000);
               declare
                  Pr : constant Integer_64 :=
                    (Integer_64 (In_PCM (K - 1)) * C1
                     + Integer_64 (In_PCM (K - 2)) * C2) / 256;
                  D  : constant Integer_64 := abs (Integer_64 (In_PCM (K)) - Pr);
                  DC : constant Integer_64 := (if D > 100_000 then 100_000 else D);
               begin
                  Est_Sum := Est_Sum + DC;
               end;
            end loop;

            Step_Delta := Clamp_Delta (Est_Sum / 32);
            if Step_Delta > 4_096 then
               Step_Delta := 4_096;
            end if;

            S2 := Integer_64 (In_PCM (0));
            S1 := Integer_64 (In_PCM (1));

            Cand (0) := Unsigned_8 (P);
            Write_I16_LE (Cand, 1, Integer_16 (Step_Delta));
            Write_I16_LE (Cand, 3, In_PCM (1));
            Write_I16_LE (Cand, 5, In_PCM (0));

            for I in 0 .. 254 loop
               pragma Loop_Invariant (Step_Delta >= 16 and Step_Delta <= 32_767);
               pragma Loop_Invariant (S1 >= -32_768 and S1 <= 32_767);
               pragma Loop_Invariant (S2 >= -32_768 and S2 <= 32_767);
               pragma Loop_Invariant (Tot_Err >= 0 and Tot_Err <= Integer_64 (I) * 2 * 65_536);
               declare
                  Hi, Lo : Natural;
               begin
                  Encode_One (In_PCM (2 + I * 2), Hi);
                  Encode_One (In_PCM (3 + I * 2), Lo);
                  Cand (7 + I) := Unsigned_8 (Hi * 16 + Lo);
               end;
            end loop;

            if Tot_Err < Best_Err then
               Best_Err := Tot_Err;
               Out_Blk  := Cand;
            end if;
         end;
      end loop;
   end Encode_MSADPCM_Block;

end Lunar_KTSR_Core;
