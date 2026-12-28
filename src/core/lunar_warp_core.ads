pragma SPARK_Mode (On);

with Interfaces; use Interfaces;

package Lunar_Warp_Core is

   Warp_Bridge_Magic   : constant Unsigned_32 := 16#5052_574C#; --  "LWRP"
   Warp_Bridge_Version : constant Unsigned_32 := 1;

   --  IPC Command codes written by Mod Manager, executed on RoomManager thread
   Warp_Cmd_None         : constant Unsigned_32 := 0;
   Warp_Cmd_Room         : constant Unsigned_32 := 1;
   Warp_Cmd_Unlock_Doors : constant Unsigned_32 := 2;
   Warp_Cmd_Set_Pos      : constant Unsigned_32 := 3;

   --  IPC Result codes written back by hook on Ack_Seq update
   Warp_Res_Idle         : constant Unsigned_32 := 0;
   Warp_Res_OK           : constant Unsigned_32 := 1;
   Warp_Res_Busy         : constant Unsigned_32 := 2;
   Warp_Res_Same_Room    : constant Unsigned_32 := 3;
   Warp_Res_Invalid_Room : constant Unsigned_32 := 4;
   Warp_Res_Not_In_Game  : constant Unsigned_32 := 5;
   Warp_Res_Invalid_Pos  : constant Unsigned_32 := 6;

   --  Hard safety bounds for room IDs, coordinates (mm), and door-list walks
   Max_Room_ID           : constant Unsigned_32 := 9999;
   Max_Coord_Abs_MM      : constant Integer_32  := 500_000; --  +/- 500 m
   Max_Door_Walk_Steps   : constant Natural     := 256;
   Heartbeat_Stale_Ms    : constant Unsigned_64 := 2_000;

   type Area_Filter_Kind is
     (Area_All_Playable,
      Area_Haibara_Infirmary,
      Area_Rogetsu_Hall,
      Area_Yomotsuki_Temple,
      Area_Lighthouse_Shrine,
      Area_Special_Cutscene);

   subtype Room_Name_Length is Natural range 0 .. 48;
   subtype Room_Name_String is String (1 .. 48);

   type Room_Catalog_Entry is record
      Room_ID : Unsigned_32;
      Area    : Area_Filter_Kind;
      Label   : Room_Name_String;
      Len     : Room_Name_Length;
   end record;

   --  All 84 numeric retail stage rooms (R101..R902) verified from binary\stage\
   --  and MAP_*.kscl floor layouts.
   Room_Catalog_Count : constant := 84;
   subtype Room_Catalog_Index is Positive range 1 .. Room_Catalog_Count;

   function Get_Room_Entry (Idx : Room_Catalog_Index) return Room_Catalog_Entry
     with Global => null;

   function Room_Matches_Filter
     (Entry_Area : Area_Filter_Kind;
      Filter     : Area_Filter_Kind) return Boolean
   is (if Filter = Area_All_Playable then Entry_Area /= Area_Special_Cutscene
       else Entry_Area = Filter)
     with Global => null;

   function Is_Valid_Room_ID (ID : Unsigned_32) return Boolean is
     (ID >= 1 and then ID <= Max_Room_ID)
     with Global => null;

   function Is_Known_Retail_Room (ID : Unsigned_32) return Boolean
     with Global => null;

   function Find_Room_Index (ID : Unsigned_32) return Natural
     with Global => null,
          Post   => Find_Room_Index'Result <= Room_Catalog_Count;

   function Is_Valid_Coord_MM (V : Integer_32) return Boolean is
     (V >= -Max_Coord_Abs_MM and then V <= Max_Coord_Abs_MM)
     with Global => null;

   function Is_Valid_Position_MM (X, Y, Z : Integer_32) return Boolean is
     (Is_Valid_Coord_MM (X)
      and then Is_Valid_Coord_MM (Y)
      and then Is_Valid_Coord_MM (Z))
     with Global => null;

   function Is_Bridge_Live
     (Magic        : Unsigned_32;
      Version      : Unsigned_32;
      In_Game      : Unsigned_32;
      Heartbeat_Ms : Unsigned_64;
      Now_Ms       : Unsigned_64) return Boolean
   is (Magic = Warp_Bridge_Magic
       and then Version = Warp_Bridge_Version
       and then In_Game /= 0
       and then Now_Ms >= Heartbeat_Ms
       and then (Now_Ms - Heartbeat_Ms) <= Heartbeat_Stale_Ms)
     with Global => null;

   --  Fixed C-ABI shared memory block (128 bytes) mapped at Local\LunarWarpBridge_v1
   type Warp_Bridge_Block is record
      Magic             : Unsigned_32 := 0; --  +0x00
      Version           : Unsigned_32 := 0; --  +0x04
      Heartbeat_Ms      : Unsigned_64 := 0; --  +0x08 (monotonic GetTickCount64)
      In_Game           : Unsigned_32 := 0; --  +0x10 (1 when RoomManager + Z4Pc active)
      Transition_Busy   : Unsigned_32 := 0; --  +0x14 (1 when [RoomMgr+0x1A8] /= 0)
      Current_Room_ID   : Unsigned_32 := 0; --  +0x18
      Previous_Room_ID  : Unsigned_32 := 0; --  +0x1C
      Door_Count        : Unsigned_32 := 0; --  +0x20
      Hook_Ready        : Unsigned_32 := 0; --  +0x24 (1 when RoomManager vtable hooked)
      Pos_X_MM          : Integer_32  := 0; --  +0x28
      Pos_Y_MM          : Integer_32  := 0; --  +0x2C
      Pos_Z_MM          : Integer_32  := 0; --  +0x30
      Reserved_Status   : Unsigned_32 := 0; --  +0x34
      --  Manager -> Hook command channel (Cmd_Seq incremented last)
      Cmd_Seq           : Unsigned_32 := 0; --  +0x38
      Cmd_Type          : Unsigned_32 := 0; --  +0x3C
      Target_Room_ID    : Unsigned_32 := 0; --  +0x40
      Target_X_MM       : Integer_32  := 0; --  +0x44
      Target_Y_MM       : Integer_32  := 0; --  +0x48
      Target_Z_MM       : Integer_32  := 0; --  +0x4C
      --  Hook -> Manager acknowledgement channel (Ack_Seq updated last)
      Ack_Seq           : Unsigned_32 := 0; --  +0x50
      Last_Result_Code  : Unsigned_32 := 0; --  +0x54
      Last_Result_Value : Unsigned_32 := 0; --  +0x58 (e.g., unlocked door count / room)
      Reserved_Tail_0   : Unsigned_32 := 0; --  +0x5C
      Reserved_Tail_1   : Unsigned_64 := 0; --  +0x60
      Reserved_Tail_2   : Unsigned_64 := 0; --  +0x68
      Reserved_Tail_3   : Unsigned_64 := 0; --  +0x70
      Reserved_Tail_4   : Unsigned_64 := 0; --  +0x78
   end record
     with Convention => C, Size => 1024;

end Lunar_Warp_Core;
