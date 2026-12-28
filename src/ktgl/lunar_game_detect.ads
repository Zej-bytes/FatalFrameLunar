pragma SPARK_Mode (Off);

package Lunar_Game_Detect is

   --  Returns the directory containing the currently running executable.
   function Get_Executable_Dir return String;

   --  Returns True if Dir contains FATAL_FRAME_MOL.exe.
   function Is_Valid_Game_Dir (Dir : String) return Boolean;

   --  Automatically locates the Steam installation of Fatal Frame: Mask of the
   --  Lunar Eclipse by checking:
   --    1) Current & executable directories
   --    2) Steam Registry Uninstall key (AppID 2130460)
   --    3) Steam Registry path + steamapps\libraryfolders.vdf across all drives
   --    4) Common Steam library folders across all mounted drives
   --  Returns "" if not found.
   function Auto_Detect_Game_Dir return String;

end Lunar_Game_Detect;
