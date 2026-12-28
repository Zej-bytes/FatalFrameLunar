pragma SPARK_Mode (On);

package body Lunar_Config is

   function Make_Preset (Kind : Preset_Kind) return Mod_Config is
      C : Mod_Config;
   begin
      case Kind is
         when Preset_Vanilla =>
            C.Enable_VFS                := False;
            C.Yield_To_External_Overlay := False;
            C.Enable_Lighting_Tweaks    := False;
            C.Shadow_Bias_Scale_Pct     := 100;
            C.Face_Bloom_Scale_Pct      := 100;
            C.Local_Light_Scale_Pct     := 100;
            C.Enable_Skip_Intro         := False;
            C.Disable_Menu_Flashes      := False;
            C.Enable_Button_Prompts     := False;
            C.Prompt_Pack               := Prompt_Vanilla;
            C.Enable_scRGB_HDR          := False;
            C.Enable_Aniso_Override     := False;
            C.Aniso_Level               := 1;
            C.AA_Mode                   := AA_Vanilla_FXAA;
            C.CAS_Sharpening_Pct        := 0;
            C.Enable_Depth_AO           := False;
            C.AO_Strength_Pct           := 0;
            C.Enable_Black_Floor_Cal    := False;
            C.Black_Floor_Lift_Pct      := 0;
            C.Contrast_Pct              := 100;
            C.Spatial_Mode              := Spatial_Vanilla;
            C.Enable_Reverb_Tuning      := False;
            C.Reverb_Wet_Scale_Pct      := 100;
            C.Reverb_Decay_Scale_Pct    := 100;
            C.Enable_Sub_Bass_Boost     := False;
            C.Sub_Bass_Gain_Tenths      := 0;
            C.Enable_Reactive_Audio     := False;
            C.Enable_Room_Acoustics     := False;
            C.Enable_Ghost_Audio_Scale  := False;
            C.Reactive_Audio_Pct        := 100;
            C.Audio_Rate_Mode           := Audio_Rate_Native_48k;
            C.Enable_Audio_Exciter      := False;
            C.Audio_Exciter_Pct         := 0;
            C.Enable_AI_Enhancement      := False;
            C.AI_Aggression_Pct          := 100;
            C.AI_Speed_Pct               := 100;
            C.AI_Warp_Pressure_Pct       := 100;
            C.AI_HP_Scale_Pct            := 100;
            C.AI_Fatal_Frame_Pct         := 100;
            C.Enable_AI_Multi_Ghost      := False;
            C.Enable_AI_Relentless_Evade := False;
            C.Enable_Costume_Unlock      := False;
            C.Enable_Mesh_Overrides      := False;
            C.Enable_Audio_Swaps         := False;
            C.Enable_FPS_Unlock          := False;
            C.Target_FPS                 := 60;
            C.Enable_Cloth_Stabilize     := False;
            C.Enable_Gyro_Aiming         := False;
            C.Gyro_Sensitivity_Pct       := 100;
            C.Gyro_Invert_Y              := False;
            C.Gyro_Require_Aim           := True;
            C.HUD_Mode                   := HUD_Vanilla;
            C.Spirit_Radio_Mode          := Radio_Off;
            C.Enable_Nightmare_Unlock    := False;
            C.Enable_HDR_PostFX_Hook     := False;
            C.Fix_HDR_Adaptation_FPS     := False;
            C.Native_FXAA_Off            := False;
            C.Disable_Film_Grain         := False;
            C.Disable_Vignette           := False;
            C.Disable_DOF                := False;
            C.Disable_Frameskip_FX       := False;
            C.HDR_Exposure_Scale_Pct     := 100;
            C.HDR_Bloom_Scale_Pct        := 100;
            C.HDR_Darkness_Scale_Pct     := 100;
            C.HDR_Adapt_Speed_Pct        := 100;
            C.Shadow_Quality_Tier        := Shadow_Vanilla;
            C.Render_Scale_Pct           := 100;

         when Preset_Purist_Enhanced =>
            --  Default Mod_Config values already reflect Purist Enhanced
            null;

         when Preset_HDR_Cinema =>
            C.Enable_scRGB_HDR          := True;
            C.HDR_Peak_Nits             := 1000;
            C.HDR_Paper_White_Nits      := 220;
            C.Enable_Depth_AO           := True;
            C.AO_Strength_Pct           := 65;
            C.Enable_Black_Floor_Cal    := True;
            C.Black_Floor_Lift_Pct      := 20;
            C.Contrast_Pct              := 110;
            C.Face_Bloom_Scale_Pct      := 40;
            C.Reverb_Wet_Scale_Pct      := 140;
            C.Reverb_Decay_Scale_Pct    := 135;
            C.Sub_Bass_Gain_Tenths      := 55;
            C.Enable_HDR_PostFX_Hook    := True;
            C.Fix_HDR_Adaptation_FPS    := True;
            C.Native_FXAA_Off           := True;
            C.Disable_Frameskip_FX      := True;
            C.Shadow_Quality_Tier       := Shadow_Ultra;
            C.Render_Scale_Pct          := 100;
            C.Enable_Reactive_Audio     := True;
            C.Enable_Room_Acoustics     := True;
            C.Enable_Ghost_Audio_Scale  := True;
            C.Reactive_Audio_Pct        := 120;
            C.Audio_Rate_Mode           := Audio_Rate_HiRes_96k;
            C.Enable_Audio_Exciter      := True;
            C.Audio_Exciter_Pct         := 45;
      end case;
      return C;
   end Make_Preset;

   function Is_Space (Ch : Character) return Boolean is
     (Ch = ' ' or else Ch = ASCII.HT or else Ch = ASCII.CR or else Ch = ASCII.LF);

   procedure Parse_Bool
     (S     : String;
      Value : out Boolean;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Value, Valid) => S)
   is
   begin
      Value := False;
      Valid := False;
      if S = "1" or else S = "true" or else S = "True" or else S = "TRUE" then
         Value := True;
         Valid := True;
      elsif S = "0" or else S = "false" or else S = "False" or else S = "FALSE" then
         Value := False;
         Valid := True;
      end if;
   end Parse_Bool;

   procedure Parse_Natural
     (S     : String;
      Max_V : Natural;
      Value : out Natural;
      Valid : out Boolean)
     with Global  => null,
          Depends => (Value => (S, Max_V), Valid => S),
          Pre     => Max_V >= 16 and then Max_V <= 1_000_000,
          Post    => (if Valid then Value <= Max_V)
   is
      Acc : Natural := 0;
   begin
      Value := 0;
      Valid := False;
      if S'Length = 0 or else S'Length > 9 then
         return;
      end if;

      for I in S'Range loop
         pragma Loop_Invariant (Acc <= Max_V);
         if S (I) not in '0' .. '9' then
            return;
         end if;
         declare
            Digit : constant Natural := Character'Pos (S (I)) - Character'Pos ('0');
         begin
            if Acc > Max_V / 10
              or else (Acc = Max_V / 10 and then Digit > Max_V mod 10)
            then
               Acc := Max_V;
            else
               Acc := Acc * 10 + Digit;
            end if;
         end;
      end loop;

      Value := Acc;
      Valid := True;
   end Parse_Natural;

   procedure Parse_Hex_U64
     (S     : String;
      Value : out Unsigned_64;
      Valid : out Boolean)
     with Global  => null,
          Depends => ((Value, Valid) => S)
   is
      Start_Idx : Positive;
      Acc       : Unsigned_64 := 0;
      Nib       : Unsigned_64;
   begin
      Value := 0;
      Valid := False;
      if S'Length = 0 then
         return;
      end if;

      Start_Idx := S'First;
      if S'Length >= 2
        and then S (S'First) = '0'
        and then (S (S'First + 1) = 'x' or else S (S'First + 1) = 'X')
      then
         if S'Length = 2 then
            return;
         end if;
         Start_Idx := S'First + 2;
      end if;

      if S'Last - Start_Idx + 1 > 16 then
         return;
      end if;

      for I in Start_Idx .. S'Last loop
         case S (I) is
            when '0' .. '9' =>
               Nib := Unsigned_64 (Character'Pos (S (I)) - Character'Pos ('0'));
            when 'a' .. 'f' =>
               Nib := Unsigned_64 (Character'Pos (S (I)) - Character'Pos ('a') + 10);
            when 'A' .. 'F' =>
               Nib := Unsigned_64 (Character'Pos (S (I)) - Character'Pos ('A') + 10);
            when others =>
               return;
         end case;
         Acc := Shift_Left (Acc, 4) or Nib;
      end loop;

      Value := Acc;
      Valid := True;
   end Parse_Hex_U64;

   procedure Apply_INI_Line
     (Cfg     : in out Mod_Config;
      Line    : String;
      Applied : out Boolean)
   is
      First_Idx : Positive;
      Last_Idx  : Positive;
      Eq_Idx    : Natural := 0;
   begin
      Applied := False;
      if Line'Length = 0 then
         return;
      end if;

      First_Idx := Line'First;
      Last_Idx  := Line'Last;

      while First_Idx < Last_Idx and then Is_Space (Line (First_Idx)) loop
         pragma Loop_Invariant (First_Idx >= Line'First and First_Idx <= Last_Idx);
         pragma Loop_Variant (Increases => First_Idx);
         First_Idx := First_Idx + 1;
      end loop;

      while Last_Idx > First_Idx and then Is_Space (Line (Last_Idx)) loop
         pragma Loop_Invariant (Last_Idx <= Line'Last and Last_Idx >= First_Idx);
         pragma Loop_Variant (Decreases => Last_Idx);
         Last_Idx := Last_Idx - 1;
      end loop;

      if Is_Space (Line (First_Idx)) or else First_Idx >= Last_Idx then
         return;
      end if;

      if Line (First_Idx) = '#'
        or else Line (First_Idx) = ';'
        or else Line (First_Idx) = '['
      then
         return;
      end if;

      for I in First_Idx .. Last_Idx loop
         pragma Loop_Invariant (Eq_Idx = 0);
         if Line (I) = '=' then
            Eq_Idx := I;
            exit;
         end if;
      end loop;

      if Eq_Idx <= First_Idx then
         return;
      end if;

      declare
         K_End   : Natural := Eq_Idx - 1;
         V_Start : Natural := Eq_Idx + 1;
      begin
         while K_End >= First_Idx and then Is_Space (Line (K_End)) loop
            pragma Loop_Invariant (K_End >= First_Idx and K_End < Eq_Idx);
            pragma Loop_Variant (Decreases => K_End);
            K_End := K_End - 1;
         end loop;
         while V_Start <= Last_Idx and then Is_Space (Line (V_Start)) loop
            pragma Loop_Invariant (V_Start > Eq_Idx and V_Start <= Last_Idx);
            pragma Loop_Variant (Increases => V_Start);
            V_Start := V_Start + 1;
         end loop;

         if K_End < First_Idx then
            return;
         end if;

         declare
            Key : constant String := Line (First_Idx .. K_End);
            Val : constant String :=
              (if V_Start <= Last_Idx then Line (V_Start .. Last_Idx) else "");
            B   : Boolean;
            N   : Natural;
            H   : Unsigned_64;
            Ok  : Boolean;
         begin
            if Key = "Enable_VFS" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_VFS := B; Applied := True; end if;
            elsif Key = "Yield_To_External_Overlay" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Yield_To_External_Overlay := B; Applied := True; end if;
            elsif Key = "Log_Shader_Hashes" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Log_Shader_Hashes := B; Applied := True; end if;
            elsif Key = "Enable_Lighting_Tweaks" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Lighting_Tweaks := B; Applied := True; end if;
            elsif Key = "Shadow_Bias_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.Shadow_Bias_Scale_Pct := N; Applied := True; end if;
            elsif Key = "Face_Bloom_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.Face_Bloom_Scale_Pct := N; Applied := True; end if;
            elsif Key = "Local_Light_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.Local_Light_Scale_Pct := N; Applied := True; end if;
            elsif Key = "Enable_Skip_Intro" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Skip_Intro := B; Applied := True; end if;
            elsif Key = "Disable_Menu_Flashes" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Disable_Menu_Flashes := B; Applied := True; end if;
            elsif Key = "Enable_Button_Prompts" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Button_Prompts := B; Applied := True; end if;
            elsif Key = "Prompt_Pack" then
               if Val = "Vanilla" then
                  Cfg.Prompt_Pack := Prompt_Vanilla; Applied := True;
               elsif Val = "PlayStation" then
                  Cfg.Prompt_Pack := Prompt_PlayStation; Applied := True;
               elsif Val = "Custom_DDS" then
                  Cfg.Prompt_Pack := Prompt_Custom_DDS; Applied := True;
               end if;
            elsif Key = "Enable_scRGB_HDR" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_scRGB_HDR := B; Applied := True; end if;
            elsif Key = "HDR_Peak_Nits" then
               Parse_Natural (Val, 4000, N, Ok);
               if Ok and then N >= 200 then
                  Cfg.HDR_Peak_Nits := N; Applied := True;
               end if;
            elsif Key = "HDR_Paper_White_Nits" then
               Parse_Natural (Val, 500, N, Ok);
               if Ok and then N >= 80 then
                  Cfg.HDR_Paper_White_Nits := N; Applied := True;
               end if;
            elsif Key = "Enable_Aniso_Override" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Aniso_Override := B; Applied := True; end if;
            elsif Key = "Aniso_Level" then
               Parse_Natural (Val, 16, N, Ok);
               if Ok and then N >= 1 then
                  Cfg.Aniso_Level := N; Applied := True;
               end if;
            elsif Key = "AA_Mode" then
               if Val = "Vanilla_FXAA" then
                  Cfg.AA_Mode := AA_Vanilla_FXAA; Applied := True;
               elsif Val = "Disable_FXAA" then
                  Cfg.AA_Mode := AA_Disable_FXAA; Applied := True;
               elsif Val = "SMAA_CAS" then
                  Cfg.AA_Mode := AA_SMAA_CAS; Applied := True;
               end if;
            elsif Key = "CAS_Sharpening_Pct" then
               Parse_Natural (Val, 100, N, Ok);
               if Ok then Cfg.CAS_Sharpening_Pct := N; Applied := True; end if;
            elsif Key = "FXAA_Shader_Hash" then
               Parse_Hex_U64 (Val, H, Ok);
               if Ok then Cfg.FXAA_Shader_Hash := H; Applied := True; end if;
            elsif Key = "Enable_Depth_AO" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Depth_AO := B; Applied := True; end if;
            elsif Key = "AO_Strength_Pct" then
               Parse_Natural (Val, 100, N, Ok);
               if Ok then Cfg.AO_Strength_Pct := N; Applied := True; end if;
            elsif Key = "Enable_Black_Floor_Cal" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Black_Floor_Cal := B; Applied := True; end if;
            elsif Key = "Black_Floor_Lift_Pct" then
               Parse_Natural (Val, 100, N, Ok);
               if Ok then Cfg.Black_Floor_Lift_Pct := N; Applied := True; end if;
            elsif Key = "Contrast_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.Contrast_Pct := N; Applied := True; end if;
            elsif Key = "Spatial_Mode" then
               if Val = "Vanilla" then
                  Cfg.Spatial_Mode := Spatial_Vanilla; Applied := True;
               elsif Val = "Force_5_1" then
                  Cfg.Spatial_Mode := Spatial_Force_5_1; Applied := True;
               elsif Val = "Force_7_1" then
                  Cfg.Spatial_Mode := Spatial_Force_7_1; Applied := True;
               elsif Val = "Binaural" then
                  Cfg.Spatial_Mode := Spatial_Binaural; Applied := True;
               end if;
            elsif Key = "Binaural_Crossfeed_Pct" then
               Parse_Natural (Val, 100, N, Ok);
               if Ok then Cfg.Binaural_Crossfeed_Pct := N; Applied := True; end if;
            elsif Key = "Enable_Reverb_Tuning" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Reverb_Tuning := B; Applied := True; end if;
            elsif Key = "Reverb_Wet_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.Reverb_Wet_Scale_Pct := N; Applied := True; end if;
            elsif Key = "Reverb_Decay_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.Reverb_Decay_Scale_Pct := N; Applied := True; end if;
            elsif Key = "Enable_Sub_Bass_Boost" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Sub_Bass_Boost := B; Applied := True; end if;
            elsif Key = "Sub_Bass_Freq" then
               Parse_Natural (Val, 120, N, Ok);
               if Ok and then N >= 30 then
                  Cfg.Sub_Bass_Freq := N; Applied := True;
               end if;
            elsif Key = "Sub_Bass_Gain_Tenths" then
               Parse_Natural (Val, 120, N, Ok);
               if Ok then Cfg.Sub_Bass_Gain_Tenths := N; Applied := True; end if;
            elsif Key = "Enable_AI_Enhancement" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_AI_Enhancement := B; Applied := True; end if;
            elsif Key = "AI_Aggression_Pct" then
               Parse_Natural (Val, 300, N, Ok);
               if Ok and then N >= 100 then
                  Cfg.AI_Aggression_Pct := N; Applied := True;
               end if;
            elsif Key = "AI_Speed_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok and then N >= 100 then
                  Cfg.AI_Speed_Pct := N; Applied := True;
               end if;
            elsif Key = "AI_Warp_Pressure_Pct" then
               Parse_Natural (Val, 250, N, Ok);
               if Ok and then N >= 100 then
                  Cfg.AI_Warp_Pressure_Pct := N; Applied := True;
               end if;
            elsif Key = "AI_HP_Scale_Pct" then
               Parse_Natural (Val, 250, N, Ok);
               if Ok and then N >= 50 then
                  Cfg.AI_HP_Scale_Pct := N; Applied := True;
               end if;
            elsif Key = "AI_Fatal_Frame_Pct" then
               Parse_Natural (Val, 150, N, Ok);
               if Ok and then N >= 50 then
                  Cfg.AI_Fatal_Frame_Pct := N; Applied := True;
               end if;
            elsif Key = "Enable_AI_Multi_Ghost" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_AI_Multi_Ghost := B; Applied := True; end if;
            elsif Key = "Enable_AI_Relentless_Evade" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_AI_Relentless_Evade := B; Applied := True; end if;
            elsif Key = "Enable_Costume_Unlock" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Costume_Unlock := B; Applied := True; end if;
            elsif Key = "Enable_Mesh_Overrides" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Mesh_Overrides := B; Applied := True; end if;
            elsif Key = "Enable_Audio_Swaps" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Audio_Swaps := B; Applied := True; end if;
            elsif Key = "Enable_FPS_Unlock" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_FPS_Unlock := B; Applied := True; end if;
            elsif Key = "Target_FPS" then
               Parse_Natural (Val, 240, N, Ok);
               if Ok and then N >= 60 then
                  Cfg.Target_FPS := N; Applied := True;
               end if;
            elsif Key = "Enable_Cloth_Stabilize" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Cloth_Stabilize := B; Applied := True; end if;
            elsif Key = "Enable_Gyro_Aiming" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Gyro_Aiming := B; Applied := True; end if;
            elsif Key = "Gyro_Sensitivity_Pct" then
               Parse_Natural (Val, 300, N, Ok);
               if Ok and then N >= 25 then
                  Cfg.Gyro_Sensitivity_Pct := N; Applied := True;
               end if;
            elsif Key = "Gyro_Invert_Y" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Gyro_Invert_Y := B; Applied := True; end if;
            elsif Key = "Gyro_Require_Aim" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Gyro_Require_Aim := B; Applied := True; end if;
            elsif Key = "HUD_Mode" then
               if Val = "Vanilla" then
                  Cfg.HUD_Mode := HUD_Vanilla; Applied := True;
               elsif Val = "Minimalist" then
                  Cfg.HUD_Mode := HUD_Minimalist; Applied := True;
               elsif Val = "Immersive_Zero" then
                  Cfg.HUD_Mode := HUD_Immersive_Zero; Applied := True;
               end if;
            elsif Key = "Spirit_Radio_Mode" then
               if Val = "Off" then
                  Cfg.Spirit_Radio_Mode := Radio_Off; Applied := True;
               elsif Val = "Voices_Wii_Remote" then
                  Cfg.Spirit_Radio_Mode := Radio_Voices_Wii_Remote; Applied := True;
               elsif Val = "Full_Telephone" then
                  Cfg.Spirit_Radio_Mode := Radio_Full_Telephone; Applied := True;
               end if;
            elsif Key = "Enable_Nightmare_Unlock" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Nightmare_Unlock := B; Applied := True; end if;
            elsif Key = "Enable_HDR_PostFX_Hook" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_HDR_PostFX_Hook := B; Applied := True; end if;
            elsif Key = "Fix_HDR_Adaptation_FPS" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Fix_HDR_Adaptation_FPS := B; Applied := True; end if;
            elsif Key = "Native_FXAA_Off" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Native_FXAA_Off := B; Applied := True; end if;
            elsif Key = "Disable_Film_Grain" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Disable_Film_Grain := B; Applied := True; end if;
            elsif Key = "Disable_Vignette" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Disable_Vignette := B; Applied := True; end if;
            elsif Key = "Disable_DOF" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Disable_DOF := B; Applied := True; end if;
            elsif Key = "Disable_Frameskip_FX" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Disable_Frameskip_FX := B; Applied := True; end if;
            elsif Key = "HDR_Exposure_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok and then N >= 50 then
                  Cfg.HDR_Exposure_Scale_Pct := N; Applied := True;
               end if;
            elsif Key = "HDR_Bloom_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.HDR_Bloom_Scale_Pct := N; Applied := True; end if;
            elsif Key = "HDR_Darkness_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.HDR_Darkness_Scale_Pct := N; Applied := True; end if;
            elsif Key = "HDR_Adapt_Speed_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok and then N >= 25 then
                  Cfg.HDR_Adapt_Speed_Pct := N; Applied := True;
               end if;
            elsif Key = "Shadow_Quality_Tier" then
               if Val = "Vanilla" then
                  Cfg.Shadow_Quality_Tier := Shadow_Vanilla; Applied := True;
               elsif Val = "Enhanced" then
                  Cfg.Shadow_Quality_Tier := Shadow_Enhanced; Applied := True;
               elsif Val = "Ultra" then
                  Cfg.Shadow_Quality_Tier := Shadow_Ultra; Applied := True;
               end if;
            elsif Key = "Log_Shadow_Allocs" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Log_Shadow_Allocs := B; Applied := True; end if;
            elsif Key = "Render_Scale_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok and then N >= 100 then
                  Cfg.Render_Scale_Pct := N; Applied := True;
               end if;
            elsif Key = "Enable_Reactive_Audio" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Reactive_Audio := B; Applied := True; end if;
            elsif Key = "Enable_Room_Acoustics" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Room_Acoustics := B; Applied := True; end if;
            elsif Key = "Enable_Ghost_Audio_Scale" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Ghost_Audio_Scale := B; Applied := True; end if;
            elsif Key = "Reactive_Audio_Pct" then
               Parse_Natural (Val, 200, N, Ok);
               if Ok then Cfg.Reactive_Audio_Pct := N; Applied := True; end if;
            elsif Key = "Audio_Rate_Mode" then
               if Val = "Native_48k" then
                  Cfg.Audio_Rate_Mode := Audio_Rate_Native_48k; Applied := True;
               elsif Val = "HiRes_96k" then
                  Cfg.Audio_Rate_Mode := Audio_Rate_HiRes_96k; Applied := True;
               end if;
            elsif Key = "Enable_Audio_Exciter" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Audio_Exciter := B; Applied := True; end if;
            elsif Key = "Audio_Exciter_Pct" then
               Parse_Natural (Val, 100, N, Ok);
               if Ok then Cfg.Audio_Exciter_Pct := N; Applied := True; end if;
            elsif Key = "Enable_Telemetry" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Telemetry := B; Applied := True; end if;
            elsif Key = "Telemetry_Dir" then
               declare
                  F_I : Positive := Val'First;
                  L_I : Natural  := Val'Last;
               begin
                  if Val'Length >= 2
                    and then ((Val (F_I) = '"' and then Val (L_I) = '"')
                              or else (Val (F_I) = ''' and then Val (L_I) = '''))
                  then
                     F_I := F_I + 1;
                     L_I := L_I - 1;
                  end if;
                  while F_I <= L_I and then Is_Space (Val (F_I)) loop
                     pragma Loop_Invariant (F_I >= Val'First and F_I <= L_I);
                     pragma Loop_Variant (Increases => F_I);
                     F_I := F_I + 1;
                  end loop;
                  while L_I >= F_I and then Is_Space (Val (L_I)) loop
                     pragma Loop_Invariant (L_I <= Val'Last and L_I >= F_I);
                     pragma Loop_Variant (Decreases => L_I);
                     L_I := L_I - 1;
                  end loop;
                  if F_I > L_I then
                     Cfg.Telemetry_Dir := (Data => [others => ' '], Len => 0);
                     Applied := True;
                  elsif L_I - F_I + 1 <= Max_Path_Length then
                     Cfg.Telemetry_Dir := Make_Bounded_Path (Val (F_I .. L_I));
                     Applied := True;
                  end if;
               end;
            elsif Key = "Telemetry_Sample_Ms" then
               Parse_Natural (Val, 5000, N, Ok);
               if Ok and then N >= 50 then
                  Cfg.Telemetry_Sample_Ms := N; Applied := True;
               end if;
            elsif Key = "Enable_Dev_Hotkeys" then
               Parse_Bool (Val, B, Ok);
               if Ok then Cfg.Enable_Dev_Hotkeys := B; Applied := True; end if;
            end if;
         end;
      end;
   end Apply_INI_Line;

   procedure Append_Str
     (Buf : in out Config_Text_Buffer;
      Len : in out Config_Text_Length;
      S   : String)
     with Global  => null,
          Depends => (Buf =>+ (Len, S), Len =>+ S)
   is
   begin
      if S'Length = 0 or else Len = Max_Config_Text then
         return;
      end if;
      for I in S'Range loop
         pragma Loop_Invariant (Len <= Max_Config_Text);
         if Len < Max_Config_Text then
            Len := Len + 1;
            Buf (Len) := S (I);
         end if;
      end loop;
   end Append_Str;

   procedure Append_Line
     (Buf : in out Config_Text_Buffer;
      Len : in out Config_Text_Length;
      S   : String)
     with Global  => null,
          Depends => (Buf =>+ (Len, S), Len =>+ S)
   is
   begin
      Append_Str (Buf, Len, S);
      Append_Str (Buf, Len, "" & ASCII.LF);
   end Append_Line;

   procedure Append_Nat
     (Buf : in out Config_Text_Buffer;
      Len : in out Config_Text_Length;
      V   : Natural)
     with Global  => null,
          Depends => (Buf =>+ (Len, V), Len =>+ V),
          Always_Terminates
   is
      Tmp : String (1 .. 10) := [others => '0'];
      Pos : Positive := 10;
      Cur : Natural := V;
   begin
      if Cur = 0 then
         Append_Str (Buf, Len, "0");
         return;
      end if;
      while Cur > 0 and then Pos > 1 loop
         pragma Loop_Invariant (Pos in 1 .. 10);
         pragma Loop_Variant (Decreases => Cur);
         Tmp (Pos) := Character'Val (Character'Pos ('0') + (Cur mod 10));
         Cur := Cur / 10;
         if Cur > 0 then
            Pos := Pos - 1;
         end if;
      end loop;
      Append_Str (Buf, Len, Tmp (Pos .. 10));
   end Append_Nat;

   procedure Append_Hex64
     (Buf : in out Config_Text_Buffer;
      Len : in out Config_Text_Length;
      V   : Unsigned_64)
     with Global  => null,
          Depends => (Buf =>+ (Len, V), Len =>+ V)
   is
      Hex : constant String (1 .. 16) := "0123456789ABCDEF";
      Out_S : String (1 .. 16);
      Cur   : Unsigned_64 := V;
   begin
      Append_Str (Buf, Len, "0x");
      for I in reverse 1 .. 16 loop
         pragma Loop_Invariant (I in 1 .. 16);
         Out_S (I) := Hex (Integer (Cur and 16#F#) + 1);
         Cur := Shift_Right (Cur, 4);
      end loop;
      Append_Str (Buf, Len, Out_S);
   end Append_Hex64;

   procedure Append_KV_Bool
     (Buf : in out Config_Text_Buffer;
      Len : in out Config_Text_Length;
      K   : String;
      V   : Boolean)
     with Global  => null,
          Depends => (Buf =>+ (Len, K, V), Len =>+ (K, V))
   is
   begin
      Append_Str (Buf, Len, K);
      Append_Str (Buf, Len, "=");
      Append_Line (Buf, Len, (if V then "1" else "0"));
   end Append_KV_Bool;

   procedure Append_KV_Nat
     (Buf : in out Config_Text_Buffer;
      Len : in out Config_Text_Length;
      K   : String;
      V   : Natural)
     with Global  => null,
          Depends => (Buf =>+ (Len, K, V), Len =>+ (K, V))
   is
   begin
      Append_Str (Buf, Len, K);
      Append_Str (Buf, Len, "=");
      Append_Nat (Buf, Len, V);
      Append_Str (Buf, Len, "" & ASCII.LF);
   end Append_KV_Nat;

   procedure Serialize_INI
     (Cfg    : Mod_Config;
      Buffer : out Config_Text_Buffer;
      Length : out Config_Text_Length)
   is
   begin
      Buffer := [others => ' '];
      Length := 0;

      Append_Line (Buffer, Length, "[General]");
      Append_KV_Bool (Buffer, Length, "Enable_VFS", Cfg.Enable_VFS);
      Append_KV_Bool (Buffer, Length, "Yield_To_External_Overlay", Cfg.Yield_To_External_Overlay);
      Append_KV_Bool (Buffer, Length, "Log_Shader_Hashes", Cfg.Log_Shader_Hashes);

      Append_Line (Buffer, Length, "[VFS_Assets]");
      Append_KV_Bool (Buffer, Length, "Enable_Lighting_Tweaks", Cfg.Enable_Lighting_Tweaks);
      Append_KV_Nat  (Buffer, Length, "Shadow_Bias_Scale_Pct", Cfg.Shadow_Bias_Scale_Pct);
      Append_KV_Nat  (Buffer, Length, "Face_Bloom_Scale_Pct", Cfg.Face_Bloom_Scale_Pct);
      Append_KV_Nat  (Buffer, Length, "Local_Light_Scale_Pct", Cfg.Local_Light_Scale_Pct);
      Append_KV_Bool (Buffer, Length, "Enable_Skip_Intro", Cfg.Enable_Skip_Intro);
      Append_KV_Bool (Buffer, Length, "Disable_Menu_Flashes", Cfg.Disable_Menu_Flashes);
      Append_KV_Bool (Buffer, Length, "Enable_Button_Prompts", Cfg.Enable_Button_Prompts);
      Append_Str (Buffer, Length, "Prompt_Pack=");
      case Cfg.Prompt_Pack is
         when Prompt_Vanilla     => Append_Line (Buffer, Length, "Vanilla");
         when Prompt_PlayStation => Append_Line (Buffer, Length, "PlayStation");
         when Prompt_Custom_DDS  => Append_Line (Buffer, Length, "Custom_DDS");
      end case;

      Append_Line (Buffer, Length, "[Graphics]");
      Append_KV_Bool (Buffer, Length, "Enable_scRGB_HDR", Cfg.Enable_scRGB_HDR);
      Append_KV_Nat  (Buffer, Length, "HDR_Peak_Nits", Cfg.HDR_Peak_Nits);
      Append_KV_Nat  (Buffer, Length, "HDR_Paper_White_Nits", Cfg.HDR_Paper_White_Nits);
      Append_KV_Bool (Buffer, Length, "Enable_Aniso_Override", Cfg.Enable_Aniso_Override);
      Append_KV_Nat  (Buffer, Length, "Aniso_Level", Cfg.Aniso_Level);
      Append_Str (Buffer, Length, "AA_Mode=");
      case Cfg.AA_Mode is
         when AA_Vanilla_FXAA => Append_Line (Buffer, Length, "Vanilla_FXAA");
         when AA_Disable_FXAA => Append_Line (Buffer, Length, "Disable_FXAA");
         when AA_SMAA_CAS     => Append_Line (Buffer, Length, "SMAA_CAS");
      end case;
      Append_KV_Nat  (Buffer, Length, "CAS_Sharpening_Pct", Cfg.CAS_Sharpening_Pct);
      Append_Str (Buffer, Length, "FXAA_Shader_Hash=");
      Append_Hex64 (Buffer, Length, Cfg.FXAA_Shader_Hash);
      Append_Str (Buffer, Length, "" & ASCII.LF);
      Append_KV_Bool (Buffer, Length, "Enable_Depth_AO", Cfg.Enable_Depth_AO);
      Append_KV_Nat  (Buffer, Length, "AO_Strength_Pct", Cfg.AO_Strength_Pct);
      Append_KV_Bool (Buffer, Length, "Enable_Black_Floor_Cal", Cfg.Enable_Black_Floor_Cal);
      Append_KV_Nat  (Buffer, Length, "Black_Floor_Lift_Pct", Cfg.Black_Floor_Lift_Pct);
      Append_KV_Nat  (Buffer, Length, "Contrast_Pct", Cfg.Contrast_Pct);

      Append_Line (Buffer, Length, "[Audio]");
      Append_Str (Buffer, Length, "Spatial_Mode=");
      case Cfg.Spatial_Mode is
         when Spatial_Vanilla      => Append_Line (Buffer, Length, "Vanilla");
         when Spatial_Force_5_1    => Append_Line (Buffer, Length, "Force_5_1");
         when Spatial_Force_7_1    => Append_Line (Buffer, Length, "Force_7_1");
         when Spatial_Binaural  => Append_Line (Buffer, Length, "Binaural");
      end case;
      Append_KV_Nat  (Buffer, Length, "Binaural_Crossfeed_Pct", Cfg.Binaural_Crossfeed_Pct);
      Append_KV_Bool (Buffer, Length, "Enable_Reverb_Tuning", Cfg.Enable_Reverb_Tuning);
      Append_KV_Nat  (Buffer, Length, "Reverb_Wet_Scale_Pct", Cfg.Reverb_Wet_Scale_Pct);
      Append_KV_Nat  (Buffer, Length, "Reverb_Decay_Scale_Pct", Cfg.Reverb_Decay_Scale_Pct);
      Append_KV_Bool (Buffer, Length, "Enable_Sub_Bass_Boost", Cfg.Enable_Sub_Bass_Boost);
      Append_KV_Nat  (Buffer, Length, "Sub_Bass_Freq", Cfg.Sub_Bass_Freq);
      Append_KV_Nat  (Buffer, Length, "Sub_Bass_Gain_Tenths", Cfg.Sub_Bass_Gain_Tenths);
      Append_KV_Bool (Buffer, Length, "Enable_Reactive_Audio", Cfg.Enable_Reactive_Audio);
      Append_KV_Bool (Buffer, Length, "Enable_Room_Acoustics", Cfg.Enable_Room_Acoustics);
      Append_KV_Bool (Buffer, Length, "Enable_Ghost_Audio_Scale", Cfg.Enable_Ghost_Audio_Scale);
      Append_KV_Nat  (Buffer, Length, "Reactive_Audio_Pct", Cfg.Reactive_Audio_Pct);
      Append_Str (Buffer, Length, "Audio_Rate_Mode=");
      case Cfg.Audio_Rate_Mode is
         when Audio_Rate_Native_48k => Append_Line (Buffer, Length, "Native_48k");
         when Audio_Rate_HiRes_96k  => Append_Line (Buffer, Length, "HiRes_96k");
      end case;
      Append_KV_Bool (Buffer, Length, "Enable_Audio_Exciter", Cfg.Enable_Audio_Exciter);
      Append_KV_Nat  (Buffer, Length, "Audio_Exciter_Pct", Cfg.Audio_Exciter_Pct);

      Append_Line (Buffer, Length, "[Enemy_AI]");
      Append_KV_Bool (Buffer, Length, "Enable_AI_Enhancement", Cfg.Enable_AI_Enhancement);
      Append_KV_Nat  (Buffer, Length, "AI_Aggression_Pct", Cfg.AI_Aggression_Pct);
      Append_KV_Nat  (Buffer, Length, "AI_Speed_Pct", Cfg.AI_Speed_Pct);
      Append_KV_Nat  (Buffer, Length, "AI_Warp_Pressure_Pct", Cfg.AI_Warp_Pressure_Pct);
      Append_KV_Nat  (Buffer, Length, "AI_HP_Scale_Pct", Cfg.AI_HP_Scale_Pct);
      Append_KV_Nat  (Buffer, Length, "AI_Fatal_Frame_Pct", Cfg.AI_Fatal_Frame_Pct);
      Append_KV_Bool (Buffer, Length, "Enable_AI_Multi_Ghost", Cfg.Enable_AI_Multi_Ghost);
      Append_KV_Bool (Buffer, Length, "Enable_AI_Relentless_Evade", Cfg.Enable_AI_Relentless_Evade);

      Append_Line (Buffer, Length, "[Extras]");
      Append_KV_Bool (Buffer, Length, "Enable_Costume_Unlock", Cfg.Enable_Costume_Unlock);
      Append_KV_Bool (Buffer, Length, "Enable_Mesh_Overrides", Cfg.Enable_Mesh_Overrides);
      Append_KV_Bool (Buffer, Length, "Enable_Audio_Swaps", Cfg.Enable_Audio_Swaps);
      Append_KV_Bool (Buffer, Length, "Enable_FPS_Unlock", Cfg.Enable_FPS_Unlock);
      Append_KV_Nat  (Buffer, Length, "Target_FPS", Cfg.Target_FPS);
      Append_KV_Bool (Buffer, Length, "Enable_Cloth_Stabilize", Cfg.Enable_Cloth_Stabilize);
      Append_KV_Bool (Buffer, Length, "Enable_Gyro_Aiming", Cfg.Enable_Gyro_Aiming);
      Append_KV_Nat  (Buffer, Length, "Gyro_Sensitivity_Pct", Cfg.Gyro_Sensitivity_Pct);
      Append_KV_Bool (Buffer, Length, "Gyro_Invert_Y", Cfg.Gyro_Invert_Y);
      Append_KV_Bool (Buffer, Length, "Gyro_Require_Aim", Cfg.Gyro_Require_Aim);
      Append_Str (Buffer, Length, "HUD_Mode=");
      case Cfg.HUD_Mode is
         when HUD_Vanilla        => Append_Line (Buffer, Length, "Vanilla");
         when HUD_Minimalist     => Append_Line (Buffer, Length, "Minimalist");
         when HUD_Immersive_Zero => Append_Line (Buffer, Length, "Immersive_Zero");
      end case;
      Append_Str (Buffer, Length, "Spirit_Radio_Mode=");
      case Cfg.Spirit_Radio_Mode is
         when Radio_Off               => Append_Line (Buffer, Length, "Off");
         when Radio_Voices_Wii_Remote => Append_Line (Buffer, Length, "Voices_Wii_Remote");
         when Radio_Full_Telephone    => Append_Line (Buffer, Length, "Full_Telephone");
      end case;
      Append_KV_Bool (Buffer, Length, "Enable_Nightmare_Unlock", Cfg.Enable_Nightmare_Unlock);

      Append_Line (Buffer, Length, "[HDR_Shadows]");
      Append_KV_Bool (Buffer, Length, "Enable_HDR_PostFX_Hook", Cfg.Enable_HDR_PostFX_Hook);
      Append_KV_Bool (Buffer, Length, "Fix_HDR_Adaptation_FPS", Cfg.Fix_HDR_Adaptation_FPS);
      Append_KV_Bool (Buffer, Length, "Native_FXAA_Off", Cfg.Native_FXAA_Off);
      Append_KV_Bool (Buffer, Length, "Disable_Film_Grain", Cfg.Disable_Film_Grain);
      Append_KV_Bool (Buffer, Length, "Disable_Vignette", Cfg.Disable_Vignette);
      Append_KV_Bool (Buffer, Length, "Disable_DOF", Cfg.Disable_DOF);
      Append_KV_Bool (Buffer, Length, "Disable_Frameskip_FX", Cfg.Disable_Frameskip_FX);
      Append_KV_Nat  (Buffer, Length, "HDR_Exposure_Scale_Pct", Cfg.HDR_Exposure_Scale_Pct);
      Append_KV_Nat  (Buffer, Length, "HDR_Bloom_Scale_Pct", Cfg.HDR_Bloom_Scale_Pct);
      Append_KV_Nat  (Buffer, Length, "HDR_Darkness_Scale_Pct", Cfg.HDR_Darkness_Scale_Pct);
      Append_KV_Nat  (Buffer, Length, "HDR_Adapt_Speed_Pct", Cfg.HDR_Adapt_Speed_Pct);
      Append_Str (Buffer, Length, "Shadow_Quality_Tier=");
      case Cfg.Shadow_Quality_Tier is
         when Shadow_Vanilla  => Append_Line (Buffer, Length, "Vanilla");
         when Shadow_Enhanced => Append_Line (Buffer, Length, "Enhanced");
         when Shadow_Ultra    => Append_Line (Buffer, Length, "Ultra");
      end case;
      Append_KV_Bool (Buffer, Length, "Log_Shadow_Allocs", Cfg.Log_Shadow_Allocs);
      Append_KV_Nat  (Buffer, Length, "Render_Scale_Pct", Cfg.Render_Scale_Pct);

      Append_Line (Buffer, Length, "[Telemetry_Dev]");
      Append_KV_Bool (Buffer, Length, "Enable_Telemetry", Cfg.Enable_Telemetry);
      Append_Str (Buffer, Length, "Telemetry_Dir=");
      Append_Line (Buffer, Length, To_String (Cfg.Telemetry_Dir));
      Append_KV_Nat  (Buffer, Length, "Telemetry_Sample_Ms", Cfg.Telemetry_Sample_Ms);
      Append_KV_Bool (Buffer, Length, "Enable_Dev_Hotkeys", Cfg.Enable_Dev_Hotkeys);
   end Serialize_INI;

end Lunar_Config;
