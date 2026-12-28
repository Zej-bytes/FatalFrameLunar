pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_HDR_Core is

   subtype Shadow_Dim_Range is Positive range 512 .. 8192;

   --  Retail 1/30.0f IEEE-754 constant written to HDRObject+0x11C (fAdaptationFrameTime)
   Retail_Adapt_Dt_30FPS_Bits : constant Unsigned_32 := 16#3D08_8889#;

   --  Verified shadow map allocation dimensions across all 3 quality tiers
   --  (strictly bounded <= 8192 for D3D11 and uint16 engine texture headers).
   type Shadow_Tier_Dims is record
      Cascade_W_Low     : Shadow_Dim_Range;
      Cascade_W_High    : Shadow_Dim_Range;
      Cascade_H_Low0    : Shadow_Dim_Range;
      Cascade_H_Low1    : Shadow_Dim_Range;
      Cascade_H_High0   : Shadow_Dim_Range;
      Cascade_H_High1   : Shadow_Dim_Range;
      Primary_Spot_Low  : Shadow_Dim_Range;
      Primary_Spot_High : Shadow_Dim_Range;
      Secondary_Spot    : Shadow_Dim_Range;
      High_Spot         : Shadow_Dim_Range;
   end record;

   function Get_Shadow_Tier_Dims (Tier : Shadow_Tier_Kind) return Shadow_Tier_Dims
     with Global => null;

   function Shadow_Tier_Name (Tier : Shadow_Tier_Kind) return String
     with Global => null;

   function AB_Mode_Name (Mode : AB_PostFX_Mode_Kind) return String
     with Global => null;

   function Next_AB_PostFX_Mode (Cur : AB_PostFX_Mode_Kind) return AB_PostFX_Mode_Kind
     with Global => null;

   --  Exact IEEE-754 single-precision bit pattern for HDRObject fAdaptationFrameTime:
   --  When Fix_Adapt is active, scales 1/FPS (60 Hz when locked, Target_FPS when unlocked);
   --  otherwise preserves retail 1/30s (0x3D08_8889).
   function Compute_Adaptation_Dt_Bits
     (Enable_FPS_Unlock : Boolean;
      Target_FPS        : FPS_Target_Range;
      Fix_Adapt         : Boolean) return Unsigned_32
     with Global => null;

   --  Classifies D3D11 CreateTexture2D allocations relevant to shadow/depth/RT telemetry.
   function Classify_Texture_Alloc
     (Width      : Unsigned_32;
      Height     : Unsigned_32;
      Format     : Unsigned_32;
      Bind_Flags : Unsigned_32) return String
     with Global => null;

   function Should_Log_Texture_Alloc
     (Width      : Unsigned_32;
      Height     : Unsigned_32;
      Format     : Unsigned_32;
      Bind_Flags : Unsigned_32) return Boolean
     with Global => null;

   function DXGI_Format_Name (Fmt : Unsigned_32) return String
     with Global => null;

   --  Internal 3D supersampling resolution bounds (16-pixel tile-aligned, <= 8K)
   subtype Render_Width_Range  is Positive range 640 .. 7680;
   subtype Render_Height_Range is Positive range 360 .. 4320;

   type Scaled_Resolution is record
      Width  : Render_Width_Range  := 1920;
      Height : Render_Height_Range := 1080;
   end record;

   --  Computes 16-pixel aligned internal render target dimensions from the native
   --  swapchain resolution and Render_Scale_Pct (100 = exact native passthrough).
   function Compute_Supersampled_Res
     (Base_W    : Positive;
      Base_H    : Positive;
      Scale_Pct : Render_Scale_Range) return Scaled_Resolution
     with Global => null,
          Pre    => Base_W <= 7680 and then Base_H <= 4320,
          Post   => (if Scale_Pct = 100
                       and then Base_W in Render_Width_Range
                       and then Base_H in Render_Height_Range
                     then Compute_Supersampled_Res'Result.Width = Base_W
                          and then Compute_Supersampled_Res'Result.Height = Base_H);

end Lunar_HDR_Core;
