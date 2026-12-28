pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_Gyro_Core is

   subtype Pixel_Delta_Type is Integer_32 range -120 .. 120;

   type Controller_IMU_Kind is
     (IMU_None,
      IMU_DualSense,
      IMU_DualShock4,
      IMU_Switch_Pro);

   type Raw_IMU_Sample is record
      Pitch_Rate : Integer_16 := 0; --  + = tilt up
      Yaw_Rate   : Integer_16 := 0; --  + = turn right
      Aim_Held   : Boolean    := False; --  L2 / ZL held
      Valid      : Boolean    := False;
   end record;

   type Gyro_Filter_State is record
      Cal_Count : Natural    := 0;
      Bias_X    : Integer_64 := 0;
      Bias_Y    : Integer_64 := 0;
      Acc_X     : Integer_64 := 0; --  Sub-pixel accumulator (scale 10_000)
      Acc_Y     : Integer_64 := 0;
   end record;

   procedure Reset_Filter (St : out Gyro_Filter_State)
     with Global  => null,
          Depends => (St => null);

   --  Parses a raw Windows HID input report for DualSense (USB 0x01 / BT 0x31),
   --  DualShock 4 (USB 0x01 / BT 0x11), or Switch Pro (0x30).
   procedure Parse_HID_IMU_Report
     (Kind   : Controller_IMU_Kind;
      Report : Byte_Array;
      Sample : out Raw_IMU_Sample)
     with Global  => null,
          Depends => (Sample => (Kind, Report)),
          Pre     => Report'First = 0 and then Report'Length <= 512;

   --  Applies stationary bias calibration, deadzone, sensitivity, and sub-pixel
   --  accumulation to produce clean bounded mouse-aim pixel deltas.
   procedure Process_Gyro_Sample
     (St         : in out Gyro_Filter_State;
      Sample     : Raw_IMU_Sample;
      Sens_Pct   : Gyro_Sens_Range;
      Invert_Y   : Boolean;
      Delta_X    : out Pixel_Delta_Type;
      Delta_Y    : out Pixel_Delta_Type)
     with Global  => null,
          Depends => (St      =>+ (Sample, Sens_Pct, Invert_Y),
                      Delta_X => (St, Sample, Sens_Pct),
                      Delta_Y => (St, Sample, Sens_Pct, Invert_Y));

end Lunar_Gyro_Core;
