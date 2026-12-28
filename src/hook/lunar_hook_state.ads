pragma SPARK_Mode (Off);

with Interfaces;   use Interfaces;
with Lunar_Types;  use Lunar_Types;
with Lunar_Config; use Lunar_Config;

package Lunar_Hook_State is

   --  Live gameplay acoustic & combat-ghost tension snapshot shared lock-free
   --  between RoomManager/AI game threads and XAudio2 Reactive Horror Audio.
   type Live_Horror_Audio_Context is record
      Room_ID         : Unsigned_32 := 0;
      Nearest_Dist_Cm : Natural     := 9999;
      Any_Blossoming  : Boolean     := False;
      Ghost_Active    : Boolean     := False;
   end record;

   procedure Initialize_Runtime_State;

   --  Returns a snapshot of the active Mod_Config (refreshed periodically on disk changes).
   function Current_Config return Mod_Config;
   procedure Maybe_Reload_Config;
   procedure Force_Reload_Config;

   function Get_Game_Dir return Bounded_Path;
   function Get_VFS_Root return Bounded_Path;
   function Get_Log_Dir return Bounded_Path;

   procedure Update_Live_Room_ID (Room_ID : Unsigned_32);
   procedure Report_Live_Ghost_Proximity
     (Dist_Cm    : Natural;
      Blossoming : Boolean);
   function Read_Live_Horror_Audio_Context return Live_Horror_Audio_Context;

   procedure Log_Line (Msg : String);

   --  Installs the non-destructive KERNEL32!CreateFileA VFS IAT hook.
   procedure Install_VFS_Hook;

end Lunar_Hook_State;
