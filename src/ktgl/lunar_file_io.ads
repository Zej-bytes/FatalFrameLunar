pragma SPARK_Mode (Off);

with Lunar_Types;  use Lunar_Types;
with Lunar_Config; use Lunar_Config;

package Lunar_File_IO is

   type Byte_Array_Access is access all Byte_Array;

   procedure Free_Bytes (Ptr : in out Byte_Array_Access);

   function Load_Config (Path : String) return Mod_Config;
   procedure Save_Config (Path : String; Cfg : Mod_Config);

   function Read_All_Bytes (Path : String) return Byte_Array_Access;
   procedure Write_All_Bytes (Path : String; Data : Byte_Array);

   function Read_Text_File (Path : String) return String;
   procedure Write_Text_File (Path : String; Content : String);

   procedure Ensure_Directory (Dir_Path : String);
   procedure Ensure_Parent_Directory (File_Path : String);

   procedure Delete_If_Exists (Path : String);
   function Copy_File_Overwrite (Src, Dst : String) return Boolean;

end Lunar_File_IO;
