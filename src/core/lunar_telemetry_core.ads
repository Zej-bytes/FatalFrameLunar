pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_Telemetry_Core is

   Max_Telemetry_Line : constant := 1024;
   subtype Telemetry_Line_Length is Natural range 0 .. Max_Telemetry_Line;
   subtype Telemetry_Line_Buffer is String (1 .. Max_Telemetry_Line);

   --  Live HDRObject / Frame telemetry snapshot (fixed-point milli-units so
   --  formatting is locale-independent, deterministic, and 100% SPARK Silver-proved).
   type HDR_Telemetry_Sample is record
      Exposure_Milli    : Integer_32 := 0;
      Range_Min_Milli   : Integer_32 := 0;
      Range_Max_Milli   : Integer_32 := 0;
      Adapt_Rate_Milli  : Integer_32 := 0;
      Adapt_Dt_Ms_Milli : Integer_32 := 33_333;
      Bloom_W_Milli     : Integer_32 := 0;
      Darkness_Milli    : Integer_32 := 0;
      Dof_Milli         : Integer_32 := 0;
      Vignette_Milli    : Integer_32 := 0;
      Grain_On          : Boolean    := False;
      Fxaa_Disabled     : Boolean    := False;
      Frameskip_On      : Boolean    := False;
      Valid             : Boolean    := False;
   end record;

   --  Flat RFC-4180 CSV header for direct pandas.read_csv() / Google Colab plotting.
   function Frametimes_CSV_Header return String
     with Global => null;

   procedure Format_Frametime_CSV
     (Frame_Idx    : Unsigned_64;
      Timestamp_Ms : Unsigned_64;
      Dt_Ms_Milli  : Natural;
      FPS_Tenth    : Natural;
      AB_Bypass    : Boolean;
      AB_Mode      : AB_PostFX_Mode_Kind;
      HDR_Active   : Boolean;
      Shadow_Tier  : Shadow_Tier_Kind;
      HDR_Snap     : HDR_Telemetry_Sample;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
     with Global  => null,
          Depends => ((Buf, Len) => (Frame_Idx, Timestamp_Ms, Dt_Ms_Milli,
                                     FPS_Tenth, AB_Bypass, AB_Mode, HDR_Active,
                                     Shadow_Tier, HDR_Snap)),
          Always_Terminates;

   --  Single-line JSONL event for DX11 shadow/depth/RT CreateTexture2D allocations.
   procedure Format_Tex_Alloc_JSONL
     (Timestamp_Ms : Unsigned_64;
      Frame_Idx    : Unsigned_64;
      Width        : Unsigned_32;
      Height       : Unsigned_32;
      Format       : Unsigned_32;
      Bind_Flags   : Unsigned_32;
      Mip_Levels   : Unsigned_32;
      Sample_Count : Unsigned_32;
      Shadow_Tier  : Shadow_Tier_Kind;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
     with Global  => null,
          Depends => ((Buf, Len) => (Timestamp_Ms, Frame_Idx, Width, Height,
                                     Format, Bind_Flags, Mip_Levels,
                                     Sample_Count, Shadow_Tier)),
          Always_Terminates;

   --  Single-line JSONL event for fingerprinted memory/vtable patch status.
   procedure Format_Patch_JSONL
     (Timestamp_Ms : Unsigned_64;
      Subsystem    : String;
      Target_Name  : String;
      RVA          : Unsigned_32;
      Status       : String;
      Detail       : String;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
     with Global  => null,
          Depends => ((Buf, Len) => (Timestamp_Ms, Subsystem, Target_Name, RVA,
                                     Status, Detail)),
          Always_Terminates,
          Pre     => Subsystem'Length <= 48
                     and then Target_Name'Length <= 64
                     and then Status'Length <= 32
                     and then Detail'Length <= 260;

   --  Single-line JSONL event for A/B toggles, hot-reloads, and F11 bookmarks.
   procedure Format_AB_Snapshot_JSONL
     (Timestamp_Ms : Unsigned_64;
      Frame_Idx    : Unsigned_64;
      Event_Name   : String;
      AB_Bypass    : Boolean;
      AB_Mode      : AB_PostFX_Mode_Kind;
      FPS_Tenth    : Natural;
      Shadow_Tier  : Shadow_Tier_Kind;
      HDR_Snap     : HDR_Telemetry_Sample;
      Note         : String;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
     with Global  => null,
          Depends => ((Buf, Len) => (Timestamp_Ms, Frame_Idx, Event_Name,
                                     AB_Bypass, AB_Mode, FPS_Tenth,
                                     Shadow_Tier, HDR_Snap, Note)),
          Always_Terminates,
          Pre     => Event_Name'Length <= 48
                     and then Note'Length <= 260;

end Lunar_Telemetry_Core;
