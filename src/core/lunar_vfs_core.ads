pragma SPARK_Mode (On);

with Lunar_Types; use Lunar_Types;

package Lunar_VFS_Core is

   --  Extracts a normalized relative path beginning at "binary\" (with
   --  backslashes and no ".." traversal) from any game asset open path
   --  such as ".\binary\boot\master.lad", "binary/layout/btn_texture/btn_tex.kslt",
   --  or "C:\...\FATAL FRAME MOL\binary\effect\face_bloom_effect_data.fbe".
   procedure Extract_Binary_Relative
     (Input_Path : String;
      Rel_Path   : out Bounded_Path;
      Matched    : out Boolean)
     with Global  => null,
          Depends => ((Rel_Path, Matched) => Input_Path),
          Pre     => Input_Path'Length <= Max_Path_Length,
          Post    => (if Matched then Rel_Path.Len >= 7
                      else Rel_Path.Len = 0);

   --  Joins VFS_Root (e.g. "...\lunar_mods\vfs") with a verified Rel_Path
   --  ("binary\...") if the combined length fits in Max_Path_Length.
   procedure Build_Override_Path
     (VFS_Root  : Bounded_Path;
      Rel_Path  : Bounded_Path;
      Full_Path : out Bounded_Path;
      Ok        : out Boolean)
     with Global  => null,
          Depends => ((Full_Path, Ok) => (VFS_Root, Rel_Path)),
          Pre     => Rel_Path.Len >= 7,
          Post    => (if Ok then Full_Path.Len > Rel_Path.Len
                      else Full_Path.Len = 0);

end Lunar_VFS_Core;
