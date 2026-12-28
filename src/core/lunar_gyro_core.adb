pragma SPARK_Mode (On);

package body Lunar_Gyro_Core is

   Cal_Samples : constant := 64;
   Deadzone    : constant Integer_64 := 18;
   Sub_Scale   : constant Integer_64 := 10_000;

   procedure Reset_Filter (St : out Gyro_Filter_State) is
   begin
      St := (Cal_Count => 0, Bias_X => 0, Bias_Y => 0, Acc_X => 0, Acc_Y => 0);
   end Reset_Filter;

   procedure Parse_HID_IMU_Report
     (Kind   : Controller_IMU_Kind;
      Report : Byte_Array;
      Sample : out Raw_IMU_Sample)
   is
      RID : Unsigned_8;
   begin
      Sample := (Pitch_Rate => 0, Yaw_Rate => 0, Aim_Held => False, Valid => False);
      if Kind = IMU_None or else Report'Length < 26 then
         return;
      end if;

      RID := Report (0);

      case Kind is
         when IMU_DualSense =>
            if RID = 16#01# and then Report'Length >= 24 then
               --  DualSense USB report 0x01:
               --  byte 5 = L2 analog trigger, bytes 16..21 = Gyro X (pitch), Y (yaw), Z (roll)
               Sample.Pitch_Rate := Read_I16_LE (Report, 16);
               Sample.Yaw_Rate   := Read_I16_LE (Report, 18);
               Sample.Aim_Held   := Report (5) >= 64;
               Sample.Valid      := True;
            elsif RID = 16#31# and then Report'Length >= 26 then
               --  DualSense Bluetooth report 0x31 (+1 offset header)
               Sample.Pitch_Rate := Read_I16_LE (Report, 17);
               Sample.Yaw_Rate   := Read_I16_LE (Report, 19);
               Sample.Aim_Held   := Report (6) >= 64;
               Sample.Valid      := True;
            end if;

         when IMU_DualShock4 =>
            if RID = 16#01# and then Report'Length >= 20 then
               --  DS4 USB report 0x01: byte 8 = L2 analog, bytes 13..18 = Gyro X, Y, Z
               Sample.Pitch_Rate := Read_I16_LE (Report, 13);
               Sample.Yaw_Rate   := Read_I16_LE (Report, 15);
               Sample.Aim_Held   := Report (8) >= 64;
               Sample.Valid      := True;
            elsif RID = 16#11# and then Report'Length >= 22 then
               --  DS4 Bluetooth report 0x11 (+2 offset)
               Sample.Pitch_Rate := Read_I16_LE (Report, 15);
               Sample.Yaw_Rate   := Read_I16_LE (Report, 17);
               Sample.Aim_Held   := Report (10) >= 64;
               Sample.Valid      := True;
            end if;

         when IMU_Switch_Pro =>
            if RID = 16#30# and then Report'Length >= 26 then
               --  Switch Pro standard input report 0x30:
               --  byte 5 bit 7 (0x80) = ZL, bytes 19..24 = first IMU sample Gyro X, Y, Z
               Sample.Pitch_Rate := Read_I16_LE (Report, 21);
               Sample.Yaw_Rate   := Read_I16_LE (Report, 23);
               Sample.Aim_Held   := (Report (5) and 16#80#) /= 0;
               Sample.Valid      := True;
            end if;

         when IMU_None =>
            --  Handled by early-return guard above; kept for case exhaustiveness.
            null;
      end case;
   end Parse_HID_IMU_Report;

   function Clamp_Pix (V : Integer_64) return Pixel_Delta_Type is
     (if V < -120 then -120
      elsif V > 120 then 120
      else Pixel_Delta_Type (V));

   procedure Process_Gyro_Sample
     (St         : in out Gyro_Filter_State;
      Sample     : Raw_IMU_Sample;
      Sens_Pct   : Gyro_Sens_Range;
      Invert_Y   : Boolean;
      Delta_X    : out Pixel_Delta_Type;
      Delta_Y    : out Pixel_Delta_Type)
   is
      Raw_X : Integer_64;
      Raw_Y : Integer_64;
      Corr_X, Corr_Y : Integer_64;
      Out_X, Out_Y   : Integer_64;
   begin
      Delta_X := 0;
      Delta_Y := 0;

      if not Sample.Valid then
         return;
      end if;

      --  Note: yaw right is negative in Sony/Nintendo right-handed Y-up coordinates
      Raw_X := -Integer_64 (Sample.Yaw_Rate);
      Raw_Y := -Integer_64 (Sample.Pitch_Rate);

      --  Auto-calibrate stationary gyro zero-bias over first 64 reports (~0.25s)
      if St.Cal_Count < Cal_Samples then
         if abs Raw_X <= 4_000 and then abs Raw_Y <= 4_000 then
            if St.Bias_X >= -1_000_000 and then St.Bias_X <= 1_000_000
              and then St.Bias_Y >= -1_000_000 and then St.Bias_Y <= 1_000_000
            then
               St.Bias_X    := St.Bias_X + Raw_X;
               St.Bias_Y    := St.Bias_Y + Raw_Y;
               St.Cal_Count := St.Cal_Count + 1;
               if St.Cal_Count = Cal_Samples then
                  St.Bias_X := St.Bias_X / Cal_Samples;
                  St.Bias_Y := St.Bias_Y / Cal_Samples;
               end if;
            end if;
         end if;
         return;
      end if;

      declare
         BX : constant Integer_64 :=
           (if St.Bias_X < -4_000 then -4_000
            elsif St.Bias_X > 4_000 then 4_000
            else St.Bias_X);
         BY : constant Integer_64 :=
           (if St.Bias_Y < -4_000 then -4_000
            elsif St.Bias_Y > 4_000 then 4_000
            else St.Bias_Y);
      begin
         Corr_X := Raw_X - BX;
         Corr_Y := Raw_Y - BY;
      end;

      if abs Corr_X < Deadzone then
         Corr_X := 0;
      end if;
      if abs Corr_Y < Deadzone then
         Corr_Y := 0;
      end if;

      if Invert_Y then
         Corr_Y := -Corr_Y;
      end if;

      --  Clamp accumulator inputs safely before scaling
      if St.Acc_X < -100_000_000 or else St.Acc_X > 100_000_000 then
         St.Acc_X := 0;
      end if;
      if St.Acc_Y < -100_000_000 or else St.Acc_Y > 100_000_000 then
         St.Acc_Y := 0;
      end if;

      --  Scale raw IMU counts (approx 16.4 LSB/deg/s) -> smooth mouse pixels
      St.Acc_X := St.Acc_X + Corr_X * Integer_64 (Sens_Pct) * 2;
      St.Acc_Y := St.Acc_Y + Corr_Y * Integer_64 (Sens_Pct) * 2;

      Out_X := St.Acc_X / Sub_Scale;
      Out_Y := St.Acc_Y / Sub_Scale;

      St.Acc_X := St.Acc_X - Out_X * Sub_Scale;
      St.Acc_Y := St.Acc_Y - Out_Y * Sub_Scale;

      Delta_X := Clamp_Pix (Out_X);
      Delta_Y := Clamp_Pix (Out_Y);
   end Process_Gyro_Sample;

end Lunar_Gyro_Core;
