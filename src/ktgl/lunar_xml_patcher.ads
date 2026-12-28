pragma SPARK_Mode (Off);

with Lunar_Config; use Lunar_Config;

package Lunar_XML_Patcher is

   --  Generate or remove VFS XML overrides for #2 (Shadow Bias, Lighting, Bloom):
   --    binary\boot\master.lad
   --    binary\boot\local_light.xml
   --    binary\effect\face_bloom_effect_data.fbe
   --    binary\effect\effect_light_data.eld
   procedure Sync_Lighting_Overrides
     (Game_Dir      : String;
      VFS_Root      : String;
      Cfg           : Mod_Config;
      Files_Patched : out Natural);

end Lunar_XML_Patcher;
