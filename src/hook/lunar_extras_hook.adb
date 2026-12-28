pragma SPARK_Mode (Off);

with Ada.Unchecked_Conversion;
with Interfaces;               use Interfaces;
with Interfaces.C;             use Interfaces.C;
with System;                   use System;
with System.Storage_Elements;  use System.Storage_Elements;
with Lunar_Types;             use Lunar_Types;
with Lunar_FPS_Core;          use Lunar_FPS_Core;
with Lunar_Win32_FFI;         use Lunar_Win32_FFI;
with Lunar_Hook_State;        use Lunar_Hook_State;

package body Lunar_Extras_Hook is

   --  Verified RVAs for retail v1.0.0.4 (preferred ImageBase 0x140000000)
   --  #11 CheckProgressionUnlockCondition jump table (21 cases, 0..20)
   --  Cases 15..18 are Steam DLC ownership checks and are strictly untouched.
   RVA_Unlock_Jump_Table   : constant Storage_Offset := 16#0121_B850#;
   RVA_Unlock_Return_True  : constant Unsigned_32    := 16#0121_B779#;
   RVA_Unlock_Return_False : constant Unsigned_32    := 16#0121_B755#;

   --  #18 Nightmare Mode unlock gates (memory-only, SAVEDATA untouched):
   --   Gate 1 (New Game Difficulty): 0x140DFE177: 76 5A (jbe +0x5A) -> 90 90
   --   Gate 2 (Chapter/Setup Diff):  0x141215FD6: D1 E8 24 01 (shr eax,1; and al,1) -> B0 01 90 90
   RVA_Nightmare_Gate1     : constant Storage_Offset := 16#00DF_E177#;
   RVA_Nightmare_Gate2     : constant Storage_Offset := 16#0121_5FD6#;

   --  #14 Cloth / Physics fixed-timestep stabilization sites (1/60.0f = 0x3C888889, 60.0f = 0x42700000)
   RVA_Dt_Data_1           : constant Storage_Offset := 16#0270_1758#;
   RVA_Dt_Data_2           : constant Storage_Offset := 16#0270_1760#;
   RVA_Cloth_Imm_1         : constant Storage_Offset := 16#018D_4357#;
   RVA_Cloth_Imm_2         : constant Storage_Offset := 16#018D_435E#;
   RVA_Cloth_Imm_3         : constant Storage_Offset := 16#018D_F71D#;
   RVA_Cloth_Imm_4         : constant Storage_Offset := 16#018D_F724#;
   RVA_Phys_Hz_Imm         : constant Storage_Offset := 16#0178_2D59#;
   RVA_Phys_Dt_Imm         : constant Storage_Offset := 16#0178_2D78#;

   --  Z4MenuSetup vtable (slot 3 = Update/BuildList)
   RVA_MenuSetup_VTable    : constant Storage_Offset := 16#01E8_FD78#;
   Slot_MenuSetup_Update   : constant Natural := 3;
   Off_MenuSetup_List_Ptr  : constant Storage_Offset := 16#01F0#;
   Off_MenuSetup_List_Cnt  : constant Storage_Offset := 16#01F8#;
   MenuSetup_Item_Stride   : constant Storage_Offset := 16#001C#;

   type MenuSetup_Update_Fn is access procedure (This : Address)
     with Convention => C;

   function To_MenuSetup_Fn is new Ada.Unchecked_Conversion (Address, MenuSetup_Update_Fn);
   function U64_To_Addr is new Ada.Unchecked_Conversion (Unsigned_64, Address);

   type Jump_Table_Array is array (0 .. 20) of Unsigned_32;

   G_Image_Base         : Address := Null_Address;
   G_Installed          : Boolean := False;
   G_Unlock_Applied     : Boolean := False;
   G_Nightmare_Applied  : Boolean := False;
   G_Cloth_FPS_Applied  : FPS_Target_Range := 60;
   G_Orig_Jump_Table    : Jump_Table_Array := [others => 0];
   G_Orig_MenuSetup_Upd : MenuSetup_Update_Fn := null;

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

   function Read_Addr (Addr : Address) return Address is
      V : Address with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_Addr;

   procedure Write_U8 (Addr : Address; Val : Unsigned_8) is
      V : Unsigned_8 with Address => Addr, Import, Volatile;
   begin
      V := Val;
   end Write_U8;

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

   function Patch_Bytes_Safe (Addr : Address; Data : Byte_Array) return Boolean is
      Old_Prot : aliased Win_DWORD := 0;
      Dummy    : aliased Win_DWORD := 0;
   begin
      if Data'Length = 0 then
         return True;
      end if;
      if VirtualProtect (Addr, size_t (Data'Length), PAGE_READWRITE, Old_Prot'Access) = 0 then
         return False;
      end if;
      for I in 0 .. Data'Length - 1 loop
         Write_U8 (Addr + Storage_Offset (I), Data (Data'First + I));
      end loop;
      if VirtualProtect (Addr, size_t (Data'Length), Old_Prot, Dummy'Access) = 0 then
         null;
      end if;
      return True;
   end Patch_Bytes_Safe;

   --  #18 Memory-only Nightmare Mode unlock (leaves Z4Save / SAVEDATA 100% untouched)
   procedure Sync_Nightmare_Unlock (Enable : Boolean) is
      G1_Addr : constant Address := G_Image_Base + RVA_Nightmare_Gate1;
      G2_Addr : constant Address := G_Image_Base + RVA_Nightmare_Gate2;
      Orig_G1 : constant Byte_Array (0 .. 1) := [16#76#, 16#5A#];
      Pat_G1  : constant Byte_Array (0 .. 1) := [16#90#, 16#90#];
      Orig_G2 : constant Byte_Array (0 .. 3) := [16#D1#, 16#E8#, 16#24#, 16#01#];
      Pat_G2  : constant Byte_Array (0 .. 3) := [16#B0#, 16#01#, 16#90#, 16#90#];
      Ok1, Ok2 : Boolean;
   begin
      if not G_Installed or else Enable = G_Nightmare_Applied then
         return;
      end if;

      --  Verify current bytes match expected retail or already-patched opcodes
      if Enable then
         if Read_U16 (G1_Addr) /= 16#5A76# or else Read_U32 (G2_Addr) /= 16#0124_E8D1# then
            return;
         end if;
         Ok1 := Patch_Bytes_Safe (G1_Addr, Pat_G1);
         Ok2 := Patch_Bytes_Safe (G2_Addr, Pat_G2);
      else
         Ok1 := Patch_Bytes_Safe (G1_Addr, Orig_G1);
         Ok2 := Patch_Bytes_Safe (G2_Addr, Orig_G2);
      end if;

      if Ok1 and then Ok2 then
         G_Nightmare_Applied := Enable;
         Log_Line
           ("Nightmare Mode unlock: "
            & (if Enable then "ENABLED (memory-only, SAVEDATA untouched)" else "DISABLED (vanilla)"));
      end if;
   exception
      when others =>
         null;
   end Sync_Nightmare_Unlock;

   --  #14 Stabilize Lens5 cloth & spring fixed-timestep constants at high FPS (> 60 Hz)
   procedure Sync_Cloth_Timestep (Cfg : Mod_Config) is
      Desired_FPS : constant FPS_Target_Range :=
        (if Cfg.Enable_FPS_Unlock and then Cfg.Enable_Cloth_Stabilize
         then Cfg.Target_FPS else 60);
      Dt_Bits : constant Unsigned_32 := Stabilized_Cloth_Dt_Bits (Desired_FPS);
      Hz_Bits : constant Unsigned_32 := Target_FPS_Float_Bits (Desired_FPS);
      Ign     : Boolean;
      pragma Unreferenced (Ign);
   begin
      if not G_Installed or else Desired_FPS = G_Cloth_FPS_Applied then
         return;
      end if;

      --  Verify first .data slot still holds expected previous timestep before patching
      declare
         Prev_Dt : constant Unsigned_32 := Stabilized_Cloth_Dt_Bits (G_Cloth_FPS_Applied);
         Prev_Hz : constant Unsigned_32 := Target_FPS_Float_Bits (G_Cloth_FPS_Applied);
      begin
         if Read_U32 (G_Image_Base + RVA_Dt_Data_1) = Prev_Dt
           and then Read_U32 (G_Image_Base + RVA_Dt_Data_2) = Prev_Dt
           and then Read_U32 (G_Image_Base + RVA_Cloth_Imm_1) = Prev_Dt
           and then Read_U32 (G_Image_Base + RVA_Phys_Hz_Imm) = Prev_Hz
         then
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Dt_Data_1, Dt_Bits);
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Dt_Data_2, Dt_Bits);
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Cloth_Imm_1, Dt_Bits);
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Cloth_Imm_2, Dt_Bits);
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Cloth_Imm_3, Dt_Bits);
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Cloth_Imm_4, Dt_Bits);
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Phys_Hz_Imm, Hz_Bits);
            Ign := Patch_U32_Safe (G_Image_Base + RVA_Phys_Dt_Imm, Dt_Bits);
            G_Cloth_FPS_Applied := Desired_FPS;
            Log_Line ("Cloth/Physics fixed-dt stabilized for"
                      & Natural'Image (Desired_FPS) & " FPS");
         end if;
      end;
   exception
      when others =>
         null;
   end Sync_Cloth_Timestep;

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

   --  Returns True ONLY for pure in-game progression unlock condition types
   --  (strictly excluding cases 15..18 which are Steam DLC ownership checks
   --   and cases 4, 20 which are unused/false).
   function Is_Progression_Unlock_Case (Case_Idx : Natural) return Boolean is
     (Case_Idx in 1 .. 3
      or else Case_Idx in 5 .. 14
      or else Case_Idx = 19);

   procedure Sync_Progression_Unlocks (Enable : Boolean) is
      JT_Addr  : constant Address := G_Image_Base + RVA_Unlock_Jump_Table;
      Old_Prot : aliased Win_DWORD := 0;
      Dummy    : aliased Win_DWORD := 0;
   begin
      if not G_Installed or else Enable = G_Unlock_Applied then
         return;
      end if;

      if VirtualProtect (JT_Addr, 21 * 4, PAGE_READWRITE, Old_Prot'Access) = 0 then
         return;
      end if;

      for I in 0 .. 20 loop
         if Is_Progression_Unlock_Case (I) then
            declare
               Entry_Val : Unsigned_32
                 with Address => JT_Addr + Storage_Offset (I) * 4, Import, Volatile;
            begin
               if Enable then
                  Entry_Val := RVA_Unlock_Return_True;
               else
                  Entry_Val := G_Orig_Jump_Table (I);
               end if;
            end;
         end if;
      end loop;

      if VirtualProtect (JT_Addr, 21 * 4, Old_Prot, Dummy'Access) = 0 then
         null;
      end if;

      G_Unlock_Applied := Enable;
      Log_Line
        ("In-game progression unlocks (Costumes/Accessories/Bonuses): "
         & (if Enable then "ENABLED (memory-only, SAVEDATA untouched)" else "DISABLED (vanilla)"));
   exception
      when others =>
         null;
   end Sync_Progression_Unlocks;

   procedure Hooked_MenuSetup_Update (This : Address)
     with Convention => C;

   procedure Hooked_MenuSetup_Update (This : Address) is
      Cfg      : Mod_Config;
      List_Ptr : Address;
      Count    : Integer_32;
      Item     : Address;
      Cond_Ty  : Integer_32;
   begin
      if G_Orig_MenuSetup_Upd = null then
         return;
      end if;

      Maybe_Reload_Config;
      Cfg := Current_Config;
      Sync_Progression_Unlocks (Cfg.Enable_Costume_Unlock);
      Sync_Nightmare_Unlock (Cfg.Enable_Nightmare_Unlock);
      Sync_Cloth_Timestep (Cfg);

      G_Orig_MenuSetup_Upd (This);

      if not Cfg.Enable_Costume_Unlock or else This = Null_Address then
         return;
      end if;

      List_Ptr := Read_Addr (This + Off_MenuSetup_List_Ptr);
      Count    := Read_I32 (This + Off_MenuSetup_List_Cnt);

      if List_Ptr = Null_Address or else Count <= 0 or else Count > 512 then
         return;
      end if;

      --  Mark non-DLC progression entries as unlocked & equippable in UI memory only
      for I in 0 .. Natural (Count - 1) loop
         Item    := List_Ptr + Storage_Offset (I) * MenuSetup_Item_Stride;
         Cond_Ty := Read_I32 (Item + 16#0C#);
         if Cond_Ty >= 0 and then Cond_Ty <= 20
           and then (Cond_Ty = 0 or else Is_Progression_Unlock_Case (Natural (Cond_Ty)))
         then
            Write_U8 (Item + 16#18#, 1);
            Write_U8 (Item + 16#19#, 1);
         end if;
      end loop;
   exception
      when others =>
         null;
   end Hooked_MenuSetup_Update;

   function Verify_Fingerprints (Base : Address) return Boolean is
      JT_Addr : constant Address := Base + RVA_Unlock_Jump_Table;
   begin
      if Base = Null_Address or else Read_U16 (Base) /= 16#5A4D# then
         return False;
      end if;

      --  Verify CheckProgressionUnlockCondition jump table invariants
      if Read_U32 (JT_Addr) /= RVA_Unlock_Return_True
        or else Read_U32 (JT_Addr + 4 * 4) /= RVA_Unlock_Return_False
        or else Read_U32 (JT_Addr + 20 * 4) /= RVA_Unlock_Return_False
      then
         return False;
      end if;

      return True;
   exception
      when others =>
         return False;
   end Verify_Fingerprints;

   procedure Install_Extras_Hooks is
      HMod     : constant Win_HModule := GetModuleHandleA (Null_Address);
      Base     : constant Address := U64_To_Addr (Unsigned_64 (HMod));
      Cfg      : constant Mod_Config := Current_Config;
      Orig_Ptr : Address;
   begin
      if G_Installed or else HMod = Null_Module then
         return;
      end if;

      if not Verify_Fingerprints (Base) then
         Log_Line ("Extras hooks skipped: executable version fingerprint mismatch");
         return;
      end if;

      G_Image_Base := Base;

      --  Snapshot original jump table before any mutation
      for I in 0 .. 20 loop
         G_Orig_Jump_Table (I) :=
           Read_U32 (Base + RVA_Unlock_Jump_Table + Storage_Offset (I) * 4);
      end loop;

      --  Hook Z4MenuSetup::Update (slot 3) for live memory-only equippable unlocks
      if Patch_Direct_Slot
           (Base + RVA_MenuSetup_VTable + Storage_Offset (Slot_MenuSetup_Update) * 8,
            Hooked_MenuSetup_Update'Address,
            Orig_Ptr)
      then
         G_Orig_MenuSetup_Upd := To_MenuSetup_Fn (Orig_Ptr);
      end if;

      G_Installed := True;

      --  Apply in-game progression unlock, Nightmare unlock, & cloth timestep from config
      if Cfg.Enable_Costume_Unlock then
         Sync_Progression_Unlocks (True);
      end if;
      if Cfg.Enable_Nightmare_Unlock then
         Sync_Nightmare_Unlock (True);
      end if;
      if Cfg.Enable_FPS_Unlock and then Cfg.Enable_Cloth_Stabilize
        and then Cfg.Target_FPS > 60
      then
         Sync_Cloth_Timestep (Cfg);
      end if;
   exception
      when others =>
         Log_Line ("Extras hook installation encountered an unexpected error");
   end Install_Extras_Hooks;

   procedure Sync_Extras_Hot_Config (Cfg : Mod_Config) is
   begin
      if not G_Installed then
         return;
      end if;
      Sync_Progression_Unlocks (Cfg.Enable_Costume_Unlock);
      Sync_Nightmare_Unlock (Cfg.Enable_Nightmare_Unlock);
      Sync_Cloth_Timestep (Cfg);
   end Sync_Extras_Hot_Config;

end Lunar_Extras_Hook;
