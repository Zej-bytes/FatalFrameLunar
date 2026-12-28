pragma SPARK_Mode (Off);

with Lunar_Config; use Lunar_Config;

package Lunar_KSLT_Tool is

   --  Extract every texture entry inside a TLSK4100 .kslt file to standard DXT5 .dds files.
   procedure Extract_KSLT_To_DDS
     (KSLT_Path : String;
      Out_Dir   : String;
      Extracted : out Natural);

   --  Synthesize PlayStation DualSense/DualShock BC3 button glyphs into btn_tex.kslt.
   procedure Build_PlayStation_Prompts
     (Src_KSLT : String;
      Dst_KSLT : String;
      Replaced : out Natural);

   --  Inject custom user <entry_name>.dds (DXT5) textures into btn_tex.kslt.
   procedure Build_Custom_DDS_Prompts
     (Src_KSLT       : String;
      Custom_DDS_Dir : String;
      Dst_KSLT       : String;
      Replaced       : out Natural);

   --  Sync #2 (Lighting XML), #3 (Skip Intro), #4 (Button Prompts),
   --  #12 (.gmpk sub-mesh & G1T textures), #13 (Custom BGM/Voice/SFX audio),
   --  and #16 (Immersive / Minimalist Horror HUD) into VFS_Root.
   procedure Sync_All_VFS_Packs
     (Game_Dir       : String;
      VFS_Root       : String;
      Custom_DDS_Dir : String;
      Cfg            : Mod_Config;
      XML_Count      : out Natural;
      Intro_Count    : out Natural;
      Prompt_Count   : out Natural;
      HUD_Count      : out Natural;
      GMPK_Models    : out Natural;
      GMPK_Submeshes : out Natural;
      GMPK_Textures  : out Natural;
      Audio_Banks    : out Natural;
      Audio_Tracks   : out Natural);

end Lunar_KSLT_Tool;
