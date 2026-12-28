pragma SPARK_Mode (Off);

package Lunar_XAudio_Hook is

   --  Installs IAT hooks on XAudio2_8.dll!ord#1 (XAudio2Create).
   --  Provides:
   --    #8 True 3D Binaural / HRTF Spatialization (5.1/7.1 surround + crossfeed XAPO)
   --    #9 Room Acoustics / Reverb scaling + Low-Shelf Sub-Bass & Soft Limiter XAPO
   --    #17 Wii-Style Spirit Radio filter + #23 Reactive Horror Audio escalation
   procedure Install_XAudio_Hooks;

   --  Called from the main game thread (RoomManager::Update) to dynamically update
   --  cached XAudio2FX Reverb when room acoustic class or ghost dread tension shifts.
   procedure Sync_Reactive_Reverb;

end Lunar_XAudio_Hook;
