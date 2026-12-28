pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_FPS_Core is

   --  Computes exact QPC ticks per frame for a target refresh rate.
   --  Returns 0 when QPC_Freq = 0.
   function Compute_Frame_Ticks
     (QPC_Freq   : Unsigned_64;
      Target_FPS : FPS_Target_Range) return Unsigned_64
     with Global => null,
          Pre    => QPC_Freq <= 10_000_000_000;

   --  Computes safe sleep milliseconds for coarse wait before fine spin-tail,
   --  always leaving a 2 ms spin margin for sub-millisecond frame pacing.
   function Compute_Coarse_Sleep_Ms
     (Remaining_Ticks : Unsigned_64;
      QPC_Freq        : Unsigned_64) return Natural
     with Global => null,
          Pre    => QPC_Freq >= 1_000 and then QPC_Freq <= 10_000_000_000
                    and then Remaining_Ticks <= QPC_Freq,
          Post   => Compute_Coarse_Sleep_Ms'Result <= 1_000;

   --  Returns exact IEEE-754 single-precision bit pattern for (1.0 / Target_FPS)
   --  used to stabilize Lens5 cloth/spring physics at high frame rates.
   function Stabilized_Cloth_Dt_Bits (Target_FPS : FPS_Target_Range) return Unsigned_32
     with Global => null;

   --  Returns exact IEEE-754 single-precision bit pattern for Float(Target_FPS).
   function Target_FPS_Float_Bits (Target_FPS : FPS_Target_Range) return Unsigned_32
     with Global => null;

end Lunar_FPS_Core;
