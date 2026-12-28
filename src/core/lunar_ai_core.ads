pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_AI_Core is

   --  Verified Z4EnmZako FSM state constants (+0xdf8 / +0xdfc)
   State_Warp_Move       : constant Integer_32 := 4;
   State_Post_Warp_Wait  : constant Integer_32 := 5;
   State_Active_Chase    : constant Integer_32 := 6;
   State_Enrage_Wait     : constant Integer_32 := 7;
   State_Recovery_Turn   : constant Integer_32 := 8;
   State_Orbit_Idle      : constant Integer_32 := 9;
   State_Circle_Strafe   : constant Integer_32 := 10;
   State_Flank_Retreat   : constant Integer_32 := 11;
   State_Pre_Attack_Wait : constant Integer_32 := 12;
   State_Attack_Lunge    : constant Integer_32 := 13;
   State_Hitstun_Start   : constant Integer_32 := 16;
   State_Grab_Capture    : constant Integer_32 := 20;

   --  Bitmask from Z4Pc::IsBusyOrGrabbed (vtable slot 96 / +0x300)
   Player_Busy_Bitmask : constant Unsigned_32 := 16#00F8_7701#;

   --  Combat ability flag bits (+0x24 in ghost param table / +0xcd0 on instance)
   Ability_Phase2_Flank  : constant Unsigned_32 := 16#0000_0008#;
   Ability_Counter_Evade : constant Unsigned_32 := 16#0000_0100#;
   Passive_Scripted_Mask : constant Unsigned_32 := 16#0000_0005#;

   --  Clamped frame delta-time in milliseconds (0 .. 100 ms = 0.0 .. 0.1 s)
   subtype Clamped_Delta_Ms is Natural range 0 .. 100;

   --  Returns True only during stalking/waiting/warping/chasing states where
   --  accelerating AI countdown timers cannot corrupt attacks, grabs, or deaths.
   function Is_Safe_Timer_State (State : Integer_32) return Boolean is
     (State >= State_Warp_Move and then State <= State_Pre_Attack_Wait)
     with Global => null;

   --  Returns True only during locomotion states (chase, orbit, strafe, flank),
   --  strictly excluding attack lunges (preserves Fatal Frame timing) and grabs.
   function Is_Safe_Speed_State (State : Integer_32) return Boolean is
     (State = State_Active_Chase
      or else State = State_Orbit_Idle
      or else State = State_Circle_Strafe
      or else State = State_Flank_Retreat)
     with Global => null;

   --  Exact mirror of Z4Pc::vtable[96] check on player state (+0x124c).
   function Is_Player_Busy_Or_Grabbed (Player_State : Integer_32) return Boolean
     with Global => null;

   --  Computes the accelerated AI countdown timer after applying the extra
   --  (Rate_Pct - 100)% tick step. Never drops a positive timer below 1 so
   --  the engine's own <= 0 edge-trigger transitions execute normally.
   function Apply_Extra_Timer_Tick
     (Timer    : Integer_32;
      Delta_Ms : Clamped_Delta_Ms;
      Rate_Pct : AI_Aggression_Range) return Integer_32
     with Global => null,
          Post   => (if Timer <= 1 then Apply_Extra_Timer_Tick'Result = Timer
                     else Apply_Extra_Timer_Tick'Result >= 1
                          and then Apply_Extra_Timer_Tick'Result <= Timer);

   --  Inversely scales static global warp/reappear cooldown ticks (6000 = 1s),
   --  clamping to a minimum floor of 1200 ticks (0.2s) and never exceeding Base.
   function Scale_Warp_Cooldown_Ticks
     (Base_Ticks   : Integer_32;
      Pressure_Pct : AI_Warp_Pressure_Range) return Integer_32
     with Global => null,
          Pre    => Base_Ticks >= 1_200 and then Base_Ticks <= 1_000_000,
          Post   => Scale_Warp_Cooldown_Ticks'Result >= 1_200
                    and then Scale_Warp_Cooldown_Ticks'Result <= Base_Ticks;

   --  Scales a non-negative milli-unit parameter (e.g., HP, speed, FF window,
   --  or distance in thousandths) cleanly without 32-bit overflow.
   function Scale_Milli
     (Base_Milli : Natural;
      Scale_Pct  : Positive) return Natural
     with Global => null,
          Pre    => Base_Milli <= 10_000_000 and then Scale_Pct <= 300,
          Post   => Scale_Milli'Result <= 30_000_000;

   --  Determines whether a secondary ghost that was bounced into retreat (0x0b)
   --  by the single-attacker token should be redirected to active chase (0x06).
   function Should_Nudge_Multi_Ghost
     (Pre_State       : Integer_32;
      Post_Next_State : Integer_32;
      Wait_Timer      : Integer_32;
      Cooldown_Timer  : Integer_32;
      Dist_Units      : Integer_32;
      Player_Busy     : Boolean) return Boolean is
     (not Player_Busy
      and then (Pre_State = State_Orbit_Idle or else Pre_State = State_Circle_Strafe)
      and then Post_Next_State = State_Flank_Retreat
      and then Wait_Timer <= 0
      and then Cooldown_Timer <= 0
      and then Dist_Units >= 40
      and then Dist_Units <= 450)
     with Global => null;

   --  Enhances combat ghost ability bitmasks while leaving passive/scripted
   --  ghosts (mask = 0 or 0x005) strictly untouched.
   function Enhance_Ability_Mask
     (Orig_Mask        : Unsigned_32;
      Relentless_Evade : Boolean) return Unsigned_32
     with Global => null,
          Post   => (if Orig_Mask = 0 or else Orig_Mask = Passive_Scripted_Mask then
                        Enhance_Ability_Mask'Result = Orig_Mask
                     else
                        (Enhance_Ability_Mask'Result and Orig_Mask) = Orig_Mask);

end Lunar_AI_Core;
