pragma SPARK_Mode (Off);

package Lunar_Gyro_Hook is

   --  Starts background HID IMU polling for DualSense, DualShock 4, and
   --  Nintendo Switch Pro controllers when Enable_Gyro_Aiming is enabled.
   procedure Install_Gyro_Hook;

   --  Cleanly signals the background gyro thread to stop on DLL detach.
   procedure Shutdown_Gyro_Hook;

end Lunar_Gyro_Hook;
