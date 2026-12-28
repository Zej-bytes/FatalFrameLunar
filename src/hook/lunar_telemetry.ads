pragma SPARK_Mode (Off);

with Interfaces;           use Interfaces;
with Lunar_Types;          use Lunar_Types;
with Lunar_Config;         use Lunar_Config;
with Lunar_Telemetry_Core; use Lunar_Telemetry_Core;

package Lunar_Telemetry is

   procedure Initialize_Telemetry;
   procedure Sync_Telemetry_Dir;
   procedure Shutdown_Telemetry;

   --  Live A/B dev state queries (F8 master bypass, F10 Post-FX mode cycle)
   function Is_AB_Bypass_Active return Boolean;
   function Current_AB_PostFX_Mode return AB_PostFX_Mode_Kind;

   --  Foreground-gated rising-edge hotkey polling (F8/F9/F10/F11)
   procedure Poll_Dev_Hotkeys (Cfg : Mod_Config);

   --  Updated by Graphics::HDRObject::slot[2] hook each active render frame
   procedure Update_Live_HDR_Telemetry (Sample : HDR_Telemetry_Sample);

   --  Called once per IDXGISwapChain::Present to log frametimes.csv rows
   procedure Record_Present_Frame
     (Cfg         : Mod_Config;
      Dt_Ms_Milli : Natural;
      FPS_Tenth   : Natural;
      HDR_Active  : Boolean);

   --  Called by ID3D11Device::CreateTexture2D hook for shadow/depth/RT telemetry
   procedure Record_Texture_Allocation
     (Cfg          : Mod_Config;
      Width        : Unsigned_32;
      Height       : Unsigned_32;
      Format       : Unsigned_32;
      Bind_Flags   : Unsigned_32;
      Mip_Levels   : Unsigned_32;
      Sample_Count : Unsigned_32);

   --  Records fingerprinted runtime patch or vtable hook status to JSONL & log
   procedure Record_Patch_Status
     (Subsystem   : String;
      Target_Name : String;
      RVA         : Unsigned_32;
      Status      : String;
      Detail      : String);

end Lunar_Telemetry;
