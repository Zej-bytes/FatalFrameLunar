pragma SPARK_Mode (On);

with Interfaces; use Interfaces;

package Lunar_Types is

   Max_Path_Length : constant := 260;
   Max_Line_Length : constant := 384;
   Max_Key_Length  : constant := 64;

   subtype Path_Length is Natural range 0 .. Max_Path_Length;
   subtype Path_Index  is Positive range 1 .. Max_Path_Length;
   subtype Path_Buffer is String (Path_Index);

   type Bounded_Path is record
      Data : Path_Buffer := [others => ' '];
      Len  : Path_Length := 0;
   end record;

   subtype Byte_Index is Natural range 0 .. 16_777_215;
   type Byte_Array is array (Natural range <>) of Unsigned_8;

   --  Validated numeric parameter ranges across all 8 active mod features
   subtype Anisotropy_Level is Positive range 1 .. 16;
   subtype Percent_Range    is Natural  range 0 .. 200;
   subtype Small_Percent    is Natural  range 0 .. 100;
   subtype Shadow_Bias_Tenths is Natural range 1 .. 200;     --  0.1 .. 20.0 (x0.001)
   subtype Peak_Nits_Range  is Positive range 200 .. 4000;
   subtype Paper_White_Range is Positive range 80 .. 500;
   subtype Sub_Bass_Freq_Hz is Positive range 30 .. 120;
   subtype Sub_Bass_Gain_Tenth_dB is Natural range 0 .. 120; --  0.0 .. +12.0 dB
   subtype Channel_Override_Count is Natural range 0 .. 8;   --  0=Auto, 2, 6, 8

   --  Validated numeric parameter ranges for Enemy AI enhancements
   subtype AI_Aggression_Range    is Positive range 100 .. 300; --  100 = vanilla
   subtype AI_Speed_Range         is Positive range 100 .. 200; --  100 = vanilla
   subtype AI_Warp_Pressure_Range is Positive range 100 .. 250; --  100 = vanilla
   subtype AI_HP_Scale_Range      is Positive range 50 .. 250;  --  100 = vanilla
   subtype AI_Fatal_Frame_Range   is Positive range 50 .. 150;  --  100 = vanilla
   subtype FPS_Target_Range       is Natural  range 60 .. 240;  --  120+ FPS unlock
   subtype Gyro_Sens_Range        is Natural  range 25 .. 300;  --  100 = default
   subtype Exposure_Scale_Range   is Positive range 50 .. 200;  --  100 = vanilla
   subtype Adapt_Speed_Range      is Positive range 25 .. 200;  --  100 = vanilla
   subtype Telemetry_Interval_Ms  is Positive range 50 .. 5000; --  250 ms default
   subtype Render_Scale_Range     is Positive range 100 .. 200; --  Internal supersampling %
   subtype Reactive_Audio_Range   is Natural  range 0 .. 200;   --  Reactive horror audio intensity %

   type Shadow_Tier_Kind is
     (Shadow_Vanilla,
      Shadow_Enhanced,
      Shadow_Ultra);

   type AB_PostFX_Mode_Kind is
     (AB_All_Modded,
      AB_Vanilla_HDR_Only,
      AB_Clean_No_Grain_Vig_DOF,
      AB_Raw_Minimal_PostFX);

   type HUD_Mode_Kind is
     (HUD_Vanilla,
      HUD_Minimalist,
      HUD_Immersive_Zero);

   type Spirit_Radio_Mode_Kind is
     (Radio_Off,
      Radio_Voices_Wii_Remote,
      Radio_Full_Telephone);

   type Prompt_Pack_Kind is
     (Prompt_Vanilla,
      Prompt_PlayStation,
      Prompt_Custom_DDS);

   type AA_Mode_Kind is
     (AA_Vanilla_FXAA,
      AA_Disable_FXAA,
      AA_SMAA_CAS);

   type Spatial_Mode_Kind is
     (Spatial_Vanilla,
      Spatial_Force_5_1,
      Spatial_Force_7_1,
      Spatial_Binaural);

   type Audio_Rate_Mode_Kind is
     (Audio_Rate_Native_48k,
      Audio_Rate_HiRes_96k);

   type Preset_Kind is
     (Preset_Vanilla,
      Preset_Purist_Enhanced,
      Preset_HDR_Cinema);

   function Make_Bounded_Path (S : String) return Bounded_Path
     with Pre  => S'Length <= Max_Path_Length,
          Post => Make_Bounded_Path'Result.Len = S'Length;

   function To_String (P : Bounded_Path) return String
     with Post => To_String'Result'Length = P.Len;

   function Align_Up_16_Bytes (V : Natural) return Natural
     with Global => null,
          Pre    => V <= Natural'Last - 15,
          Post   => Align_Up_16_Bytes'Result >= V
                    and then Align_Up_16_Bytes'Result mod 16 = 0;

   function Read_U16_LE (Buf : Byte_Array; Offset : Natural) return Unsigned_16
     with Global => null,
          Pre    => Buf'First <= Offset
                    and then Offset <= Buf'Last
                    and then Buf'Last - Offset >= 1;

   function Read_I16_LE (Buf : Byte_Array; Offset : Natural) return Integer_16
     with Global => null,
          Pre    => Buf'First <= Offset
                    and then Offset <= Buf'Last
                    and then Buf'Last - Offset >= 1;

   function Read_U32_LE (Buf : Byte_Array; Offset : Natural) return Unsigned_32
     with Global => null,
          Pre    => Buf'First <= Offset
                    and then Offset <= Buf'Last
                    and then Buf'Last - Offset >= 3;

   procedure Write_U16_LE
     (Buf    : in out Byte_Array;
      Offset : Natural;
      Value  : Unsigned_16)
     with Global  => null,
          Depends => (Buf =>+ (Offset, Value)),
          Pre     => Buf'First <= Offset
                     and then Offset <= Buf'Last
                     and then Buf'Last - Offset >= 1;

   procedure Write_U32_LE
     (Buf    : in out Byte_Array;
      Offset : Natural;
      Value  : Unsigned_32)
     with Global  => null,
          Depends => (Buf =>+ (Offset, Value)),
          Pre     => Buf'First <= Offset
                     and then Offset <= Buf'Last
                     and then Buf'Last - Offset >= 3;

end Lunar_Types;
