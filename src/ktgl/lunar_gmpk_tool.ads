pragma SPARK_Mode (Off);

with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Lunar_Backup;          use Lunar_Backup;
with Lunar_Config;          use Lunar_Config;

package Lunar_GMPK_Tool is

   type Submesh_Desc is record
      G1M_Entry    : Natural := 0;
      Sub_Index    : Natural := 0;
      Part_Name    : Unbounded_String;
      Tri_Count    : Natural := 0;
      Material_Idx : Natural := 0;
      Key          : Unbounded_String; --  "entry:sub"
   end record;

   package Submesh_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive, Element_Type => Submesh_Desc);

   --  Returns sorted relative paths under binary\character\ (e.g., "H_RUK_A\H_RUK_A.gmpk")
   function List_Character_GMPKs (Game_Dir : String) return String_Vectors.Vector;

   --  Extracts the short model ID from a relative path (e.g., "H_RUK_A")
   function Model_ID_From_Rel (Rel_Path : String) return String;

   --  Inspects every G1MG sub-mesh draw entry inside a .gmpk file
   function Inspect_GMPK_Submeshes (GMPK_Path : String) return Submesh_Vectors.Vector;

   --  Returns number of textures in the embedded G1T container
   function Count_GMPK_Textures (GMPK_Path : String) return Natural;

   --  Extracts all embedded G1T textures inside GMPK_Path to tex_000.dds, tex_001.dds, ...
   procedure Extract_GMPK_Textures
     (GMPK_Path : String;
      Out_Dir   : String;
      Extracted : out Natural);

   --  Loads/saves hidden sub-mesh keys ("entry:sub") for Model_ID in lunar_mods\mesh_rules.ini
   function Load_Hidden_Submeshes
     (Rules_Path : String;
      Model_ID   : String) return String_Vectors.Vector;

   procedure Save_Hidden_Submeshes
     (Rules_Path  : String;
      Model_ID    : String;
      Hidden_Keys : String_Vectors.Vector);

   --  Builds a VFS override .gmpk with sub-mesh hiding and full G1T repacking
   --  (supporting both 1:1 retextures and higher-resolution upscaled BC1/BC3/BC7/RGBA8 DDS).
   procedure Build_Patched_GMPK
     (Src_GMPK          : String;
      Dst_GMPK          : String;
      Hidden_Keys       : String_Vectors.Vector;
      Custom_Tex_Dir    : String;
      Hidden_Applied    : out Natural;
      Textures_Replaced : out Natural);

   --  Syncs all models that have entries in lunar_mods\mesh_rules.ini or
   --  custom_textures\<model_id>\ into VFS_Root\binary\character\...
   procedure Sync_All_GMPK_Overrides
     (Game_Dir        : String;
      VFS_Root        : String;
      Cfg             : Mod_Config;
      Models_Patched  : out Natural;
      Submeshes_Hid   : out Natural;
      Textures_Packed : out Natural);

end Lunar_GMPK_Tool;
