pragma SPARK_Mode (Off);

with Ada.Unchecked_Conversion;
with Interfaces;               use Interfaces;
with Interfaces.C;             use Interfaces.C;
with System;                   use System;
with System.Storage_Elements;  use System.Storage_Elements;
with Lunar_Types;              use Lunar_Types;
with Lunar_Config;             use Lunar_Config;
with Lunar_AI_Core;            use Lunar_AI_Core;
with Lunar_Win32_FFI;          use Lunar_Win32_FFI;
with Lunar_Hook_State;         use Lunar_Hook_State;

package body Lunar_AI_Hook is

   --  Verified RVAs for retail v1.0.0.4 (preferred ImageBase 0x140000000)
   RVA_Delta_Time      : constant Storage_Offset := 16#0263_D6F0#;
   RVA_Global_Player   : constant Storage_Offset := 16#0326_4048#;
   RVA_Param_Table_A   : constant Storage_Offset := 16#026F_DE90#;
   RVA_Param_Table_B   : constant Storage_Offset := 16#026F_E5A0#;
   RVA_Base_HP_Table   : constant Storage_Offset := 16#0270_0200#;

   RVA_Global_Warp_T1  : constant Storage_Offset := 16#026F_B208#; --  12000
   RVA_Global_Warp_T2  : constant Storage_Offset := 16#026F_B214#; --  48000
   RVA_Global_Warp_T3  : constant Storage_Offset := 16#026F_B238#; --  48000
   RVA_Global_Warp_T4  : constant Storage_Offset := 16#026F_B23C#; --  30000
   RVA_Global_Warp_T5  : constant Storage_Offset := 16#026F_B240#; --  18000
   RVA_Global_Warp_Dst : constant Storage_Offset := 16#026F_B218#; --  400.0f

   RVA_Thunk_Update    : constant Storage_Offset := 16#0001_1D2E#;
   RVA_Thunk_Evade     : constant Storage_Offset := 16#0004_B8E4#;

   Slot_Update         : constant Natural := 26;
   Slot_Should_Evade   : constant Natural := 182;

   Table_A_Count       : constant Positive := 44;
   Table_B_Count       : constant Positive := 166;
   Base_HP_Count       : constant Positive := 48;
   Param_Entry_Stride  : constant Storage_Offset := 16#28#;

   --  Verified Z4EnmZako instance field offsets
   Off_Lifecycle       : constant Storage_Offset := 16#0030#;
   Off_Cur_HP          : constant Storage_Offset := 16#07D0#;
   Off_Max_HP          : constant Storage_Offset := 16#07D4#;
   Off_Move_Speed      : constant Storage_Offset := 16#07D8#;
   Off_Wait_Timer      : constant Storage_Offset := 16#0C5C#;
   Off_Player_Dist     : constant Storage_Offset := 16#0CB8#;
   Off_Vanish_Timer    : constant Storage_Offset := 16#0DD0#;
   Off_Reappear_Timer  : constant Storage_Offset := 16#0DDC#;
   Off_Cooldown_Timer  : constant Storage_Offset := 16#0DE0#;
   Off_Cur_State       : constant Storage_Offset := 16#0DF8#;
   Off_Next_State      : constant Storage_Offset := 16#0DFC#;
   Off_Blossom_State   : constant Storage_Offset := 16#0E40#;
   Off_Player_State    : constant Storage_Offset := 16#124C#;

   --  All 26 combat ghost classes (Z4EnmZako + 13 Z4Boss* + 12 Z4Zako*)
   Ghost_VTable_RVAs : constant array (1 .. 26) of Storage_Offset :=
     [16#01E7_BC30#, --  Z4EnmZako
      16#01E7_5AC8#, --  Z4BossEBT
      16#01E7_6248#, --  Z4BossEBW
      16#01E7_69C8#, --  Z4BossEDO
      16#01E7_7140#, --  Z4BossEES
      16#01E7_78B8#, --  Z4BossEHS
      16#01E7_8038#, --  Z4BossEJK
      16#01E7_87B8#, --  Z4BossEJS
      16#01E7_8F30#, --  Z4BossEKS
      16#01E7_96B8#, --  Z4BossEKU
      16#01E7_9E30#, --  Z4BossEMD
      16#01E7_A5A8#, --  Z4BossEMU
      16#01E7_AD28#, --  Z4BossESK
      16#01E7_B4B0#, --  Z4BossESY
      16#01E7_C3B0#, --  Z4ZakoENA
      16#01E7_CB28#, --  Z4ZakoENC
      16#01E7_D2A0#, --  Z4ZakoENL
      16#01E7_DA18#, --  Z4ZakoENS
      16#01E7_E198#, --  Z4ZakoEOA
      16#01E7_E910#, --  Z4ZakoEOD
      16#01E7_F088#, --  Z4ZakoEOH
      16#01E7_F800#, --  Z4ZakoEOL
      16#01E7_FF80#, --  Z4ZakoEOT
      16#01E8_06F8#, --  Z4ZakoEOW
      16#01E8_0E70#, --  Z4ZakoETA
      16#01E8_15E8#]; --  Z4ZakoETW

   type Update_Fn is access procedure (This : Address)
     with Convention => C;

   type Should_Evade_Fn is access function (This : Address) return Unsigned_8
     with Convention => C;

   function To_Update_Fn is new Ada.Unchecked_Conversion (Address, Update_Fn);
   function To_Evade_Fn is new Ada.Unchecked_Conversion (Address, Should_Evade_Fn);
   function U64_To_Addr is new Ada.Unchecked_Conversion (Unsigned_64, Address);
   function Addr_To_U64 is new Ada.Unchecked_Conversion (Address, Unsigned_64);
   function F32_To_U32 is new Ada.Unchecked_Conversion (IEEE_Float_32, Unsigned_32);

   type Param_Snapshot is record
      Base_HP   : IEEE_Float_32 := 0.0;
      FF_Window : IEEE_Float_32 := 0.4;
      Mask      : Unsigned_32   := 0;
   end record;

   type Table_A_Snapshots is array (0 .. Table_A_Count - 1) of Param_Snapshot;
   type Table_B_Snapshots is array (0 .. Table_B_Count - 1) of Param_Snapshot;
   type Base_HP_Snapshots is array (0 .. Base_HP_Count - 1) of IEEE_Float_32;

   type Applied_AI_State is record
      Initialized      : Boolean := False;
      Enabled          : Boolean := False;
      Warp_Pressure    : AI_Warp_Pressure_Range := 100;
      HP_Scale         : AI_HP_Scale_Range := 100;
      Fatal_Frame      : AI_Fatal_Frame_Range := 100;
      Relentless_Evade : Boolean := False;
   end record;

   G_Image_Base       : Address := Null_Address;
   G_Hooks_Active     : Boolean := False;
   G_Orig_Update      : Update_Fn := null;
   G_Orig_Evade       : Should_Evade_Fn := null;
   G_Orig_Table_A     : Table_A_Snapshots;
   G_Orig_Table_B     : Table_B_Snapshots;
   G_Orig_Base_HP     : Base_HP_Snapshots := [others => 0.0];
   G_Orig_Warp_T1     : Integer_32 := 12_000;
   G_Orig_Warp_T2     : Integer_32 := 48_000;
   G_Orig_Warp_T3     : Integer_32 := 48_000;
   G_Orig_Warp_T4     : Integer_32 := 30_000;
   G_Orig_Warp_T5     : Integer_32 := 18_000;
   G_Orig_Warp_Dst    : IEEE_Float_32 := 400.0;
   G_Applied          : Applied_AI_State;
   G_Sync_CS          : aliased CRITICAL_SECTION_Storage := [others => 0];
   G_CS_Ready         : Boolean := False;
   G_Telemetry_Logged : Boolean := False;

   function Read_I32 (Addr : Address) return Integer_32 is
      V : Integer_32 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_I32;

   procedure Write_I32 (Addr : Address; Val : Integer_32) is
      V : Integer_32 with Address => Addr, Import, Volatile;
   begin
      V := Val;
   end Write_I32;

   function Read_U32 (Addr : Address) return Unsigned_32 is
      V : Unsigned_32 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_U32;

   procedure Write_U32 (Addr : Address; Val : Unsigned_32) is
      V : Unsigned_32 with Address => Addr, Import, Volatile;
   begin
      V := Val;
   end Write_U32;

   function Read_U16 (Addr : Address) return Unsigned_16 is
      V : Unsigned_16 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_U16;

   function Read_Addr (Addr : Address) return Address is
      V : Address with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_Addr;

   function Read_F32 (Addr : Address) return IEEE_Float_32 is
      V : IEEE_Float_32 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_F32;

   procedure Write_F32 (Addr : Address; Val : IEEE_Float_32) is
      V : IEEE_Float_32 with Address => Addr, Import, Volatile;
   begin
      V := Val;
   end Write_F32;

   function Is_Finite_F32 (Val : IEEE_Float_32) return Boolean is
      Bits : constant Unsigned_32 := F32_To_U32 (Val);
      Exp  : constant Unsigned_32 := Shift_Right (Bits, 23) and 16#FF#;
   begin
      return Exp /= 16#FF#;
   end Is_Finite_F32;

   function Patch_Direct_Slot
     (Slot_Addr   : Address;
      Replacement : Address) return Boolean
   is
      Old_Prot : aliased Win_DWORD := 0;
      Dummy    : aliased Win_DWORD := 0;
      Slot_Val : Address with Address => Slot_Addr, Import, Volatile;
   begin
      if VirtualProtect
           (Slot_Addr, size_t (Address'Size / 8), PAGE_READWRITE, Old_Prot'Access) = 0
      then
         return False;
      end if;

      Slot_Val := Replacement;

      if VirtualProtect
           (Slot_Addr, size_t (Address'Size / 8), Old_Prot, Dummy'Access) = 0
      then
         null;
      end if;
      return True;
   end Patch_Direct_Slot;

   procedure Apply_Param_Entry
     (Entry_Addr : Address;
      Snap       : Param_Snapshot;
      Cfg        : Mod_Config)
   is
      HP_Val   : IEEE_Float_32 := Snap.Base_HP;
      FF_Val   : IEEE_Float_32 := Snap.FF_Window;
      Mask_Val : Unsigned_32   := Snap.Mask;
   begin
      if Cfg.Enable_AI_Enhancement then
         if Is_Finite_F32 (Snap.Base_HP) and then Snap.Base_HP > 1.0 then
            HP_Val := Snap.Base_HP * (IEEE_Float_32 (Cfg.AI_HP_Scale_Pct) / 100.0);
            if HP_Val < 10.0 then
               HP_Val := 10.0;
            end if;
         end if;

         if Is_Finite_F32 (Snap.FF_Window) and then Snap.FF_Window > 0.05 then
            FF_Val := Snap.FF_Window * (IEEE_Float_32 (Cfg.AI_Fatal_Frame_Pct) / 100.0);
            if FF_Val < 0.12 then
               FF_Val := 0.12;
            elsif FF_Val > 1.50 then
               FF_Val := 1.50;
            end if;
         end if;

         Mask_Val := Enhance_Ability_Mask (Snap.Mask, Cfg.Enable_AI_Relentless_Evade);
      end if;

      Write_F32 (Entry_Addr + 16#08#, HP_Val);
      Write_F32 (Entry_Addr + 16#1C#, FF_Val);
      Write_U32 (Entry_Addr + 16#24#, Mask_Val);
   end Apply_Param_Entry;

   procedure Sync_AI_Tables_If_Needed (Cfg : Mod_Config) is
      Base_A   : constant Address := G_Image_Base + RVA_Param_Table_A;
      Base_B   : constant Address := G_Image_Base + RVA_Param_Table_B;
      Base_HPs : constant Address := G_Image_Base + RVA_Base_HP_Table;
      Warp_Dst : IEEE_Float_32;
      HP_Val   : IEEE_Float_32;
   begin
      if not G_Hooks_Active then
         return;
      end if;

      if G_Applied.Initialized
        and then G_Applied.Enabled = Cfg.Enable_AI_Enhancement
        and then (not Cfg.Enable_AI_Enhancement
                  or else (G_Applied.Warp_Pressure = Cfg.AI_Warp_Pressure_Pct
                           and then G_Applied.HP_Scale = Cfg.AI_HP_Scale_Pct
                           and then G_Applied.Fatal_Frame = Cfg.AI_Fatal_Frame_Pct
                           and then G_Applied.Relentless_Evade = Cfg.Enable_AI_Relentless_Evade))
      then
         return;
      end if;

      if G_CS_Ready then
         EnterCriticalSection (G_Sync_CS'Access);
      end if;

      for I in 0 .. Table_A_Count - 1 loop
         Apply_Param_Entry
           (Base_A + Storage_Offset (I) * Param_Entry_Stride,
            G_Orig_Table_A (I),
            Cfg);
      end loop;

      for I in 0 .. Table_B_Count - 1 loop
         Apply_Param_Entry
           (Base_B + Storage_Offset (I) * Param_Entry_Stride,
            G_Orig_Table_B (I),
            Cfg);
      end loop;

      for I in 0 .. Base_HP_Count - 1 loop
         HP_Val := G_Orig_Base_HP (I);
         if Cfg.Enable_AI_Enhancement
           and then Is_Finite_F32 (HP_Val)
           and then HP_Val > 1.0
         then
            HP_Val := HP_Val * (IEEE_Float_32 (Cfg.AI_HP_Scale_Pct) / 100.0);
            if HP_Val < 50.0 then
               HP_Val := 50.0;
            end if;
         end if;
         Write_F32 (Base_HPs + Storage_Offset (I) * 4, HP_Val);
      end loop;

      if Cfg.Enable_AI_Enhancement then
         Write_I32
           (G_Image_Base + RVA_Global_Warp_T1,
            Scale_Warp_Cooldown_Ticks (G_Orig_Warp_T1, Cfg.AI_Warp_Pressure_Pct));
         Write_I32
           (G_Image_Base + RVA_Global_Warp_T2,
            Scale_Warp_Cooldown_Ticks (G_Orig_Warp_T2, Cfg.AI_Warp_Pressure_Pct));
         Write_I32
           (G_Image_Base + RVA_Global_Warp_T3,
            Scale_Warp_Cooldown_Ticks (G_Orig_Warp_T3, Cfg.AI_Warp_Pressure_Pct));
         Write_I32
           (G_Image_Base + RVA_Global_Warp_T4,
            Scale_Warp_Cooldown_Ticks (G_Orig_Warp_T4, Cfg.AI_Warp_Pressure_Pct));
         Write_I32
           (G_Image_Base + RVA_Global_Warp_T5,
            Scale_Warp_Cooldown_Ticks (G_Orig_Warp_T5, Cfg.AI_Warp_Pressure_Pct));

         --  Tighten warp ambush radius moderately as Warp Pressure increases (400 -> 260)
         Warp_Dst := G_Orig_Warp_Dst
           * (1.0 - IEEE_Float_32 (Cfg.AI_Warp_Pressure_Pct - 100) * 0.0023);
         if Warp_Dst < 250.0 then
            Warp_Dst := 250.0;
         elsif Warp_Dst > G_Orig_Warp_Dst then
            Warp_Dst := G_Orig_Warp_Dst;
         end if;
         Write_F32 (G_Image_Base + RVA_Global_Warp_Dst, Warp_Dst);
      else
         Write_I32 (G_Image_Base + RVA_Global_Warp_T1, G_Orig_Warp_T1);
         Write_I32 (G_Image_Base + RVA_Global_Warp_T2, G_Orig_Warp_T2);
         Write_I32 (G_Image_Base + RVA_Global_Warp_T3, G_Orig_Warp_T3);
         Write_I32 (G_Image_Base + RVA_Global_Warp_T4, G_Orig_Warp_T4);
         Write_I32 (G_Image_Base + RVA_Global_Warp_T5, G_Orig_Warp_T5);
         Write_F32 (G_Image_Base + RVA_Global_Warp_Dst, G_Orig_Warp_Dst);
      end if;

      G_Applied :=
        (Initialized      => True,
         Enabled          => Cfg.Enable_AI_Enhancement,
         Warp_Pressure    => Cfg.AI_Warp_Pressure_Pct,
         HP_Scale         => Cfg.AI_HP_Scale_Pct,
         Fatal_Frame      => Cfg.AI_Fatal_Frame_Pct,
         Relentless_Evade => Cfg.Enable_AI_Relentless_Evade);

      if G_CS_Ready then
         LeaveCriticalSection (G_Sync_CS'Access);
      end if;
   end Sync_AI_Tables_If_Needed;

   function Read_Delta_Ms return Clamped_Delta_Ms is
      Dt : constant IEEE_Float_32 := Read_F32 (G_Image_Base + RVA_Delta_Time);
      Ms : Integer;
   begin
      if not Is_Finite_F32 (Dt) or else Dt <= 0.0 then
         return 0;
      elsif Dt >= 0.1 then
         return 100;
      else
         Ms := Integer (Dt * 1000.0);
         if Ms < 0 then
            return 0;
         elsif Ms > 100 then
            return 100;
         else
            return Clamped_Delta_Ms (Ms);
         end if;
      end if;
   end Read_Delta_Ms;

   procedure Hooked_Z4EnmZako_Update (This : Address)
     with Convention => C;

   procedure Hooked_Z4EnmZako_Update (This : Address) is
      Cfg           : Mod_Config;
      Pre_State     : Integer_32;
      Cur_HP        : IEEE_Float_32;
      Delta_Ms      : Clamped_Delta_Ms;
      Orig_Speed    : IEEE_Float_32 := 0.0;
      Boosted_Speed : IEEE_Float_32 := 0.0;
      Speed_Boosted : Boolean := False;
      Player_Ptr    : Address;
      Player_Busy   : Boolean := True;
      Dist_F        : IEEE_Float_32;
      Dist_I        : Integer_32 := 9999;
   begin
      if G_Orig_Update = null then
         return;
      end if;

      Maybe_Reload_Config;
      Cfg := Current_Config;
      Sync_AI_Tables_If_Needed (Cfg);

      --  Report living combat ghost proximity & Blossoming ("Saku") state to
      --  Reactive Horror Audio even when #10 AI Enhancement itself is disabled.
      if This /= Null_Address and then Read_I32 (This + Off_Lifecycle) = 3 then
         Cur_HP := Read_F32 (This + Off_Cur_HP);
         if Is_Finite_F32 (Cur_HP) and then Cur_HP > 0.0 then
            Dist_F := Read_F32 (This + Off_Player_Dist);
            if Is_Finite_F32 (Dist_F) and then Dist_F >= 0.0 and then Dist_F <= 10_000.0 then
               Report_Live_Ghost_Proximity
                 (Dist_Cm    => Natural (Integer_32 (Dist_F)),
                  Blossoming => (Read_I32 (This + Off_Blossom_State) >= 100));
            end if;
         end if;
      end if;

      if not Cfg.Enable_AI_Enhancement or else This = Null_Address then
         G_Orig_Update (This);
         return;
      end if;

      --  Only modify live, active combat ghosts (lifecycle == 3 and HP > 0)
      if Read_I32 (This + Off_Lifecycle) /= 3 then
         G_Orig_Update (This);
         return;
      end if;

      Cur_HP := Read_F32 (This + Off_Cur_HP);
      if not Is_Finite_F32 (Cur_HP) or else Cur_HP <= 0.0 then
         G_Orig_Update (This);
         return;
      end if;

      if not G_Telemetry_Logged then
         G_Telemetry_Logged := True;
         Log_Line
           ("Enemy AI hooks active (Aggression="
            & Positive'Image (Cfg.AI_Aggression_Pct)
            & "%, Speed=" & Positive'Image (Cfg.AI_Speed_Pct)
            & "%, Warp=" & Positive'Image (Cfg.AI_Warp_Pressure_Pct) & "%)");
      end if;

      Pre_State := Read_I32 (This + Off_Cur_State);
      Delta_Ms  := Read_Delta_Ms;

      --  1. Accelerate AI wait & warp timers in verified safe combat states
      if Delta_Ms > 0 and then Is_Safe_Timer_State (Pre_State) then
         if Cfg.AI_Aggression_Pct > 100 then
            Write_I32
              (This + Off_Wait_Timer,
               Apply_Extra_Timer_Tick
                 (Read_I32 (This + Off_Wait_Timer), Delta_Ms, Cfg.AI_Aggression_Pct));
            Write_I32
              (This + Off_Cooldown_Timer,
               Apply_Extra_Timer_Tick
                 (Read_I32 (This + Off_Cooldown_Timer), Delta_Ms, Cfg.AI_Aggression_Pct));
         end if;

         if Cfg.AI_Warp_Pressure_Pct > 100 then
            Write_I32
              (This + Off_Vanish_Timer,
               Apply_Extra_Timer_Tick
                 (Read_I32 (This + Off_Vanish_Timer), Delta_Ms, Cfg.AI_Warp_Pressure_Pct));
            Write_I32
              (This + Off_Reappear_Timer,
               Apply_Extra_Timer_Tick
                 (Read_I32 (This + Off_Reappear_Timer), Delta_Ms, Cfg.AI_Warp_Pressure_Pct));
         end if;
      end if;

      --  2. RAII-bracket movement speed during safe locomotion states
      if Cfg.AI_Speed_Pct > 100 and then Is_Safe_Speed_State (Pre_State) then
         Orig_Speed := Read_F32 (This + Off_Move_Speed);
         if Is_Finite_F32 (Orig_Speed)
           and then Orig_Speed > 0.01
           and then Orig_Speed < 500.0
         then
            Boosted_Speed := Orig_Speed * (IEEE_Float_32 (Cfg.AI_Speed_Pct) / 100.0);
            Write_F32 (This + Off_Move_Speed, Boosted_Speed);
            Speed_Boosted := True;
         end if;
      end if;

      --  Execute original engine per-frame update
      G_Orig_Update (This);

      --  Restore movement speed if Orig_Update did not assign a brand new base speed
      if Speed_Boosted then
         if F32_To_U32 (Read_F32 (This + Off_Move_Speed)) = F32_To_U32 (Boosted_Speed) then
            Write_F32 (This + Off_Move_Speed, Orig_Speed);
         end if;
      end if;

      --  3. Multi-ghost coordinated pressure: keep flanking ghosts closing in
      --     instead of retreating when the player is NOT currently grabbed/busy.
      if Cfg.Enable_AI_Multi_Ghost then
         Player_Ptr := Read_Addr (G_Image_Base + RVA_Global_Player);
         if Player_Ptr /= Null_Address then
            Player_Busy :=
              Is_Player_Busy_Or_Grabbed (Read_I32 (Player_Ptr + Off_Player_State));
         end if;

         Dist_F := Read_F32 (This + Off_Player_Dist);
         if Is_Finite_F32 (Dist_F) and then Dist_F >= 0.0 and then Dist_F <= 10_000.0 then
            Dist_I := Integer_32 (Dist_F);
         end if;

         if Should_Nudge_Multi_Ghost
              (Pre_State       => Pre_State,
               Post_Next_State => Read_I32 (This + Off_Next_State),
               Wait_Timer      => Read_I32 (This + Off_Wait_Timer),
               Cooldown_Timer  => Read_I32 (This + Off_Cooldown_Timer),
               Dist_Units      => Dist_I,
               Player_Busy     => Player_Busy)
         then
            Write_I32 (This + Off_Next_State, State_Active_Chase);
         end if;
      end if;
   exception
      when others =>
         null;
   end Hooked_Z4EnmZako_Update;

   function Hooked_Should_Evade (This : Address) return Unsigned_8
     with Convention => C;

   function Hooked_Should_Evade (This : Address) return Unsigned_8 is
      Res    : Unsigned_8;
      Cfg    : Mod_Config;
      Cur_HP : IEEE_Float_32;
      Max_HP : IEEE_Float_32;
   begin
      if G_Orig_Evade = null then
         return 0;
      end if;

      Res := G_Orig_Evade (This);
      if Res /= 0 or else This = Null_Address then
         return Res;
      end if;

      Cfg := Current_Config;
      if not Cfg.Enable_AI_Enhancement or else not Cfg.Enable_AI_Relentless_Evade then
         return 0;
      end if;

      --  Second fair roll reusing the engine's own aiming + visibility guards
      --  (raises counter-evade probability from 50% to 75% under valid conditions).
      Cur_HP := Read_F32 (This + Off_Cur_HP);
      Max_HP := Read_F32 (This + Off_Max_HP);
      if Read_I32 (This + Off_Lifecycle) = 3
        and then Is_Finite_F32 (Cur_HP)
        and then Is_Finite_F32 (Max_HP)
        and then Cur_HP > 0.0
        and then Max_HP > 0.0
      then
         return G_Orig_Evade (This);
      end if;
      return 0;
   exception
      when others =>
         return 0;
   end Hooked_Should_Evade;

   function Verify_Binary_Fingerprints (Base : Address) return Boolean is
      Exp_Update : constant Address := Base + RVA_Thunk_Update;
      Exp_Evade  : constant Address := Base + RVA_Thunk_Evade;
      Base_A     : constant Address := Base + RVA_Param_Table_A;
      Base_B     : constant Address := Base + RVA_Param_Table_B;
      VT_Addr    : Address;
   begin
      if Base = Null_Address then
         return False;
      end if;

      --  1. PE MZ magic
      if Read_U16 (Base) /= 16#5A4D# then
         return False;
      end if;

      --  2. Param table headers & terminators
      if Read_I32 (Base_A) /= 3
        or else Read_I32 (Base_A + Storage_Offset (Table_A_Count) * Param_Entry_Stride) /= -1
      then
         return False;
      end if;

      if Read_I32 (Base_B) /= 3401
        or else Read_I32 (Base_B + Storage_Offset (Table_B_Count) * Param_Entry_Stride) /= -1
      then
         return False;
      end if;

      --  3. Global warp cooldown constants
      if Read_I32 (Base + RVA_Global_Warp_T3) /= 48_000
        or else Read_I32 (Base + RVA_Global_Warp_T4) /= 30_000
        or else Read_I32 (Base + RVA_Global_Warp_T5) /= 18_000
      then
         return False;
      end if;

      --  4. All 26 combat ghost vtables match expected Update & ShouldEvade thunks
      for I in Ghost_VTable_RVAs'Range loop
         VT_Addr := Base + Ghost_VTable_RVAs (I);
         if Read_Addr (VT_Addr + Storage_Offset (Slot_Update) * 8) /= Exp_Update
           or else Read_Addr (VT_Addr + Storage_Offset (Slot_Should_Evade) * 8) /= Exp_Evade
         then
            return False;
         end if;
      end loop;

      return True;
   exception
      when others =>
         return False;
   end Verify_Binary_Fingerprints;

   procedure Install_AI_Hooks is
      HMod        : constant Win_HModule := GetModuleHandleA (Null_Address);
      Base        : constant Address := U64_To_Addr (Unsigned_64 (HMod));
      Base_A      : Address;
      Base_B      : Address;
      Base_HPs    : Address;
      VT_Addr     : Address;
      Patched_Cnt : Natural := 0;
   begin
      if G_Hooks_Active then
         return;
      end if;

      if HMod = Null_Module or else Addr_To_U64 (Base) = 0 then
         Log_Line ("Enemy AI hooks skipped: main module handle unavailable");
         return;
      end if;

      if not Verify_Binary_Fingerprints (Base) then
         Log_Line ("Enemy AI hooks skipped: executable version fingerprint mismatch");
         return;
      end if;

      InitializeCriticalSection (G_Sync_CS'Access);
      G_CS_Ready   := True;
      G_Image_Base := Base;

      --  Snapshot all vanilla table values before any mutation
      Base_A   := Base + RVA_Param_Table_A;
      Base_B   := Base + RVA_Param_Table_B;
      Base_HPs := Base + RVA_Base_HP_Table;

      for I in 0 .. Table_A_Count - 1 loop
         declare
            E : constant Address := Base_A + Storage_Offset (I) * Param_Entry_Stride;
         begin
            G_Orig_Table_A (I) :=
              (Base_HP   => Read_F32 (E + 16#08#),
               FF_Window => Read_F32 (E + 16#1C#),
               Mask      => Read_U32 (E + 16#24#));
         end;
      end loop;

      for I in 0 .. Table_B_Count - 1 loop
         declare
            E : constant Address := Base_B + Storage_Offset (I) * Param_Entry_Stride;
         begin
            G_Orig_Table_B (I) :=
              (Base_HP   => Read_F32 (E + 16#08#),
               FF_Window => Read_F32 (E + 16#1C#),
               Mask      => Read_U32 (E + 16#24#));
         end;
      end loop;

      for I in 0 .. Base_HP_Count - 1 loop
         G_Orig_Base_HP (I) := Read_F32 (Base_HPs + Storage_Offset (I) * 4);
      end loop;

      G_Orig_Warp_T1  := Read_I32 (Base + RVA_Global_Warp_T1);
      G_Orig_Warp_T2  := Read_I32 (Base + RVA_Global_Warp_T2);
      G_Orig_Warp_T3  := Read_I32 (Base + RVA_Global_Warp_T3);
      G_Orig_Warp_T4  := Read_I32 (Base + RVA_Global_Warp_T4);
      G_Orig_Warp_T5  := Read_I32 (Base + RVA_Global_Warp_T5);
      G_Orig_Warp_Dst := Read_F32 (Base + RVA_Global_Warp_Dst);

      G_Orig_Update := To_Update_Fn (Base + RVA_Thunk_Update);
      G_Orig_Evade  := To_Evade_Fn (Base + RVA_Thunk_Evade);

      --  Patch slot[26] (Update) and slot[182] (ShouldEvadeOnAim) across all 26 ghost vtables
      for I in Ghost_VTable_RVAs'Range loop
         VT_Addr := Base + Ghost_VTable_RVAs (I);
         if Patch_Direct_Slot
              (VT_Addr + Storage_Offset (Slot_Update) * 8,
               Hooked_Z4EnmZako_Update'Address)
           and then Patch_Direct_Slot
                      (VT_Addr + Storage_Offset (Slot_Should_Evade) * 8,
                       Hooked_Should_Evade'Address)
         then
            Patched_Cnt := Patched_Cnt + 1;
         end if;
      end loop;

      G_Hooks_Active := Patched_Cnt > 0;
      if G_Hooks_Active then
         Sync_AI_Tables_If_Needed (Current_Config);
         Log_Line
           ("Enemy AI hooks installed across"
            & Natural'Image (Patched_Cnt)
            & " combat ghost classes");
      else
         Log_Line ("Enemy AI hooks failed to patch combat ghost vtables");
      end if;
   exception
      when others =>
         Log_Line ("Enemy AI hook installation encountered an unexpected error");
   end Install_AI_Hooks;

end Lunar_AI_Hook;
