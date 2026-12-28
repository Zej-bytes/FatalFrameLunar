pragma SPARK_Mode (Off);

with Lunar_Win32_FFI; use Lunar_Win32_FFI;

package Lunar_Stbin_VFS is

   --  Installs lightweight IAT hooks on GetFileSizeEx, SetFilePointerEx, ReadFile,
   --  and CloseHandle to serve virtual-appended KOVS Ogg Vorbis audio tracks past
   --  the retail EOF of SOUND_DDX.ktsl2stbin and SOUND_STREAM.ktsl2stbin (0 MB copy).
   procedure Install_Stbin_VFS_Hooks;

   --  Called by CreateFileA/CreateFileW VFS hook after opening a retail .ktsl2stbin.
   --  If a matching .stmap manifest exists under lunar_mods\vfs\binary\sound\,
   --  registers Handle for virtual-append stream serving.
   procedure Maybe_Register_Stbin_Handle
     (Orig_Path : String;
      HFile     : Win_Handle);

end Lunar_Stbin_VFS;
