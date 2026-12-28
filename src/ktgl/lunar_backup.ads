pragma SPARK_Mode (Off);

with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package Lunar_Backup is

   package String_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive, Element_Type => String);

   --  Resolve the user's Fatal Frame MOL SAVEDATA directory via SHGetFolderPathW
   --  (works with redirected Documents folders on any Windows installation).
   function Get_SaveData_Dir return String;

   --  Create a new timestamped backup slot under <Game_Dir>\lunar_mods\backups\<ts>_<tag>\
   --  capturing lunar_mods.ini, original retail files touched by VFS, and SAVEDATA.
   procedure Create_Backup
     (Game_Dir     : String;
      Tag          : String;
      Backup_Name  : out Unbounded_String;
      Files_Copied : out Natural);

   --  List all backup slot names (sorted newest-first).
   function List_Backups (Game_Dir : String) return String_Vectors.Vector;

   --  Restore lunar_mods.ini (and optionally SAVEDATA) from a named backup slot.
   --  Automatically snapshots current state into a "pre_restore" backup first.
   procedure Restore_Backup
     (Game_Dir       : String;
      Backup_Name    : String;
      Restore_Saves  : Boolean;
      Restored_Files : out Natural);

   --  Delete a named backup slot cleanly.
   function Delete_Backup (Game_Dir : String; Backup_Name : String) return Boolean;

end Lunar_Backup;
