pragma SPARK_Mode (On);

package body Lunar_FPS_Core is

   function Compute_Frame_Ticks
     (QPC_Freq   : Unsigned_64;
      Target_FPS : FPS_Target_Range) return Unsigned_64
   is
   begin
      if QPC_Freq = 0 then
         return 0;
      end if;
      return QPC_Freq / Unsigned_64 (Target_FPS);
   end Compute_Frame_Ticks;

   function Compute_Coarse_Sleep_Ms
     (Remaining_Ticks : Unsigned_64;
      QPC_Freq        : Unsigned_64) return Natural
   is
      Ticks_Per_Ms : constant Unsigned_64 := QPC_Freq / 1_000;
      Whole_Ms     : Unsigned_64;
   begin
      if Ticks_Per_Ms = 0 then
         return 0;
      end if;
      Whole_Ms := Remaining_Ticks / Ticks_Per_Ms;
      if Whole_Ms <= 2 then
         return 0;
      elsif Whole_Ms - 2 > 1_000 then
         return 1_000;
      else
         return Natural (Whole_Ms - 2);
      end if;
   end Compute_Coarse_Sleep_Ms;

   --  Pure integer IEEE-754 binary32 encoder for positive rational Num / Den
   --  (zero floating-point rounding nondeterminism, 100% Silver-provable!).
   function Encode_Positive_Ratio_F32
     (Num : Unsigned_64;
      Den : Unsigned_64) return Unsigned_32
     with Global => null,
          Pre    => Num >= 1 and then Num <= 1_000
                    and then Den >= 1 and then Den <= 1_000
   is
      N     : Unsigned_64 := Num;
      D     : Unsigned_64 := Den;
      Exp   : Integer := 127;
      Mant  : Unsigned_64 := 0;
      Rem_N : Unsigned_64;
   begin
      --  Normalize so 1 <= N / D < 2 (at most 10 doublings needed for 1..1000)
      for Step in 1 .. 12 loop
         pragma Loop_Invariant (Exp >= 127 - (Step - 1) and Exp <= 127 + (Step - 1));
         pragma Loop_Invariant (N >= 1 and N <= 1_000 * Shift_Left (1, Step - 1));
         pragma Loop_Invariant (D >= 1 and D <= 1_000 * Shift_Left (1, Step - 1));
         if N >= D * 2 then
            D   := D * 2;
            Exp := Exp + 1;
         elsif N < D then
            N   := N * 2;
            Exp := Exp - 1;
         else
            exit;
         end if;
      end loop;

      --  Extract 23 fractional significand bits (with round-to-nearest-up)
      Rem_N := (if N >= D and then N < D * 2 then N - D else 0);
      for Bit in 1 .. 23 loop
         pragma Loop_Invariant (Mant < Shift_Left (1, Bit - 1));
         pragma Loop_Invariant (Rem_N < D);
         Mant  := Mant * 2;
         Rem_N := Rem_N * 2;
         if Rem_N >= D then
            Mant  := Mant + 1;
            Rem_N := Rem_N - D;
         end if;
      end loop;

      --  Rounding bit
      if Rem_N * 2 >= D then
         if Mant < 16#7F_FFFF# then
            Mant := Mant + 1;
         else
            Mant := 0;
            Exp  := Exp + 1;
         end if;
      end if;

      if Exp <= 0 then
         return 0;
      elsif Exp >= 255 then
         return 16#7F80_0000#;
      else
         return Shift_Left (Unsigned_32 (Exp), 23) or Unsigned_32 (Mant);
      end if;
   end Encode_Positive_Ratio_F32;

   function Stabilized_Cloth_Dt_Bits (Target_FPS : FPS_Target_Range) return Unsigned_32 is
     (Encode_Positive_Ratio_F32 (1, Unsigned_64 (Target_FPS)));

   function Target_FPS_Float_Bits (Target_FPS : FPS_Target_Range) return Unsigned_32 is
     (Encode_Positive_Ratio_F32 (Unsigned_64 (Target_FPS), 1));

end Lunar_FPS_Core;
