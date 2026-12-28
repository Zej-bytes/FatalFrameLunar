pragma SPARK_Mode (Off);

with Lunar_Config; use Lunar_Config;

package Lunar_Render_Hook is

   --  Installs fingerprinted runtime hooks & patches for:
   --    #19 Graphics::HDRObject::slot[2] live Post-FX / HDR master hook,
   --        high-FPS fAdaptationFrameTime fix, and native FXAA gate.
   --    #20 Shadow map cascade & spot/character resolution unlocker.
   procedure Install_Render_Hooks;

   --  Synchronizes hot-reloadable HDR adaptation dt, native FXAA byte, and
   --  shadow tier tables when INI settings or F8 A/B bypass state changes.
   procedure Sync_Render_Hot_Config (Cfg : Mod_Config);

end Lunar_Render_Hook;
