pragma SPARK_Mode (On);

package body Lunar_AI_Core is

   function Is_Player_Busy_Or_Grabbed (Player_State : Integer_32) return Boolean is
   begin
      if Player_State < 0 or else Player_State > 23 then
         return False;
      end if;
      return (Shift_Right (Player_Busy_Bitmask, Natural (Player_State)) and 1) /= 0;
   end Is_Player_Busy_Or_Grabbed;

   function Apply_Extra_Timer_Tick
     (Timer    : Integer_32;
      Delta_Ms : Clamped_Delta_Ms;
      Rate_Pct : AI_Aggression_Range) return Integer_32
   is
      Extra_Pct : constant Natural := Rate_Pct - 100;
      --  Engine ticks at 6000 ticks/sec = 6 ticks/ms.
      --  Max value: 100 * 6 * 200 / 100 = 1200 ticks per frame.
      Extra_Ticks : constant Integer_32 :=
        Integer_32 ((Delta_Ms * 6 * Extra_Pct) / 100);
   begin
      if Timer <= 1 or else Extra_Ticks = 0 then
         return Timer;
      end if;

      if Timer - 1 <= Extra_Ticks then
         return 1;
      else
         return Timer - Extra_Ticks;
      end if;
   end Apply_Extra_Timer_Tick;

   function Scale_Warp_Cooldown_Ticks
     (Base_Ticks   : Integer_32;
      Pressure_Pct : AI_Warp_Pressure_Range) return Integer_32
   is
      Scaled : constant Integer_64 :=
        (Integer_64 (Base_Ticks) * 100) / Integer_64 (Pressure_Pct);
   begin
      if Scaled < 1_200 then
         return 1_200;
      elsif Scaled > Integer_64 (Base_Ticks) then
         return Base_Ticks;
      else
         return Integer_32 (Scaled);
      end if;
   end Scale_Warp_Cooldown_Ticks;

   function Scale_Milli
     (Base_Milli : Natural;
      Scale_Pct  : Positive) return Natural
   is
      Prod : constant Integer_64 :=
        (Integer_64 (Base_Milli) * Integer_64 (Scale_Pct)) / 100;
   begin
      return Natural (Prod);
   end Scale_Milli;

   function Enhance_Ability_Mask
     (Orig_Mask        : Unsigned_32;
      Relentless_Evade : Boolean) return Unsigned_32
   is
      Result : Unsigned_32 := Orig_Mask;
   begin
      if Orig_Mask = 0 or else Orig_Mask = Passive_Scripted_Mask then
         return Orig_Mask;
      end if;

      Result := Result or Ability_Phase2_Flank;
      if Relentless_Evade then
         Result := Result or Ability_Counter_Evade;
      end if;
      return Result;
   end Enhance_Ability_Mask;

end Lunar_AI_Core;
