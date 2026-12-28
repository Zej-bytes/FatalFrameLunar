pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_Config is

   Max_Config_Text : constant := 8192;
   subtype Config_Text_Length is Natural range 0 .. Max_Config_Text;
   subtype Config_Text_Buffer is String (1 .. Max_Config_Text);

   type Mod_Config is record
      --  Global / Hybrid control (Option C)
      Enable_VFS                : Boolean := True;
      Yield_To_External_Overlay : Boolean := False;
      Log_Shader_Hashes         : Boolean := False;

      --  #2 Shadow Bias, Lighting & Bloom Tweaks (VFS XML)
      Enable_Lighting_Tweaks    : Boolean := True;
      Shadow_Bias_Scale_Pct     : Percent_Range := 75;   --  100 = vanilla
      Face_Bloom_Scale_Pct      : Percent_Range := 50;   --  100 = vanilla
      Local_Light_Scale_Pct     : Percent_Range := 100;  --  100 = vanilla

      --  #3 Skip Intro / Logo Cutscenes & Start/Load Menu Flash Removal
      Enable_Skip_Intro         : Boolean := True;
      Disable_Menu_Flashes      : Boolean := False;

      --  #4 Button Prompt Overrides (KSLT)
      Enable_Button_Prompts     : Boolean := False;
      Prompt_Pack               : Prompt_Pack_Kind := Prompt_PlayStation;

      --  #5 Native 16-Bit scRGB HDR Remastering
      Enable_scRGB_HDR          : Boolean := False;
      HDR_Peak_Nits             : Peak_Nits_Range := 800;
      HDR_Paper_White_Nits      : Paper_White_Range := 203;

      --  #6 Replace FXAA + Force 16x Anisotropic Filtering
      Enable_Aniso_Override     : Boolean := True;
      Aniso_Level               : Anisotropy_Level := 16;
      AA_Mode                   : AA_Mode_Kind := AA_SMAA_CAS;
      CAS_Sharpening_Pct        : Small_Percent := 45;
      FXAA_Shader_Hash          : Unsigned_64 := 0; --  0 = auto/heuristic

      --  #7 Depth-Aware AO / Lighting & Black-Floor Calibration
      Enable_Depth_AO           : Boolean := True;
      AO_Strength_Pct           : Small_Percent := 55;
      Enable_Black_Floor_Cal    : Boolean := True;
      Black_Floor_Lift_Pct      : Small_Percent := 15; --  crushes raised haze
      Contrast_Pct              : Percent_Range := 105;

      --  #8 True 3D Binaural / HRTF Spatialization (XAudio2)
      Spatial_Mode              : Spatial_Mode_Kind := Spatial_Force_7_1;
      Binaural_Crossfeed_Pct    : Small_Percent := 35;

      --  #9 Room Acoustics / Reverb & Sub-Bass Presence (XAudio2)
      Enable_Reverb_Tuning      : Boolean := True;
      Reverb_Wet_Scale_Pct      : Percent_Range := 130;
      Reverb_Decay_Scale_Pct    : Percent_Range := 125;
      Enable_Sub_Bass_Boost     : Boolean := True;
      Sub_Bass_Freq             : Sub_Bass_Freq_Hz := 65;
      Sub_Bass_Gain_Tenths      : Sub_Bass_Gain_Tenth_dB := 45; --  +4.5 dB

      --  #23 Reactive Horror Audio (Room-Adaptive Reverb + Ghost Proximity / Blossoming)
      Enable_Reactive_Audio     : Boolean := True;
      Enable_Room_Acoustics     : Boolean := True;
      Enable_Ghost_Audio_Scale  : Boolean := True;
      Reactive_Audio_Pct        : Reactive_Audio_Range := 100;

      --  #24 Mastering Sample Rate (48/96 kHz) & Hi-Fi Clarity Harmonic Exciter
      Audio_Rate_Mode           : Audio_Rate_Mode_Kind := Audio_Rate_Native_48k;
      Enable_Audio_Exciter      : Boolean := True;
      Audio_Exciter_Pct         : Small_Percent := 35;

      --  #10 Enemy AI Enhancements (Combat Ghost FSM & Param Tuning)
      Enable_AI_Enhancement      : Boolean := False;
      AI_Aggression_Pct          : AI_Aggression_Range := 165;
      AI_Speed_Pct               : AI_Speed_Range := 125;
      AI_Warp_Pressure_Pct       : AI_Warp_Pressure_Range := 150;
      AI_HP_Scale_Pct            : AI_HP_Scale_Range := 100;
      AI_Fatal_Frame_Pct         : AI_Fatal_Frame_Range := 100;
      Enable_AI_Multi_Ghost      : Boolean := True;
      Enable_AI_Relentless_Evade : Boolean := True;

      --  #11-#13 Extras & Tools (Costume Unlock, GMPK Mesh/Texture & Audio Swaps)
      Enable_Costume_Unlock      : Boolean := False;
      Enable_Mesh_Overrides      : Boolean := True;
      Enable_Audio_Swaps         : Boolean := True;

      --  #14 120+ FPS Unlock & Cloth Physics Stabilization
      Enable_FPS_Unlock          : Boolean := False;
      Target_FPS                 : FPS_Target_Range := 120;
      Enable_Cloth_Stabilize     : Boolean := True;

      --  #15 Hidden Console Gyro Aiming Unlock (DualSense / DS4 / Switch Pro HID)
      Enable_Gyro_Aiming         : Boolean := False;
      Gyro_Sensitivity_Pct       : Gyro_Sens_Range := 100;
      Gyro_Invert_Y              : Boolean := False;
      Gyro_Require_Aim           : Boolean := True;

      --  #16 Immersive / Minimalist Horror HUD
      HUD_Mode                   : HUD_Mode_Kind := HUD_Vanilla;

      --  #17 Wii-Style "Spirit Radio / Telephone" Audio Filter
      Spirit_Radio_Mode          : Spirit_Radio_Mode_Kind := Radio_Off;

      --  #18 Unlock Nightmare Mode (Memory-Only, SAVEDATA untouched)
      Enable_Nightmare_Unlock    : Boolean := False;

      --  #19 Live HDR & Post-FX Master Hook + High-FPS Eye Adaptation Fix
      Enable_HDR_PostFX_Hook     : Boolean := True;
      Fix_HDR_Adaptation_FPS     : Boolean := True;
      Native_FXAA_Off            : Boolean := True;
      Disable_Film_Grain         : Boolean := False;
      Disable_Vignette           : Boolean := False;
      Disable_DOF                : Boolean := False;
      Disable_Frameskip_FX       : Boolean := True;
      HDR_Exposure_Scale_Pct     : Exposure_Scale_Range := 100;
      HDR_Bloom_Scale_Pct        : Percent_Range := 100;
      HDR_Darkness_Scale_Pct     : Percent_Range := 100;
      HDR_Adapt_Speed_Pct        : Adapt_Speed_Range := 100;

      --  #20 Shadow Map & Spot/Character Shadow Resolution Unlocker + Internal Supersampling
      Shadow_Quality_Tier        : Shadow_Tier_Kind := Shadow_Enhanced;
      Log_Shadow_Allocs          : Boolean := True;
      Render_Scale_Pct           : Render_Scale_Range := 100;

      --  #21-#22 AI / Colab Structured Telemetry & Live A/B Dev Tools
      Enable_Telemetry           : Boolean := True;
      Telemetry_Dir              : Bounded_Path :=
        (Data => [others => ' '], Len => 0);
      Telemetry_Sample_Ms        : Telemetry_Interval_Ms := 250;
      Enable_Dev_Hotkeys         : Boolean := True;
   end record;

   function Make_Preset (Kind : Preset_Kind) return Mod_Config
     with Global => null;

   --  Returns True when native DXGI HDR + Depth AO/Black-Floor passes should
   --  run inside dinput8.dll (false when Hybrid Yield toggle is active).
   function Should_Run_Native_PostFX (Cfg : Mod_Config) return Boolean is
     (not Cfg.Yield_To_External_Overlay
      and then (Cfg.Enable_scRGB_HDR
                or else Cfg.Enable_Depth_AO
                or else Cfg.Enable_Black_Floor_Cal))
     with Global => null;

   function Should_Run_Native_HDR (Cfg : Mod_Config) return Boolean is
     (not Cfg.Yield_To_External_Overlay and then Cfg.Enable_scRGB_HDR)
     with Global => null;

   --  Parse a single "Key=Value" line (trimmed, ignoring comments & sections).
   procedure Apply_INI_Line
     (Cfg     : in out Mod_Config;
      Line    : String;
      Applied : out Boolean)
     with Global  => null,
          Depends => (Cfg =>+ Line, Applied => Line),
          Always_Terminates,
          Pre     => Line'Length <= Max_Line_Length
                     and then Line'Last < Positive'Last;

   --  Serialize full Mod_Config into a deterministic INI buffer.
   procedure Serialize_INI
     (Cfg    : Mod_Config;
      Buffer : out Config_Text_Buffer;
      Length : out Config_Text_Length)
     with Global  => null,
          Depends => ((Buffer, Length) => Cfg),
          Always_Terminates;

end Lunar_Config;
