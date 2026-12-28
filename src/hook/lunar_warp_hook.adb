pragma SPARK_Mode (Off);

with Ada.Unchecked_Conversion;
with Interfaces;              use Interfaces;
with Interfaces.C;            use Interfaces.C;
with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;
with Lunar_Warp_Core;         use Lunar_Warp_Core;
with Lunar_Win32_FFI;         use Lunar_Win32_FFI;
with Lunar_Hook_State;        use Lunar_Hook_State;
with Lunar_Telemetry;         use Lunar_Telemetry;
with Lunar_XAudio_Hook;       use Lunar_XAudio_Hook;

package body Lunar_Warp_Hook is

   --  Verified RVAs for retail v1.0.0.4 (ImageBase 0x140000000)
   --  RoomManager vtable (0x141E849C8), slot[9] Update -> thunk 0x14003ABD9 (FUN_14112A280)
   RVA_RoomMgr_VTable_Slot9 : constant Storage_Offset := 16#01E8_4A10#;
   RVA_RoomMgr_Slot9_Thunk  : constant Storage_Offset := 16#0003_ABD9#;

   --  RoomManager::RequestRoomChange (FUN_1411306D0)
   RVA_Request_Room_Change  : constant Storage_Offset := 16#0113_06D0#;

   --  Door::SetLocked (0x1411B9AB0)
   RVA_Door_Set_Locked      : constant Storage_Offset := 16#011B_9AB0#;

   --  Live gameplay singletons
   RVA_Global_Player_Ptr    : constant Storage_Offset := 16#0326_4048#;
   RVA_Global_Room_Ptr      : constant Storage_Offset := 16#0326_7368#;
   RVA_Global_Alt_Room_Ptr  : constant Storage_Offset := 16#0327_C0F0#;

   --  Verified struct field offsets
   Off_RM_Player_Ptr        : constant Storage_Offset := 16#0118#;
   Off_RM_Transition_State  : constant Storage_Offset := 16#01A8#;
   Off_RM_Current_Room      : constant Storage_Offset := 16#01B4#;

   Off_Room_ID_Packed       : constant Storage_Offset := 16#0020#;
   Off_Room_Kind            : constant Storage_Offset := 16#0028#;
   Off_Room_Door_Head       : constant Storage_Offset := 16#0A88#;
   Off_Door_Next            : constant Storage_Offset := 16#0010#;

   Off_Pc_Pos_X             : constant Storage_Offset := 16#0698#;
   Off_Pc_Pos_Y             : constant Storage_Offset := 16#069C#;
   Off_Pc_Pos_Z             : constant Storage_Offset := 16#06A0#;
   Off_Pc_Follow_Cam        : constant Storage_Offset := 16#05D0#; --  0xBA * 8
   Off_Pc_VTable_SetPos     : constant Storage_Offset := 16#0208#;
   Off_Cam_VTable_Reset     : constant Storage_Offset := 16#0050#;

   type RoomMgr_Update_Fn is access procedure (This : Address)
     with Convention => C;

   type Request_Room_Change_Fn is access function
     (This       : Address;
      Room_ID    : Unsigned_32;
      Spawn_Mode : Integer_32;
      With_Fade  : Unsigned_8) return Unsigned_8
     with Convention => C;

   type Door_Set_Locked_Fn is access function
     (Door   : Address;
      Locked : Unsigned_32) return Unsigned_8
     with Convention => C;

   type Vec3_F32 is record
      X, Y, Z : Interfaces.C.C_float := 0.0;
   end record with Convention => C;

   type Pc_Set_Pos_Fn is access procedure
     (Player : Address;
      Pos    : access Vec3_F32;
      Flag   : Integer_32)
     with Convention => C;

   type Cam_Reset_Fn is access procedure (Cam : Address)
     with Convention => C;

   function To_RM_Update is new Ada.Unchecked_Conversion (Address, RoomMgr_Update_Fn);
   function To_Req_Change is new Ada.Unchecked_Conversion (Address, Request_Room_Change_Fn);
   function To_Door_Lock is new Ada.Unchecked_Conversion (Address, Door_Set_Locked_Fn);
   function To_Pc_Set_Pos is new Ada.Unchecked_Conversion (Address, Pc_Set_Pos_Fn);
   function To_Cam_Reset is new Ada.Unchecked_Conversion (Address, Cam_Reset_Fn);
   function U64_To_Addr is new Ada.Unchecked_Conversion (Unsigned_64, Address);

   G_Image_Base         : Address := Null_Address;
   G_Installed          : Boolean := False;
   G_Orig_RM_Update     : RoomMgr_Update_Fn := null;
   G_Req_Room_Change    : Request_Room_Change_Fn := null;
   G_Door_Set_Locked    : Door_Set_Locked_Fn := null;

   G_Map_Handle         : Win_Handle := Null_Handle;
   G_Map_View           : Address := Null_Address;
   G_Last_Status_Ms     : Unsigned_64 := 0;
   G_Prev_Room_ID       : Unsigned_32 := 0;

   function Is_Plausible_Ptr (P : Address) return Boolean is
      V : constant Integer_Address := To_Integer (P);
   begin
      return V >= 16#0001_0000# and then V < 16#0000_7FFF_FFFF_0000#;
   end Is_Plausible_Ptr;

   function Read_U8 (Addr : Address) return Unsigned_8 is
      V : Unsigned_8 with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_U8;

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

   function Read_F32 (Addr : Address) return Interfaces.C.C_float is
      V : Interfaces.C.C_float with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_F32;

   function Read_Addr (Addr : Address) return Address is
      V : Address with Address => Addr, Import, Volatile;
   begin
      return V;
   end Read_Addr;

   function Clamp_Float_To_MM (F : Interfaces.C.C_float) return Integer_32 is
      V : constant Long_Float := Long_Float (F);
   begin
      if not V'Valid then
         return 0;
      elsif V > Long_Float (Max_Coord_Abs_MM) then
         return Max_Coord_Abs_MM;
      elsif V < Long_Float (-Max_Coord_Abs_MM) then
         return -Max_Coord_Abs_MM;
      else
         return Integer_32 (V);
      end if;
   exception
      when others =>
         return 0;
   end Clamp_Float_To_MM;

   function Resolve_Active_Room return Address is
      Alt_P : Address;
      Pri_P : Address;
   begin
      if G_Image_Base = Null_Address then
         return Null_Address;
      end if;
      Alt_P := Read_Addr (G_Image_Base + RVA_Global_Alt_Room_Ptr);
      if Is_Plausible_Ptr (Alt_P) and then Read_I32 (Alt_P + Off_Room_Kind) = 3 then
         return Alt_P;
      end if;
      Pri_P := Read_Addr (G_Image_Base + RVA_Global_Room_Ptr);
      if Is_Plausible_Ptr (Pri_P) then
         return Pri_P;
      end if;
      return Null_Address;
   end Resolve_Active_Room;

   function Count_Room_Doors (Room_Ptr : Address) return Unsigned_32 is
      Door : Address;
      Cnt  : Unsigned_32 := 0;
   begin
      if not Is_Plausible_Ptr (Room_Ptr) then
         return 0;
      end if;
      Door := Read_Addr (Room_Ptr + Off_Room_Door_Head);
      for Step in 1 .. Max_Door_Walk_Steps loop
         exit when not Is_Plausible_Ptr (Door);
         Cnt := Cnt + 1;
         Door := Read_Addr (Door + Off_Door_Next);
      end loop;
      return Cnt;
   end Count_Room_Doors;

   function Unlock_Current_Room_Doors return Unsigned_32 is
      Room_Ptr : constant Address := Resolve_Active_Room;
      Door     : Address;
      Unlocked : Unsigned_32 := 0;
   begin
      if not Is_Plausible_Ptr (Room_Ptr) or else G_Door_Set_Locked = null then
         return 0;
      end if;
      Door := Read_Addr (Room_Ptr + Off_Room_Door_Head);
      for Step in 1 .. Max_Door_Walk_Steps loop
         exit when not Is_Plausible_Ptr (Door);
         if G_Door_Set_Locked (Door, 0) /= 0 then
            Unlocked := Unlocked + 1;
         end if;
         Door := Read_Addr (Door + Off_Door_Next);
      end loop;
      return Unlocked;
   end Unlock_Current_Room_Doors;

   function Read_Live_Room_ID (RM_This : Address) return Unsigned_32 is
      Room_Ptr : constant Address := Resolve_Active_Room;
      RM_ID    : Unsigned_32 := 0;
   begin
      if Is_Plausible_Ptr (Room_Ptr) then
         declare
            Packed : constant Unsigned_32 := Read_U32 (Room_Ptr + Off_Room_ID_Packed);
            ID     : constant Unsigned_32 := Shift_Right (Packed, 8) and 16#FFFF#;
         begin
            if Is_Valid_Room_ID (ID) then
               return ID;
            end if;
         end;
      end if;
      if Is_Plausible_Ptr (RM_This) then
         RM_ID := Read_U32 (RM_This + Off_RM_Current_Room);
         if Is_Valid_Room_ID (RM_ID) then
            return RM_ID;
         end if;
      end if;
      return 0;
   end Read_Live_Room_ID;

   function Resolve_Player (RM_This : Address) return Address is
      P : Address := Null_Address;
   begin
      if Is_Plausible_Ptr (RM_This) then
         P := Read_Addr (RM_This + Off_RM_Player_Ptr);
         if Is_Plausible_Ptr (P) then
            return P;
         end if;
      end if;
      if G_Image_Base /= Null_Address then
         P := Read_Addr (G_Image_Base + RVA_Global_Player_Ptr);
         if Is_Plausible_Ptr (P) then
            return P;
         end if;
      end if;
      return Null_Address;
   end Resolve_Player;

   procedure Hooked_RoomManager_Update (This : Address)
     with Convention => C;

   procedure Hooked_RoomManager_Update (This : Address) is
      Now_Ms : Unsigned_64;
   begin
      if G_Map_View /= Null_Address and then Is_Plausible_Ptr (This) then
         declare
            Bridge : Warp_Bridge_Block
              with Address => G_Map_View, Import, Volatile;
            Player : constant Address := Resolve_Player (This);
            Cur_ID : constant Unsigned_32 := Read_Live_Room_ID (This);
            Busy   : constant Boolean := (Read_I32 (This + Off_RM_Transition_State) /= 0);
            Seq    : constant Unsigned_32 := Bridge.Cmd_Seq;
            Ack    : constant Unsigned_32 := Bridge.Ack_Seq;
            Force_Status : Boolean := False;
         begin
            --  Process pending Live Warp command on the exact RoomManager game thread
            if Seq /= Ack then
               declare
                  Cmd : constant Unsigned_32 := Bridge.Cmd_Type;
                  Res : Unsigned_32 := Warp_Res_Not_In_Game;
                  Val : Unsigned_32 := 0;
               begin
                  if Cmd = Warp_Cmd_Room then
                     declare
                        Tgt : constant Unsigned_32 := Bridge.Target_Room_ID;
                     begin
                        if Player = Null_Address or else G_Req_Room_Change = null then
                           Res := Warp_Res_Not_In_Game;
                        elsif Busy then
                           Res := Warp_Res_Busy;
                        elsif not Is_Valid_Room_ID (Tgt) then
                           Res := Warp_Res_Invalid_Room;
                        elsif Cur_ID = Tgt then
                           Res := Warp_Res_Same_Room;
                        else
                           declare
                              Ok : constant Unsigned_8 :=
                                G_Req_Room_Change (This, Tgt, 0, 0);
                           begin
                              if Ok /= 0 then
                                 if Is_Valid_Room_ID (Cur_ID) then
                                    G_Prev_Room_ID := Cur_ID;
                                 end if;
                                 Res := Warp_Res_OK;
                                 Val := Tgt;
                                 Log_Line ("LiveWarp: RoomChange -> R" & Unsigned_32'Image (Tgt));
                                 Record_Patch_Status
                                   ("WARP", "room_change", 16#0113_06D0#, "ok",
                                    "target=R" & Unsigned_32'Image (Tgt));
                              else
                                 Res := Warp_Res_Invalid_Room;
                              end if;
                           end;
                        end if;
                     end;

                  elsif Cmd = Warp_Cmd_Unlock_Doors then
                     if Player = Null_Address then
                        Res := Warp_Res_Not_In_Game;
                     else
                        Val := Unlock_Current_Room_Doors;
                        Res := Warp_Res_OK;
                        Log_Line ("LiveWarp: Unlocked doors =" & Unsigned_32'Image (Val));
                        Record_Patch_Status
                          ("WARP", "unlock_doors", 16#011B_9AB0#, "ok",
                           "count=" & Unsigned_32'Image (Val));
                     end if;

                  elsif Cmd = Warp_Cmd_Set_Pos then
                     declare
                        TX : constant Integer_32 := Bridge.Target_X_MM;
                        TY : constant Integer_32 := Bridge.Target_Y_MM;
                        TZ : constant Integer_32 := Bridge.Target_Z_MM;
                     begin
                        if Player = Null_Address then
                           Res := Warp_Res_Not_In_Game;
                        elsif Busy then
                           Res := Warp_Res_Busy;
                        elsif not Is_Valid_Position_MM (TX, TY, TZ) then
                           Res := Warp_Res_Invalid_Pos;
                        else
                           declare
                              VTable : constant Address := Read_Addr (Player);
                              Set_Fn : Address;
                              Vec    : aliased Vec3_F32 :=
                                (X => Interfaces.C.C_float (TX),
                                 Y => Interfaces.C.C_float (TY),
                                 Z => Interfaces.C.C_float (TZ));
                              Cam    : Address;
                           begin
                              if Is_Plausible_Ptr (VTable) then
                                 Set_Fn := Read_Addr (VTable + Off_Pc_VTable_SetPos);
                                 if Is_Plausible_Ptr (Set_Fn) then
                                    To_Pc_Set_Pos (Set_Fn) (Player, Vec'Access, 1);
                                    Cam := Read_Addr (Player + Off_Pc_Follow_Cam);
                                    if Is_Plausible_Ptr (Cam) then
                                       declare
                                          Cam_VT : constant Address := Read_Addr (Cam);
                                          Rst_Fn : Address;
                                       begin
                                          if Is_Plausible_Ptr (Cam_VT) then
                                             Rst_Fn := Read_Addr (Cam_VT + Off_Cam_VTable_Reset);
                                             if Is_Plausible_Ptr (Rst_Fn) then
                                                To_Cam_Reset (Rst_Fn) (Cam);
                                             end if;
                                          end if;
                                       end;
                                    end if;
                                    Res := Warp_Res_OK;
                                    Val := Cur_ID;
                                    Log_Line ("LiveWarp: PcSetPosition ("
                                              & Integer_32'Image (TX) & ","
                                              & Integer_32'Image (TY) & ","
                                              & Integer_32'Image (TZ) & ")");
                                 end if;
                              end if;
                           end;
                        end if;
                     end;
                  else
                     Res := Warp_Res_Idle;
                  end if;

                  Bridge.Last_Result_Code  := Res;
                  Bridge.Last_Result_Value := Val;
                  Bridge.Ack_Seq           := Seq;
                  Force_Status             := True;
               end;
            end if;

            --  Publish live room ID to Reactive Horror Audio & update room reverb safely
            Update_Live_Room_ID (Cur_ID);
            Sync_Reactive_Reverb;

            --  Publish live game telemetry to shared memory (~15 Hz or on command)
            Now_Ms := GetTickCount64;
            if Force_Status or else Now_Ms - G_Last_Status_Ms >= 65 then
               G_Last_Status_Ms := Now_Ms;
               Bridge.Magic            := Warp_Bridge_Magic;
               Bridge.Version          := Warp_Bridge_Version;
               Bridge.Hook_Ready       := 1;
               Bridge.In_Game          := (if Player /= Null_Address then 1 else 0);
               Bridge.Transition_Busy  := (if Busy then 1 else 0);
               Bridge.Current_Room_ID  := Cur_ID;
               Bridge.Previous_Room_ID := G_Prev_Room_ID;
               Bridge.Door_Count       := Count_Room_Doors (Resolve_Active_Room);
               if Player /= Null_Address then
                  Bridge.Pos_X_MM := Clamp_Float_To_MM (Read_F32 (Player + Off_Pc_Pos_X));
                  Bridge.Pos_Y_MM := Clamp_Float_To_MM (Read_F32 (Player + Off_Pc_Pos_Y));
                  Bridge.Pos_Z_MM := Clamp_Float_To_MM (Read_F32 (Player + Off_Pc_Pos_Z));
               else
                  Bridge.Pos_X_MM := 0;
                  Bridge.Pos_Y_MM := 0;
                  Bridge.Pos_Z_MM := 0;
               end if;
               Bridge.Heartbeat_Ms := Now_Ms;
            end if;
         end;
      end if;

      if G_Orig_RM_Update /= null then
         G_Orig_RM_Update (This);
      end if;
   exception
      when others =>
         if G_Orig_RM_Update /= null then
            G_Orig_RM_Update (This);
         end if;
   end Hooked_RoomManager_Update;

   function Patch_VTable_Slot_Safe
     (Slot_Addr   : Address;
      Replacement : Address;
      Original    : out Address) return Boolean
   is
      Old_Prot : aliased Win_DWORD := 0;
      Dummy    : aliased Win_DWORD := 0;
      Slot_Val : Address with Address => Slot_Addr, Import, Volatile;
   begin
      Original := Null_Address;
      if VirtualProtect (Slot_Addr, 8, PAGE_READWRITE, Old_Prot'Access) = 0 then
         return False;
      end if;
      Original := Slot_Val;
      Slot_Val := Replacement;
      if VirtualProtect (Slot_Addr, 8, Old_Prot, Dummy'Access) = 0 then
         null;
      end if;
      return True;
   end Patch_VTable_Slot_Safe;

   procedure Init_Shared_Memory is
      Map_Name : constant wchar_array := To_Wide_C ("Local\LunarWarpBridge_v1");
   begin
      if G_Map_View /= Null_Address then
         return;
      end if;
      G_Map_Handle := CreateFileMappingW_Sys
        (HFile       => INVALID_HANDLE_VALUE,
         Sec_Attrs   => Null_Address,
         Protect     => PAGE_READWRITE,
         Max_Size_Hi => 0,
         Max_Size_Lo => 256,
         Name        => Map_Name);
      if G_Map_Handle = Null_Handle then
         Log_Line ("LiveWarp: CreateFileMappingW failed");
         return;
      end if;
      G_Map_View := MapViewOfFile_Sys
        (HMap       => G_Map_Handle,
         Access_Flg => FILE_MAP_ALL_ACCESS,
         Offset_Hi  => 0,
         Offset_Lo  => 0,
         Num_Bytes  => 256);
      if G_Map_View = Null_Address then
         declare
            Ign : constant Win_BOOL := CloseHandle_Sys (G_Map_Handle);
            pragma Unreferenced (Ign);
         begin
            G_Map_Handle := Null_Handle;
         end;
         Log_Line ("LiveWarp: MapViewOfFile failed");
         return;
      end if;

      declare
         Bridge : Warp_Bridge_Block with Address => G_Map_View, Import, Volatile;
      begin
         Bridge := (others => <>);
         Bridge.Magic      := Warp_Bridge_Magic;
         Bridge.Version    := Warp_Bridge_Version;
         Bridge.Hook_Ready := 0;
      end;
   end Init_Shared_Memory;

   procedure Install_Warp_Hook is
      Main_Mod : constant Win_HModule := GetModuleHandleA (Null_Address);
   begin
      if G_Installed or else Main_Mod = Null_Module then
         return;
      end if;
      G_Installed  := True;
      G_Image_Base := U64_To_Addr (Unsigned_64 (Main_Mod));

      Init_Shared_Memory;

      --  Verify RequestRoomChange prologue: 48 89 5C 24 08 (mov [rsp+8], rbx)
      declare
         Req_Addr : constant Address := G_Image_Base + RVA_Request_Room_Change;
      begin
         if Read_U8 (Req_Addr + 0) = 16#48#
           and then Read_U8 (Req_Addr + 1) = 16#89#
           and then Read_U8 (Req_Addr + 2) = 16#5C#
           and then Read_U8 (Req_Addr + 3) = 16#24#
           and then Read_U8 (Req_Addr + 4) = 16#08#
         then
            G_Req_Room_Change := To_Req_Change (Req_Addr);
         else
            Log_Line ("LiveWarp: RequestRoomChange fingerprint mismatch");
         end if;
      end;

      --  Verify Door::SetLocked prologue: 8B 41 34 25 00 FF FF 00
      declare
         Door_Addr : constant Address := G_Image_Base + RVA_Door_Set_Locked;
      begin
         if Read_U8 (Door_Addr + 0) = 16#8B#
           and then Read_U8 (Door_Addr + 1) = 16#41#
           and then Read_U8 (Door_Addr + 2) = 16#34#
           and then Read_U8 (Door_Addr + 3) = 16#25#
         then
            G_Door_Set_Locked := To_Door_Lock (Door_Addr);
         else
            Log_Line ("LiveWarp: Door::SetLocked fingerprint mismatch");
         end if;
      end;

      --  Verify RoomManager vtable slot[9] points to expected Update thunk
      declare
         Slot_Addr : constant Address := G_Image_Base + RVA_RoomMgr_VTable_Slot9;
         Cur_Val   : constant Address := Read_Addr (Slot_Addr);
         Exp_Thunk : constant Address := G_Image_Base + RVA_RoomMgr_Slot9_Thunk;
         Orig_Fn   : Address := Null_Address;
      begin
         if Cur_Val = Exp_Thunk then
            if Patch_VTable_Slot_Safe
              (Slot_Addr, Hooked_RoomManager_Update'Address, Orig_Fn)
            then
               G_Orig_RM_Update := To_RM_Update (Orig_Fn);
               if G_Map_View /= Null_Address then
                  declare
                     Bridge : Warp_Bridge_Block
                       with Address => G_Map_View, Import, Volatile;
                  begin
                     Bridge.Hook_Ready := 1;
                  end;
               end if;
               Log_Line ("LiveWarp: RoomManager::Update vtable hooked cleanly");
            end if;
         else
            Log_Line ("LiveWarp: RoomManager vtable slot[9] fingerprint mismatch");
         end if;
      end;
   exception
      when others =>
         Log_Line ("LiveWarp: Exception during Install_Warp_Hook");
   end Install_Warp_Hook;

   procedure Shutdown_Warp_Hook is
      Ign : Win_BOOL;
      pragma Unreferenced (Ign);
   begin
      if G_Map_View /= Null_Address then
         declare
            Bridge : Warp_Bridge_Block with Address => G_Map_View, Import, Volatile;
         begin
            Bridge.In_Game    := 0;
            Bridge.Hook_Ready := 0;
         end;
         Ign := UnmapViewOfFile_Sys (G_Map_View);
         G_Map_View := Null_Address;
      end if;
      if G_Map_Handle /= Null_Handle then
         Ign := CloseHandle_Sys (G_Map_Handle);
         G_Map_Handle := Null_Handle;
      end if;
   end Shutdown_Warp_Hook;

end Lunar_Warp_Hook;
