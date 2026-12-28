pragma SPARK_Mode (Off);

with Ada.Unchecked_Conversion;
with Interfaces;              use Interfaces;
with Interfaces.C;            use Interfaces.C;
with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;
with Lunar_Types;             use Lunar_Types;
with Lunar_HDR_Core;          use Lunar_HDR_Core;
with Lunar_Telemetry_Core;    use Lunar_Telemetry_Core;
with Lunar_Win32_FFI;         use Lunar_Win32_FFI;
with Lunar_Hook_State;        use Lunar_Hook_State;
with Lunar_Telemetry;         use Lunar_Telemetry;

package body Lunar_Render_Hook is

   --  Verified RVAs for retail v1.0.0.4 (preferred ImageBase 0x140000000)
   --  #19 Graphics::HDRObject vtable & slot[2] thunk -> 0x140EBB490
   RVA_HDR_VTable_Slot2   : constant Storage_Offset := 16#01E2_9B68#;
   RVA_HDR_Slot2_Thunk    : constant Storage_Offset := 16#0002_7D59#;

   --  #19 fAdaptationFrameTime immediate inside Graphics::HDRObject::slot[2]
   --  0x140EBB9A9: C7 87 1C 01 00 00 89 88 08 3D  (mov dword ptr [rdi+0x11c], 1/30.0f)
   --  Opcode+ModRM+Disp32 is 6 bytes (0xA9..0xAE); 32-bit float immediate starts at +6 (0xAF).
   RVA_HDR_Adapt_OpPrefix : constant Storage_Offset := 16#00EB_B9A9#;
   RVA_HDR_Adapt_Dt_Imm   : constant Storage_Offset := 16#00EB_B9AF#;

   --  #19 Native FXAA enable gate (.data byte read by 0x140EC3400)
   --  0x140EC3400: 0F B6 05 B3 57 81 01 C3  (movzx eax, byte ptr [ImageBase + 0x026D8BBA]; ret)
   RVA_FXAA_Getter_Code   : constant Storage_Offset := 16#00EC_3400#;
   RVA_FXAA_Enable_Byte   : constant Storage_Offset := 16#026D_8BBA#;

   --  #20 Shadow map cascade tables (.rdata) & spot/character immediates (FUN_140ea1fd0)
   RVA_Cascade_W_Table    : constant Storage_Offset := 16#01E2_5020#;
   RVA_Cascade_H_Table    : constant Storage_Offset := 16#01E2_5040#;
   --  Internal 3D Supersampling call site in FUN_140d04bc0 -> thunk FUN_140ea40e0
   --  0x140D04E83: 48 8B 4F 18 E8 16 E6 31 FF  (mov rcx, [rdi+0x18]; call 0x1400234A2)
   RVA_Rebuild_RT_Prefix  : constant Storage_Offset := 16#00D0_4E83#;
   RVA_Rebuild_RT_Call    : constant Storage_Offset := 16#00D0_4E87#;
   RVA_Rebuild_RT_Thunk   : constant Storage_Offset := 16#0002_34A2#;
   RVA_Spot_Pri_Low       : constant Storage_Offset := 16#00EA_26DD#;
   RVA_Spot_Pri_High      : constant Storage_Offset := 16#00EA_26E4#;
   RVA_Spot_Sec_1         : constant Storage_Offset := 16#00EA_281E#;
   RVA_Spot_Sec_2         : constant Storage_Offset := 16#00EA_2830#;
   RVA_Spot_Sec_3         : constant Storage_Offset := 16#00EA_2841#;
   RVA_Spot_Sec_4         : constant Storage_Offset := 16#00EA_284C#;
   RVA_Spot_Hi_1          : constant Storage_Offset := 16#00EA_28A0#;
   RVA_Spot_Hi_2          : constant Storage_Offset := 16#00EA_2990#;
   RVA_Spot_Hi_3          : constant Storage_Offset := 16#00EA_2A77#;
   RVA_Spot_Hi_4          : constant Storage_Offset := 16#00EA_2B4B#;

   --  Live Graphics::HDRObject field offsets (verified via Ghidra decompilation of 0x140EBB490)
   Off_Out_Exposure       : constant Storage_Offset := 16#0100#;
   Off_Out_Range_Min      : constant Storage_Offset := 16#0108#;
   Off_Out_Range_Max      : constant Storage_Offset := 16#010C#;
   Off_Out_Adapt_Rate     : constant Storage_Offset := 16#0114#;
   Off_Out_Adapt_Dt       : constant Storage_Offset := 16#011C#;
   Off_Out_Bloom_Weight   : constant Storage_Offset := 16#012C#;

   Off_In_Grain_Enable    : constant Storage_Offset := 16#0E58#;
   Off_In_Vignette_0      : constant Storage_Offset := 16#0E60#;
   Off_In_Vignette_1      : constant Storage_Offset := 16#0E64#;
   Off_In_Vignette_2      : constant Storage_Offset := 16#0E68#;
   Off_In_Vignette_3      : constant Storage_Offset := 16#0E6C#;
   Off_Out_Darkness       : constant Storage_Offset := 16#0FC0#;
   Off_In_Darkness        : constant Storage_Offset := 16#0FE4#;
   Off_In_Dof_Weight      : constant Storage_Offset := 16#1098#;

   Off_In_Exp_Base        : constant Storage_Offset := 16#1D68#;
   Off_In_RngMin_Base     : constant Storage_Offset := 16#1D6C#;
   Off_In_RngMax_Base     : constant Storage_Offset := 16#1D70#;
   Off_In_Adapt_Base      : constant Storage_Offset := 16#1D74#;
   Off_In_BloomW_Base     : constant Storage_Offset := 16#1D7C#;
   Off_In_BloomS_Base     : constant Storage_Offset := 16#1D80#;

   Off_In_Exp_Delta       : constant Storage_Offset := 16#1D84#;
   Off_In_RngMin_Delta    : constant Storage_Offset := 16#1D88#;
   Off_In_RngMax_Delta    : constant Storage_Offset := 16#1D8C#;
   Off_In_Adapt_Delta     : constant Storage_Offset := 16#1D90#;
   Off_In_BloomW_Delta    : constant Storage_Offset := 16#1D98#;
   Off_In_BloomS_Delta    : constant Storage_Offset := 16#1D9C#;

   Off_In_Frameskip_En    : constant Storage_Offset := 16#1EE0#;

   type HDR_Update_Fn is access procedure
     (This    : Address;
      Param_2 : Address;
      Param_3 : Address)
     with Convention => C;

   type Rebuild_RTs_Fn is access procedure (Screen_Ctx : Address)
     with Convention => C;

   function To_HDR_Fn is new Ada.Unchecked_Conversion (Address, HDR_Update_Fn);
   function To_Rebuild_RTs_Fn is new Ada.Unchecked_Conversion (Address, Rebuild_RTs_Fn);
   function U64_To_Addr is new Ada.Unchecked_Conversion (Unsigned_64, Address);

   G_Image_Base         : Address := Null_Address;
   G_Installed          : Boolean := False;
   G_Logged_HDR_Frame   : Boolean := False;
   G_Adapt_Site_Valid   : Boolean := False;
   G_FXAA_Site_Valid    : Boolean := False;
   G_Shadow_Sites_Valid : Boolean := False;

   G_Orig_HDR_Update    : HDR_Update_Fn := null;
   G_Orig_Rebuild_RTs   : Rebuild_RTs_Fn := null;
   G_Adapt_Dt_Applied   : Unsigned_32 := Retail_Adapt_Dt_30FPS_Bits;
   G_FXAA_Disabled_Now  : Boolean := False;
   G_Shadow_Tier_Now    : Shadow_Tier_Kind := Shadow_Vanilla;

   function Read_U8 (Addr : Address) return Unsigned_8 is
      V : Unsigned_8 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_U8;

   procedure Write_U8 (Addr : Address; Val : Unsigned_8) is
      V : Unsigned_8 with Address => Addr, Import, Volatile;
   begin
      V := Val;
   end Write_U8;

   function Read_U16 (Addr : Address) return Unsigned_16 is
      V : Unsigned_16 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_U16;

   function Read_U32 (Addr : Address) return Unsigned_32 is
      V : Unsigned_32 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_U32;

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

   function Read_F32 (Addr : Address) return Interfaces.C.C_float is
      V : Interfaces.C.C_float with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_F32;

   procedure Write_F32 (Addr : Address; Val : Interfaces.C.C_float) is
      V : Interfaces.C.C_float with Address => Addr, Import, Volatile;
   begin
      V := Val;
   end Write_F32;

   function Read_Addr (Addr : Address) return Address is
      V : Address with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_Addr;

   function Patch_U32_Safe (Addr : Address; New_Val : Unsigned_32) return Boolean is
      Old_Prot : aliased Win_DWORD := 0;
      Dummy    : aliased Win_DWORD := 0;
      Target   : Unsigned_32 with Address => Addr, Import, Volatile;
   begin
      if VirtualProtect (Addr, 4, PAGE_READWRITE, Old_Prot'Access) = 0 then
         return False;
      end if;
      Target := New_Val;
      if VirtualProtect (Addr, 4, Old_Prot, Dummy'Access) = 0 then
         null;
      end if;
      return True;
   end Patch_U32_Safe;

   function Patch_Direct_Slot
     (Slot_Addr   : Address;
      Replacement : Address;
      Original    : out Address) return Boolean
   is
      Old_Prot : aliased Win_DWORD := 0;
      Dummy    : aliased Win_DWORD := 0;
      Slot_Val : Address with Address => Slot_Addr, Import, Volatile;
   begin
      Original := Slot_Val;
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

   function F32_To_Milli (Val : Interfaces.C.C_float) return Integer_32 is
      Scaled : Interfaces.C.C_float;
   begin
      if Val >= -1000.0 and then Val <= 1000.0 then
         Scaled := Val * 1000.0;
         return Integer_32 (Scaled);
      elsif Val > 1000.0 then
         return 1_000_000;
      elsif Val < -1000.0 then
         return -1_000_000;
      else
         return 0; --  NaN guard
      end if;
   end F32_To_Milli;

   procedure Hooked_HDR_Update
     (This    : Address;
      Param_2 : Address;
      Param_3 : Address)
     with Convention => C;

   procedure Hooked_HDR_Update
     (This    : Address;
      Param_2 : Address;
      Param_3 : Address)
   is
      Cfg    : constant Mod_Config := Current_Config;
      Bypass : constant Boolean := Is_AB_Bypass_Active;
      Mode   : constant AB_PostFX_Mode_Kind := Current_AB_PostFX_Mode;
   begin
      if G_Orig_HDR_Update = null then
         return;
      end if;

      if not G_Logged_HDR_Frame then
         G_Logged_HDR_Frame := True;
         Log_Line ("HDR: First live HDRObject::slot[2] frame intercepted");
      end if;

      if This = Null_Address
        or else Bypass
        or else not Cfg.Enable_HDR_PostFX_Hook
        or else Mode = AB_Vanilla_HDR_Only
      then
         G_Orig_HDR_Update (This, Param_2, Param_3);
      else
         --  Save -> Override -> Call Original -> Restore prevents compounding drift
         declare
            S_Grain    : constant Unsigned_8 := Read_U8 (This + Off_In_Grain_Enable);
            S_Vig0     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Vignette_0);
            S_Vig1     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Vignette_1);
            S_Vig2     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Vignette_2);
            S_Vig3     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Vignette_3);
            S_Dark     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Darkness);
            S_Dof      : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Dof_Weight);
            S_ExpB     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Exp_Base);
            S_ExpD     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Exp_Delta);
            S_RMinB    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_RngMin_Base);
            S_RMinD    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_RngMin_Delta);
            S_RMaxB    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_RngMax_Base);
            S_RMaxD    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_RngMax_Delta);
            S_AdpB     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Adapt_Base);
            S_AdpD     : constant Interfaces.C.C_float := Read_F32 (This + Off_In_Adapt_Delta);
            S_BlmWB    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_BloomW_Base);
            S_BlmWD    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_BloomW_Delta);
            S_BlmSB    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_BloomS_Base);
            S_BlmSD    : constant Interfaces.C.C_float := Read_F32 (This + Off_In_BloomS_Delta);
            S_Fskip    : constant Unsigned_8 := Read_U8 (This + Off_In_Frameskip_En);
         begin
            if Mode = AB_All_Modded then
               if Cfg.Disable_Film_Grain then
                  Write_U8 (This + Off_In_Grain_Enable, 0);
               end if;
               if Cfg.Disable_Vignette then
                  Write_F32 (This + Off_In_Vignette_0, 0.0);
                  Write_F32 (This + Off_In_Vignette_1, 0.0);
                  Write_F32 (This + Off_In_Vignette_2, 0.0);
                  Write_F32 (This + Off_In_Vignette_3, 0.0);
               end if;
               if Cfg.Disable_DOF then
                  Write_F32 (This + Off_In_Dof_Weight, 0.0);
               end if;
               if Cfg.Disable_Frameskip_FX then
                  Write_U8 (This + Off_In_Frameskip_En, 0);
               end if;
               if Cfg.HDR_Exposure_Scale_Pct /= 100 then
                  declare
                     K : constant Interfaces.C.C_float :=
                       Interfaces.C.C_float (Cfg.HDR_Exposure_Scale_Pct) / 100.0;
                  begin
                     Write_F32 (This + Off_In_Exp_Base, S_ExpB * K);
                     Write_F32 (This + Off_In_Exp_Delta, S_ExpD * K);
                     if Cfg.HDR_Exposure_Scale_Pct > 100 then
                        Write_F32 (This + Off_In_RngMax_Base, S_RMaxB * K);
                        Write_F32 (This + Off_In_RngMax_Delta, S_RMaxD * K);
                     else
                        Write_F32 (This + Off_In_RngMin_Base, S_RMinB * K);
                        Write_F32 (This + Off_In_RngMin_Delta, S_RMinD * K);
                     end if;
                  end;
               end if;
               if Cfg.HDR_Bloom_Scale_Pct /= 100 then
                  declare
                     K : constant Interfaces.C.C_float :=
                       Interfaces.C.C_float (Cfg.HDR_Bloom_Scale_Pct) / 100.0;
                  begin
                     Write_F32 (This + Off_In_BloomW_Base, S_BlmWB * K);
                     Write_F32 (This + Off_In_BloomW_Delta, S_BlmWD * K);
                     Write_F32 (This + Off_In_BloomS_Base, S_BlmSB * K);
                     Write_F32 (This + Off_In_BloomS_Delta, S_BlmSD * K);
                  end;
               end if;
               if Cfg.HDR_Darkness_Scale_Pct /= 100 then
                  declare
                     K : constant Interfaces.C.C_float :=
                       Interfaces.C.C_float (Cfg.HDR_Darkness_Scale_Pct) / 100.0;
                  begin
                     Write_F32 (This + Off_In_Darkness, S_Dark * K);
                  end;
               end if;
               if Cfg.HDR_Adapt_Speed_Pct /= 100 then
                  declare
                     K : constant Interfaces.C.C_float :=
                       Interfaces.C.C_float (Cfg.HDR_Adapt_Speed_Pct) / 100.0;
                  begin
                     Write_F32 (This + Off_In_Adapt_Base, S_AdpB * K);
                     Write_F32 (This + Off_In_Adapt_Delta, S_AdpD * K);
                  end;
               end if;
            elsif Mode = AB_Clean_No_Grain_Vig_DOF then
               Write_U8 (This + Off_In_Grain_Enable, 0);
               Write_F32 (This + Off_In_Vignette_0, 0.0);
               Write_F32 (This + Off_In_Vignette_1, 0.0);
               Write_F32 (This + Off_In_Vignette_2, 0.0);
               Write_F32 (This + Off_In_Vignette_3, 0.0);
               Write_F32 (This + Off_In_Dof_Weight, 0.0);
               Write_U8 (This + Off_In_Frameskip_En, 0);
            elsif Mode = AB_Raw_Minimal_PostFX then
               Write_U8 (This + Off_In_Grain_Enable, 0);
               Write_F32 (This + Off_In_Vignette_0, 0.0);
               Write_F32 (This + Off_In_Vignette_1, 0.0);
               Write_F32 (This + Off_In_Vignette_2, 0.0);
               Write_F32 (This + Off_In_Vignette_3, 0.0);
               Write_F32 (This + Off_In_Dof_Weight, 0.0);
               Write_U8 (This + Off_In_Frameskip_En, 0);
               Write_F32 (This + Off_In_BloomW_Base, 0.0);
               Write_F32 (This + Off_In_BloomW_Delta, 0.0);
               Write_F32 (This + Off_In_BloomS_Base, 0.0);
               Write_F32 (This + Off_In_BloomS_Delta, 0.0);
               Write_F32 (This + Off_In_Darkness, 0.0);
            end if;

            begin
               G_Orig_HDR_Update (This, Param_2, Param_3);
            exception
               when others =>
                  null;
            end;

            --  Unconditional restore of input fields
            Write_U8  (This + Off_In_Grain_Enable, S_Grain);
            Write_F32 (This + Off_In_Vignette_0, S_Vig0);
            Write_F32 (This + Off_In_Vignette_1, S_Vig1);
            Write_F32 (This + Off_In_Vignette_2, S_Vig2);
            Write_F32 (This + Off_In_Vignette_3, S_Vig3);
            Write_F32 (This + Off_In_Darkness, S_Dark);
            Write_F32 (This + Off_In_Dof_Weight, S_Dof);
            Write_F32 (This + Off_In_Exp_Base, S_ExpB);
            Write_F32 (This + Off_In_Exp_Delta, S_ExpD);
            Write_F32 (This + Off_In_RngMin_Base, S_RMinB);
            Write_F32 (This + Off_In_RngMin_Delta, S_RMinD);
            Write_F32 (This + Off_In_RngMax_Base, S_RMaxB);
            Write_F32 (This + Off_In_RngMax_Delta, S_RMaxD);
            Write_F32 (This + Off_In_Adapt_Base, S_AdpB);
            Write_F32 (This + Off_In_Adapt_Delta, S_AdpD);
            Write_F32 (This + Off_In_BloomW_Base, S_BlmWB);
            Write_F32 (This + Off_In_BloomW_Delta, S_BlmWD);
            Write_F32 (This + Off_In_BloomS_Base, S_BlmSB);
            Write_F32 (This + Off_In_BloomS_Delta, S_BlmSD);
            Write_U8  (This + Off_In_Frameskip_En, S_Fskip);
         end;
      end if;

      --  Publish evaluated live HDRObject parameters for CSV/JSONL telemetry
      if This /= Null_Address then
         declare
            Snap : HDR_Telemetry_Sample;
            Dt_S : constant Interfaces.C.C_float := Read_F32 (This + Off_Out_Adapt_Dt);
         begin
            Snap.Exposure_Milli    := F32_To_Milli (Read_F32 (This + Off_Out_Exposure));
            Snap.Range_Min_Milli   := F32_To_Milli (Read_F32 (This + Off_Out_Range_Min));
            Snap.Range_Max_Milli   := F32_To_Milli (Read_F32 (This + Off_Out_Range_Max));
            Snap.Adapt_Rate_Milli  := F32_To_Milli (Read_F32 (This + Off_Out_Adapt_Rate));
            Snap.Adapt_Dt_Ms_Milli := F32_To_Milli (Dt_S * 1000.0);
            Snap.Bloom_W_Milli     := F32_To_Milli (Read_F32 (This + Off_Out_Bloom_Weight));
            Snap.Darkness_Milli    := F32_To_Milli (Read_F32 (This + Off_Out_Darkness));
            Snap.Dof_Milli         := F32_To_Milli (Read_F32 (This + Off_In_Dof_Weight));
            Snap.Vignette_Milli    := F32_To_Milli (Read_F32 (This + Off_In_Vignette_0));
            Snap.Grain_On          := (Read_U8 (This + Off_In_Grain_Enable) /= 0);
            Snap.Fxaa_Disabled     := G_FXAA_Disabled_Now;
            Snap.Frameskip_On      := (Read_U8 (This + Off_In_Frameskip_En) /= 0);
            Snap.Valid             := True;
            Update_Live_HDR_Telemetry (Snap);
         end;
      end if;
   exception
      when others =>
         null;
   end Hooked_HDR_Update;

   procedure Sync_Adaptation_Dt (Cfg : Mod_Config) is
      Bypass  : constant Boolean := Is_AB_Bypass_Active;
      Desired : constant Unsigned_32 :=
        (if Bypass then Retail_Adapt_Dt_30FPS_Bits
         else Compute_Adaptation_Dt_Bits
           (Cfg.Enable_FPS_Unlock, Cfg.Target_FPS, Cfg.Fix_HDR_Adaptation_FPS));
   begin
      if not G_Adapt_Site_Valid or else Desired = G_Adapt_Dt_Applied then
         return;
      end if;

      if Patch_U32_Safe (G_Image_Base + RVA_HDR_Adapt_Dt_Imm, Desired) then
         G_Adapt_Dt_Applied := Desired;
         Record_Patch_Status
           ("HDR", "fAdaptationFrameTime", Unsigned_32 (RVA_HDR_Adapt_Dt_Imm),
            (if Desired = Retail_Adapt_Dt_30FPS_Bits then "vanilla_30fps" else "patched_fps_sync"),
            (if Bypass then "Reverted via F8 A/B bypass"
             elsif Cfg.Fix_HDR_Adaptation_FPS then
               "Scaled to " & Natural'Image
                 (if Cfg.Enable_FPS_Unlock then Cfg.Target_FPS else 60) & " Hz"
             else "Retail 30 Hz constant"));
      end if;
   end Sync_Adaptation_Dt;

   procedure Sync_Native_FXAA_Gate (Cfg : Mod_Config) is
      Want_Disable : constant Boolean :=
        not Is_AB_Bypass_Active
        and then Cfg.Native_FXAA_Off
        and then Cfg.AA_Mode /= AA_Vanilla_FXAA;
   begin
      if not G_FXAA_Site_Valid or else Want_Disable = G_FXAA_Disabled_Now then
         return;
      end if;

      Write_U8 (G_Image_Base + RVA_FXAA_Enable_Byte, (if Want_Disable then 0 else 1));
      G_FXAA_Disabled_Now := Want_Disable;
      Record_Patch_Status
        ("HDR", "Native_FXAA_Gate", Unsigned_32 (RVA_FXAA_Enable_Byte),
         (if Want_Disable then "disabled" else "vanilla_enabled"),
         (if Want_Disable then "Native engine FXAA cleanly disabled via .data gate"
          else "Native engine FXAA active"));
   end Sync_Native_FXAA_Gate;

   procedure Sync_Shadow_Tier (Cfg : Mod_Config) is
      Tier : constant Shadow_Tier_Kind := Cfg.Shadow_Quality_Tier;
      Dims : constant Shadow_Tier_Dims := Get_Shadow_Tier_Dims (Tier);
      CW   : constant Address := G_Image_Base + RVA_Cascade_W_Table;
      CH   : constant Address := G_Image_Base + RVA_Cascade_H_Table;
      Ok   : Boolean := True;
   begin
      if not G_Shadow_Sites_Valid or else Tier = G_Shadow_Tier_Now then
         return;
      end if;

      --  Patch 4-entry cascade width table (0x01E2_5020)
      Ok := Patch_U32_Safe (CW + 0,  Unsigned_32 (Dims.Cascade_W_Low));
      Ok := Ok and then Patch_U32_Safe (CW + 4,  Unsigned_32 (Dims.Cascade_W_Low));
      Ok := Ok and then Patch_U32_Safe (CW + 8,  Unsigned_32 (Dims.Cascade_W_High));
      Ok := Ok and then Patch_U32_Safe (CW + 12, Unsigned_32 (Dims.Cascade_W_High));

      --  Patch 4-entry cascade height table (0x01E2_5040)
      Ok := Ok and then Patch_U32_Safe (CH + 0,  Unsigned_32 (Dims.Cascade_H_Low0));
      Ok := Ok and then Patch_U32_Safe (CH + 4,  Unsigned_32 (Dims.Cascade_H_Low1));
      Ok := Ok and then Patch_U32_Safe (CH + 8,  Unsigned_32 (Dims.Cascade_H_High0));
      Ok := Ok and then Patch_U32_Safe (CH + 12, Unsigned_32 (Dims.Cascade_H_High1));

      --  Patch primary spot/character shadow map immediates (puVar9[0x1B])
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Pri_Low, Unsigned_32 (Dims.Primary_Spot_Low));
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Pri_High, Unsigned_32 (Dims.Primary_Spot_High));

      --  Patch 4 secondary spot shadow immediates (puVar9[0x27,2B,2D,29])
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Sec_1, Unsigned_32 (Dims.Secondary_Spot));
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Sec_2, Unsigned_32 (Dims.Secondary_Spot));
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Sec_3, Unsigned_32 (Dims.Secondary_Spot));
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Sec_4, Unsigned_32 (Dims.Secondary_Spot));

      --  Patch 4 high-tier spot shadow immediates (puVar9[0x28,2C,2E,2A])
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Hi_1, Unsigned_32 (Dims.High_Spot));
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Hi_2, Unsigned_32 (Dims.High_Spot));
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Hi_3, Unsigned_32 (Dims.High_Spot));
      Ok := Ok and then Patch_U32_Safe
        (G_Image_Base + RVA_Spot_Hi_4, Unsigned_32 (Dims.High_Spot));

      if Ok then
         G_Shadow_Tier_Now := Tier;
         Record_Patch_Status
           ("Shadows", "Shadow_Resolution_Tables", Unsigned_32 (RVA_Cascade_W_Table),
            "applied_" & Shadow_Tier_Name (Tier),
            "Cascade=" & Positive'Image (Dims.Cascade_W_Low) & "x"
            & Positive'Image (Dims.Cascade_H_Low1)
            & " /" & Positive'Image (Dims.Cascade_W_High) & "x"
            & Positive'Image (Dims.Cascade_H_High1)
            & " PriSpot=" & Positive'Image (Dims.Primary_Spot_High)
            & " SecSpot=" & Positive'Image (Dims.Secondary_Spot)
            & " HiSpot=" & Positive'Image (Dims.High_Spot));
      else
         Record_Patch_Status
           ("Shadows", "Shadow_Resolution_Tables", Unsigned_32 (RVA_Cascade_W_Table),
            "patch_failed", "VirtualProtect failed on one or more shadow sites");
      end if;
   end Sync_Shadow_Tier;

   function Verify_Adapt_Site (Base : Address) return Boolean is
      Op : constant Address := Base + RVA_HDR_Adapt_OpPrefix;
   begin
      --  Expect: C7 87 1C 01 00 00 89 88 08 3D
      return Read_U8 (Op + 0) = 16#C7#
        and then Read_U8 (Op + 1) = 16#87#
        and then Read_U32 (Op + 2) = 16#0000_011C#
        and then Read_U32 (Base + RVA_HDR_Adapt_Dt_Imm) = Retail_Adapt_Dt_30FPS_Bits;
   end Verify_Adapt_Site;

   function Verify_FXAA_Site (Base : Address) return Boolean is
      Op : constant Address := Base + RVA_FXAA_Getter_Code;
   begin
      --  Expect: 0F B6 05 B3 57 81 01 C3
      return Read_U8 (Op + 0) = 16#0F#
        and then Read_U8 (Op + 1) = 16#B6#
        and then Read_U8 (Op + 2) = 16#05#
        and then Read_U32 (Op + 3) = 16#0181_57B3#
        and then Read_U8 (Op + 7) = 16#C3#;
   end Verify_FXAA_Site;

   function Verify_Shadow_Sites (Base : Address) return Boolean is
      CW : constant Address := Base + RVA_Cascade_W_Table;
      CH : constant Address := Base + RVA_Cascade_H_Table;
   begin
      return Read_U32 (CW + 0) = 2048
        and then Read_U32 (CW + 4) = 2048
        and then Read_U32 (CW + 8) = 6144
        and then Read_U32 (CW + 12) = 6144
        and then Read_U32 (CH + 0) = 2048
        and then Read_U32 (CH + 4) = 4096
        and then Read_U32 (CH + 8) = 6144
        and then Read_U32 (CH + 12) = 8192
        and then Read_U32 (Base + RVA_Spot_Pri_Low) = 512
        and then Read_U32 (Base + RVA_Spot_Pri_High) = 1536
        and then Read_U32 (Base + RVA_Spot_Sec_1) = 1536
        and then Read_U32 (Base + RVA_Spot_Sec_2) = 1536
        and then Read_U32 (Base + RVA_Spot_Sec_3) = 1536
        and then Read_U32 (Base + RVA_Spot_Sec_4) = 1536
        and then Read_U8 (Base + RVA_Spot_Hi_1 - 1) = 16#BA#
        and then Read_U32 (Base + RVA_Spot_Hi_1) = 2560
        and then Read_U32 (Base + RVA_Spot_Hi_2) = 2560
        and then Read_U32 (Base + RVA_Spot_Hi_3) = 2560
        and then Read_U32 (Base + RVA_Spot_Hi_4) = 2560;
   end Verify_Shadow_Sites;

   procedure Hooked_Rebuild_Internal_RTs (Screen_Ctx : Address)
     with Convention => C;

   procedure Hooked_Rebuild_Internal_RTs (Screen_Ctx : Address) is
      Cfg    : constant Mod_Config := Current_Config;
      Base_W : Integer_32 := 0;
      Base_H : Integer_32 := 0;
      Scaled : Boolean := False;
   begin
      if G_Orig_Rebuild_RTs = null then
         return;
      end if;

      if Screen_Ctx /= Null_Address and then Cfg.Render_Scale_Pct > 100 then
         Base_W := Read_I32 (Screen_Ctx);
         Base_H := Read_I32 (Screen_Ctx + 4);
         if Base_W >= 640 and then Base_W <= 7680
           and then Base_H >= 360 and then Base_H <= 4320
         then
            declare
               Res : constant Scaled_Resolution :=
                 Compute_Supersampled_Res
                   (Positive (Base_W), Positive (Base_H), Cfg.Render_Scale_Pct);
            begin
               Write_I32 (Screen_Ctx, Integer_32 (Res.Width));
               Write_I32 (Screen_Ctx + 4, Integer_32 (Res.Height));
               Scaled := True;
               Record_Patch_Status
                 ("Supersampling", "Internal_RT_Scale",
                  Unsigned_32 (RVA_Rebuild_RT_Call), "applied",
                  Integer_32'Image (Base_W) & "x" & Integer_32'Image (Base_H)
                  & " ->" & Positive'Image (Res.Width) & "x" & Positive'Image (Res.Height)
                  & " (" & Positive'Image (Cfg.Render_Scale_Pct) & "%)");
            end;
         end if;
      end if;

      G_Orig_Rebuild_RTs (Screen_Ctx);

      if Scaled and then Screen_Ctx /= Null_Address then
         Write_I32 (Screen_Ctx, Base_W);
         Write_I32 (Screen_Ctx + 4, Base_H);
      end if;
   exception
      when others =>
         if Scaled and then Screen_Ctx /= Null_Address then
            Write_I32 (Screen_Ctx, Base_W);
            Write_I32 (Screen_Ctx + 4, Base_H);
         end if;
   end Hooked_Rebuild_Internal_RTs;

   function Alloc_Near_Trampoline (Anchor : Address) return Address is
      Anchor_Int : constant Integer_Address := To_Integer (Anchor);
      Step       : constant Integer_Address := 16#0010_0000#; --  1 MB
      Try_Addr   : Integer_Address;
      Got        : Address;
   begin
      --  Scan downward within ~1 GB of ImageBase first
      for K in 1 .. 1024 loop
         if Anchor_Int > Step * Integer_Address (K + 1) then
            Try_Addr := ((Anchor_Int - Step * Integer_Address (K)) / 16#10000#) * 16#10000#;
            Got := VirtualAlloc
              (To_Address (Try_Addr), 4096,
               MEM_COMMIT or MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if Got /= Null_Address then
               return Got;
            end if;
         end if;
      end loop;
      --  Fallback: scan upward within ~1 GB of ImageBase
      for K in 80 .. 1104 loop
         Try_Addr := ((Anchor_Int + Step * Integer_Address (K)) / 16#10000#) * 16#10000#;
         Got := VirtualAlloc
           (To_Address (Try_Addr), 4096,
            MEM_COMMIT or MEM_RESERVE, PAGE_EXECUTE_READWRITE);
         if Got /= Null_Address then
            return Got;
         end if;
      end loop;
      return Null_Address;
   end Alloc_Near_Trampoline;

   procedure Install_Supersampling_Hook (Base : Address) is
      Prefix    : constant Address := Base + RVA_Rebuild_RT_Prefix;
      Call_Site : constant Address := Base + RVA_Rebuild_RT_Call;
      Tramp     : Address;
      Rel_64    : Integer_64;
      Rel_U32   : Unsigned_32;
      Target_U  : Unsigned_64;
      Ign       : Win_BOOL;
      pragma Unreferenced (Ign);
   begin
      --  Exact fingerprint: 48 8B 4F 18 E8 16 E6 31 FF
      if Read_U8 (Prefix + 0) /= 16#48#
        or else Read_U8 (Prefix + 1) /= 16#8B#
        or else Read_U8 (Prefix + 2) /= 16#4F#
        or else Read_U8 (Prefix + 3) /= 16#18#
        or else Read_U8 (Call_Site + 0) /= 16#E8#
        or else Read_U32 (Call_Site + 1) /= 16#FF31_E616#
      then
         Record_Patch_Status
           ("Supersampling", "Internal_RT_Scale", Unsigned_32 (RVA_Rebuild_RT_Call),
            "fingerprint_mismatch", "Call site bytes at 0x00D04E83 did not match retail");
         return;
      end if;

      Tramp := Alloc_Near_Trampoline (Base);
      if Tramp = Null_Address then
         Record_Patch_Status
           ("Supersampling", "Internal_RT_Scale", Unsigned_32 (RVA_Rebuild_RT_Call),
            "failed", "Could not allocate near executable trampoline page");
         return;
      end if;

      Rel_64 := Integer_64 (To_Integer (Tramp)) - Integer_64 (To_Integer (Call_Site + 5));
      if Rel_64 < -16#7FFF_0000# or else Rel_64 > 16#7FFF_0000# then
         Record_Patch_Status
           ("Supersampling", "Internal_RT_Scale", Unsigned_32 (RVA_Rebuild_RT_Call),
            "failed", "Allocated trampoline out of rel32 branch range");
         return;
      end if;

      --  Write x64 indirect jump: FF 25 00 00 00 00 <64-bit Hooked_Rebuild_Internal_RTs>
      Write_U8 (Tramp + 0, 16#FF#);
      Write_U8 (Tramp + 1, 16#25#);
      Write_U8 (Tramp + 2, 16#00#);
      Write_U8 (Tramp + 3, 16#00#);
      Write_U8 (Tramp + 4, 16#00#);
      Write_U8 (Tramp + 5, 16#00#);
      Target_U := Unsigned_64 (To_Integer (Hooked_Rebuild_Internal_RTs'Address));
      for B in 0 .. 7 loop
         Write_U8 (Tramp + Storage_Offset (6 + B),
                   Unsigned_8 (Shift_Right (Target_U, B * 8) and 16#FF#));
      end loop;

      G_Orig_Rebuild_RTs := To_Rebuild_RTs_Fn (Base + RVA_Rebuild_RT_Thunk);

      if Rel_64 < 0 then
         Rel_U32 := Unsigned_32 (Unsigned_64 (16#1_0000_0000# + Rel_64) and 16#FFFF_FFFF#);
      else
         Rel_U32 := Unsigned_32 (Rel_64);
      end if;

      if Patch_U32_Safe (Call_Site + 1, Rel_U32) then
         Ign := FlushInstructionCache (GetCurrentProcess, Tramp, 16);
         Ign := FlushInstructionCache (GetCurrentProcess, Call_Site, 5);
         Record_Patch_Status
           ("Supersampling", "Internal_RT_Scale", Unsigned_32 (RVA_Rebuild_RT_Call),
            "hooked", "Decoupled internal 3D supersampling detour armed (SwapChain native)");
      else
         Record_Patch_Status
           ("Supersampling", "Internal_RT_Scale", Unsigned_32 (RVA_Rebuild_RT_Call),
            "failed", "VirtualProtect failed on 0x00D04E88");
      end if;
   end Install_Supersampling_Hook;

   procedure Install_Render_Hooks is
      HMod     : constant Win_HModule := GetModuleHandleA (Null_Address);
      Base     : constant Address := U64_To_Addr (Unsigned_64 (HMod));
      Cfg      : constant Mod_Config := Current_Config;
      Orig_Ptr : Address := Null_Address;
   begin
      if G_Installed or else HMod = Null_Module or else Base = Null_Address then
         return;
      end if;

      if Read_U16 (Base) /= 16#5A4D# then
         Record_Patch_Status
           ("Render", "ImageBase", 0, "skipped", "PE header fingerprint mismatch");
         return;
      end if;

      G_Image_Base := Base;
      G_Installed  := True;

      --  1. Hook Graphics::HDRObject::slot[2] (0x140EBB490 via thunk 0x140027D59)
      declare
         Slot_Addr : constant Address := Base + RVA_HDR_VTable_Slot2;
         Expected  : constant Address := Base + RVA_HDR_Slot2_Thunk;
      begin
         if Read_Addr (Slot_Addr) = Expected then
            if Patch_Direct_Slot (Slot_Addr, Hooked_HDR_Update'Address, Orig_Ptr) then
               G_Orig_HDR_Update := To_HDR_Fn (Orig_Ptr);
               Record_Patch_Status
                 ("HDR", "HDRObject::slot[2]", Unsigned_32 (RVA_HDR_VTable_Slot2),
                  "hooked", "Live Save/Override/Restore Post-FX master hook armed");
            else
               Record_Patch_Status
                 ("HDR", "HDRObject::slot[2]", Unsigned_32 (RVA_HDR_VTable_Slot2),
                  "failed", "VirtualProtect failed on HDRObject vtable");
            end if;
         else
            Record_Patch_Status
              ("HDR", "HDRObject::slot[2]", Unsigned_32 (RVA_HDR_VTable_Slot2),
               "fingerprint_mismatch", "VTable slot[2] does not match expected thunk");
         end if;
      end;

      --  2. Fingerprint fAdaptationFrameTime immediate (0x140EBB9AE)
      if Verify_Adapt_Site (Base) then
         G_Adapt_Site_Valid := True;
         Sync_Adaptation_Dt (Cfg);
      else
         Record_Patch_Status
           ("HDR", "fAdaptationFrameTime", Unsigned_32 (RVA_HDR_Adapt_Dt_Imm),
            "fingerprint_mismatch", "Opcode/immediate mismatch at 0x00EBB9A9");
      end if;

      --  3. Fingerprint Native FXAA .data gate (0x1426D8BBA)
      if Verify_FXAA_Site (Base) then
         G_FXAA_Site_Valid := True;
         Sync_Native_FXAA_Gate (Cfg);
      else
         Record_Patch_Status
           ("HDR", "Native_FXAA_Gate", Unsigned_32 (RVA_FXAA_Enable_Byte),
            "fingerprint_mismatch", "Getter opcode mismatch at 0x00EC3400");
      end if;

      --  4. Fingerprint & apply #20 Shadow Map resolution tables & spot immediates
      if Verify_Shadow_Sites (Base) then
         G_Shadow_Sites_Valid := True;
         if Cfg.Shadow_Quality_Tier /= Shadow_Vanilla then
            Sync_Shadow_Tier (Cfg);
         else
            Record_Patch_Status
              ("Shadows", "Shadow_Resolution_Tables", Unsigned_32 (RVA_Cascade_W_Table),
               "verified_vanilla", "All 18 shadow resolution sites verified (tier=Vanilla)");
         end if;
      else
         Record_Patch_Status
           ("Shadows", "Shadow_Resolution_Tables", Unsigned_32 (RVA_Cascade_W_Table),
            "fingerprint_mismatch", "Shadow table/immediate fingerprint mismatch");
      end if;

      --  5. Arm Custom Internal Supersampling detour on FUN_140ea40e0 call site
      Install_Supersampling_Hook (Base);
   exception
      when others =>
         Log_Line ("Render hook installation encountered an unexpected error");
   end Install_Render_Hooks;

   procedure Sync_Render_Hot_Config (Cfg : Mod_Config) is
   begin
      if not G_Installed then
         return;
      end if;
      Sync_Adaptation_Dt (Cfg);
      Sync_Native_FXAA_Gate (Cfg);
      Sync_Shadow_Tier (Cfg);
   exception
      when others =>
         null;
   end Sync_Render_Hot_Config;

end Lunar_Render_Hook;
