pragma SPARK_Mode (On);

with Lunar_FPS_Core; use Lunar_FPS_Core;

package body Lunar_HDR_Core is

   D3D11_BIND_RENDER_TARGET : constant Unsigned_32 := 16#20#;
   D3D11_BIND_DEPTH_STENCIL : constant Unsigned_32 := 16#40#;

   function Get_Shadow_Tier_Dims (Tier : Shadow_Tier_Kind) return Shadow_Tier_Dims is
   begin
      case Tier is
         when Shadow_Vanilla =>
            return (Cascade_W_Low     => 2048,
                    Cascade_W_High    => 6144,
                    Cascade_H_Low0    => 2048,
                    Cascade_H_Low1    => 4096,
                    Cascade_H_High0   => 6144,
                    Cascade_H_High1   => 8192,
                    Primary_Spot_Low  => 512,
                    Primary_Spot_High => 1536,
                    Secondary_Spot    => 1536,
                    High_Spot         => 2560);

         when Shadow_Enhanced =>
            return (Cascade_W_Low     => 4096,
                    Cascade_W_High    => 6144,
                    Cascade_H_Low0    => 4096,
                    Cascade_H_Low1    => 4096,
                    Cascade_H_High0   => 6144,
                    Cascade_H_High1   => 8192,
                    Primary_Spot_Low  => 2048,
                    Primary_Spot_High => 2048,
                    Secondary_Spot    => 2048,
                    High_Spot         => 3072);

         when Shadow_Ultra =>
            return (Cascade_W_Low     => 4096,
                    Cascade_W_High    => 8192,
                    Cascade_H_Low0    => 4096,
                    Cascade_H_Low1    => 8192,
                    Cascade_H_High0   => 8192,
                    Cascade_H_High1   => 8192,
                    Primary_Spot_Low  => 2048,
                    Primary_Spot_High => 4096,
                    Secondary_Spot    => 3072,
                    High_Spot         => 4096);
      end case;
   end Get_Shadow_Tier_Dims;

   function Shadow_Tier_Name (Tier : Shadow_Tier_Kind) return String is
   begin
      case Tier is
         when Shadow_Vanilla  => return "Vanilla";
         when Shadow_Enhanced => return "Enhanced";
         when Shadow_Ultra    => return "Ultra";
      end case;
   end Shadow_Tier_Name;

   function AB_Mode_Name (Mode : AB_PostFX_Mode_Kind) return String is
   begin
      case Mode is
         when AB_All_Modded             => return "All_Modded";
         when AB_Vanilla_HDR_Only       => return "Vanilla_HDR_Only";
         when AB_Clean_No_Grain_Vig_DOF => return "No_Grain_Vig_DOF";
         when AB_Raw_Minimal_PostFX     => return "Raw_Minimal_PostFX";
      end case;
   end AB_Mode_Name;

   function Next_AB_PostFX_Mode (Cur : AB_PostFX_Mode_Kind) return AB_PostFX_Mode_Kind is
   begin
      case Cur is
         when AB_All_Modded             => return AB_Vanilla_HDR_Only;
         when AB_Vanilla_HDR_Only       => return AB_Clean_No_Grain_Vig_DOF;
         when AB_Clean_No_Grain_Vig_DOF => return AB_Raw_Minimal_PostFX;
         when AB_Raw_Minimal_PostFX     => return AB_All_Modded;
      end case;
   end Next_AB_PostFX_Mode;

   function Compute_Adaptation_Dt_Bits
     (Enable_FPS_Unlock : Boolean;
      Target_FPS        : FPS_Target_Range;
      Fix_Adapt         : Boolean) return Unsigned_32
   is
      Eff_FPS : FPS_Target_Range;
   begin
      if not Fix_Adapt then
         return Retail_Adapt_Dt_30FPS_Bits;
      end if;
      Eff_FPS := (if Enable_FPS_Unlock then Target_FPS else 60);
      return Stabilized_Cloth_Dt_Bits (Eff_FPS);
   end Compute_Adaptation_Dt_Bits;

   function Is_Depth_Format (Fmt : Unsigned_32) return Boolean is
     (Fmt = 19 or else Fmt = 20 or else Fmt = 39 or else Fmt = 40
      or else Fmt = 44 or else Fmt = 45 or else Fmt = 53 or else Fmt = 55);

   function Is_Shadow_Dimension (W, H : Unsigned_32) return Boolean is
     ((W = H and then (W = 512 or else W = 1024 or else W = 1536
                       or else W = 2048 or else W = 2560 or else W = 3072
                       or else W = 4096 or else W = 6144 or else W = 8192))
      or else (W = 2048 and then H = 4096)
      or else (W = 4096 and then H = 8192)
      or else (W = 6144 and then H = 8192));

   function Should_Log_Texture_Alloc
     (Width      : Unsigned_32;
      Height     : Unsigned_32;
      Format     : Unsigned_32;
      Bind_Flags : Unsigned_32) return Boolean
   is
      Is_DS : constant Boolean := (Bind_Flags and D3D11_BIND_DEPTH_STENCIL) /= 0;
      Is_RT : constant Boolean := (Bind_Flags and D3D11_BIND_RENDER_TARGET) /= 0;
   begin
      if Is_DS or else Is_Depth_Format (Format) then
         return True;
      end if;
      if Is_RT and then (Is_Shadow_Dimension (Width, Height)
                         or else (Width >= 1280 and then Height >= 720))
      then
         return True;
      end if;
      return False;
   end Should_Log_Texture_Alloc;

   function Classify_Texture_Alloc
     (Width      : Unsigned_32;
      Height     : Unsigned_32;
      Format     : Unsigned_32;
      Bind_Flags : Unsigned_32) return String
   is
      Is_DS : constant Boolean := (Bind_Flags and D3D11_BIND_DEPTH_STENCIL) /= 0;
      Is_RT : constant Boolean := (Bind_Flags and D3D11_BIND_RENDER_TARGET) /= 0;
   begin
      if (Is_DS or else Is_Depth_Format (Format))
        and then Is_Shadow_Dimension (Width, Height)
      then
         if Width >= 4096 or else Height >= 4096 then
            return "shadow_cascade_depth";
         else
            return "shadow_spot_depth";
         end if;
      elsif Is_DS or else Is_Depth_Format (Format) then
         return "scene_depth";
      elsif Is_RT and then Is_Shadow_Dimension (Width, Height) then
         if Width >= 4096 or else Height >= 4096 then
            return "shadow_cascade_rt";
         else
            return "shadow_spot_rt";
         end if;
      elsif Is_RT then
         return "scene_rt";
      else
         return "other_tex";
      end if;
   end Classify_Texture_Alloc;

   function DXGI_Format_Name (Fmt : Unsigned_32) return String is
   begin
      case Fmt is
         when 2  => return "R32G32B32A32_FLOAT";
         when 9  => return "R16G16B16A16_TYPELESS";
         when 10 => return "R16G16B16A16_FLOAT";
         when 11 => return "R16G16B16A16_UNORM";
         when 16 => return "R32G32_FLOAT";
         when 19 => return "R32G8X24_TYPELESS";
         when 20 => return "D32_FLOAT_S8X24_UINT";
         when 24 => return "R10G10B10A2_UNORM";
         when 26 => return "R11G11B10_FLOAT";
         when 27 => return "R8G8B8A8_TYPELESS";
         when 28 => return "R8G8B8A8_UNORM";
         when 29 => return "R8G8B8A8_UNORM_SRGB";
         when 34 => return "R16G16_FLOAT";
         when 39 => return "R32_TYPELESS";
         when 40 => return "D32_FLOAT";
         when 41 => return "R32_FLOAT";
         when 44 => return "R24G8_TYPELESS";
         when 45 => return "D24_UNORM_S8_UINT";
         when 46 => return "R24_UNORM_X8_TYPELESS";
         when 53 => return "R16_TYPELESS";
         when 54 => return "R16_FLOAT";
         when 55 => return "D16_UNORM";
         when 56 => return "R16_UNORM";
         when 61 => return "R8_UNORM";
         when 87 => return "B8G8R8A8_UNORM";
         when 90 => return "B8G8R8A8_TYPELESS";
         when 91 => return "B8G8R8A8_UNORM_SRGB";
         when others => return "FMT_OTHER";
      end case;
   end DXGI_Format_Name;

   function Compute_Supersampled_Res
     (Base_W    : Positive;
      Base_H    : Positive;
      Scale_Pct : Render_Scale_Range) return Scaled_Resolution
   is
      Raw_W : Natural;
      Raw_H : Natural;
      Out_W : Render_Width_Range;
      Out_H : Render_Height_Range;
   begin
      if Scale_Pct = 100 then
         if Base_W < Render_Width_Range'First then
            Out_W := Render_Width_Range'First;
         else
            Out_W := Base_W;
         end if;
         if Base_H < Render_Height_Range'First then
            Out_H := Render_Height_Range'First;
         else
            Out_H := Base_H;
         end if;
         return (Width => Out_W, Height => Out_H);
      end if;

      --  Align scaled internal render targets to 16 px so deferred lighting tiles
      --  (16x16 in FUN_140f40dc0) and half/quarter RT shifts divide cleanly.
      Raw_W := (((Base_W * Scale_Pct) / 100) / 16) * 16;
      Raw_H := (((Base_H * Scale_Pct) / 100) / 16) * 16;

      if Raw_W < Render_Width_Range'First then
         Out_W := Render_Width_Range'First;
      elsif Raw_W > Render_Width_Range'Last then
         Out_W := Render_Width_Range'Last;
      else
         Out_W := Raw_W;
      end if;

      if Raw_H < Render_Height_Range'First then
         Out_H := Render_Height_Range'First;
      elsif Raw_H > Render_Height_Range'Last then
         Out_H := Render_Height_Range'Last;
      else
         Out_H := Raw_H;
      end if;

      return (Width => Out_W, Height => Out_H);
   end Compute_Supersampled_Res;

end Lunar_HDR_Core;
