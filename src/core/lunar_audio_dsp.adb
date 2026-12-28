pragma SPARK_Mode (On);

package body Lunar_Audio_DSP is

   function Clamp_Fixed (V : Integer_64) return Fixed_Sample is
   begin
      if V > Integer_64 (Fixed_Sample'Last) then
         return Fixed_Sample'Last;
      elsif V < Integer_64 (Fixed_Sample'First) then
         return Fixed_Sample'First;
      else
         return Fixed_Sample (V);
      end if;
   end Clamp_Fixed;

   function Mul_Q24 (A : Coeff_Q24; B : Fixed_Sample) return Integer_64 is
     ((Integer_64 (A) * Integer_64 (B)) / Integer_64 (Q24_One));

   function Design_Low_Shelf
     (Freq_Hz        : Sub_Bass_Freq_Hz;
      Gain_Tenths    : Sub_Bass_Gain_Tenth_dB;
      Sample_Rate_Hz : Audio_Sample_Rate_Hz := 48_000) return Biquad_Coeffs
   is
      --  First-order low-shelf embedded cleanly in a 2nd-order biquad, scaled
      --  to exact Sample_Rate_Hz (48 kHz / 96 kHz) with widened shelf knee
      --  (1.5x corner multiplier so headphones & desktop speakers feel clear
      --  low-bass warmth and dread rumble, not only sub-50 Hz subwoofers).
      --  alpha = 2 * pi * (1.5 * f) / fs = (f * 158_040_000) / fs in Q24
      Raw_Alpha : constant Integer_64 :=
        (Integer_64 (Freq_Hz) * 158_040_000) / Integer_64 (Sample_Rate_Hz);
      Alpha_Q24 : constant Integer_64 :=
        (if Raw_Alpha < 10_000 then 10_000
         elsif Raw_Alpha > 4_000_000 then 4_000_000
         else Raw_Alpha);
      --  Linear gain G in Q24 for 0.0 .. +12.0 dB (piecewise exact lookup + interp)
      type Gain_LUT is array (Natural range 0 .. 12) of Integer_64;
      LUT : constant Gain_LUT :=
        [0  => 16_777_216, --  1.000
         1  => 18_824_332, --  1.122
         2  => 21_121_417, --  1.259
         3  => 23_698_607, --  1.413
         4  => 26_590_204, --  1.585
         5  => 29_834_636, --  1.778
         6  => 33_474_972, --  1.995
         7  => 37_559_371, --  2.239
         8  => 42_142_136, --  2.512
         9  => 47_284_072, --  2.818
         10 => 53_053_409, --  3.162
         11 => 59_526_562, --  3.548
         12 => 66_789_880]; -- 3.981

      Whole_dB : constant Natural := Gain_Tenths / 10;
      Frac     : constant Natural := Gain_Tenths mod 10;
      G_Q24    : Integer_64;
   begin
      if Gain_Tenths = 0 then
         return (B0 => Q24_One, B1 => 0, B2 => 0, A1 => 0, A2 => 0);
      end if;

      if Whole_dB >= 12 then
         G_Q24 := LUT (12);
      else
         G_Q24 := LUT (Whole_dB)
                  + ((LUT (Whole_dB + 1) - LUT (Whole_dB)) * Integer_64 (Frac)) / 10;
      end if;

      declare
         One_Minus_A : constant Integer_64 := Integer_64 (Q24_One) - Alpha_Q24;
         Delta_G     : constant Integer_64 := G_Q24 - Integer_64 (Q24_One);
         B0_Val      : constant Integer_64 :=
           Integer_64 (Q24_One) + (Delta_G * Alpha_Q24) / Integer_64 (Q24_One);
      begin
         return
           (B0 => Coeff_Q24 (B0_Val),
            B1 => Coeff_Q24 (-One_Minus_A),
            B2 => 0,
            A1 => Coeff_Q24 (-One_Minus_A),
            A2 => 0);
      end;
   end Design_Low_Shelf;

   function Design_Low_Shelf_48k
     (Freq_Hz     : Sub_Bass_Freq_Hz;
      Gain_Tenths : Sub_Bass_Gain_Tenth_dB) return Biquad_Coeffs
   is (Design_Low_Shelf (Freq_Hz, Gain_Tenths, 48_000));

   function Soft_Limit (X : Fixed_Sample) return Unit_Sample is
      --  Smooth soft-knee limiter above 0.875 (14,680,064) with strict [-1, 1] bound.
      Knee : constant Fixed_Sample := 14_680_064; --  0.875 * Q24_One
      Room : constant Integer_64   := Integer_64 (Q24_One) - Integer_64 (Knee);
   begin
      if X > Knee then
         declare
            Over   : constant Integer_64 := Integer_64 (X) - Integer_64 (Knee);
            Scaled : constant Integer_64 := (Over * Room) / (Over + Room);
            Res    : constant Integer_64 := Integer_64 (Knee) + Scaled;
         begin
            if Res > Integer_64 (Q24_One) then
               return Q24_One;
            else
               return Unit_Sample (Res);
            end if;
         end;
      elsif X < -Knee then
         declare
            Over   : constant Integer_64 := Integer_64 (-X) - Integer_64 (Knee);
            Scaled : constant Integer_64 := (Over * Room) / (Over + Room);
            Res    : constant Integer_64 := -(Integer_64 (Knee) + Scaled);
         begin
            if Res < -Integer_64 (Q24_One) then
               return -Q24_One;
            else
               return Unit_Sample (Res);
            end if;
         end;
      else
         return X;
      end if;
   end Soft_Limit;

   procedure Process_Low_Shelf_Sample
     (Coeffs : Biquad_Coeffs;
      State  : in out Biquad_State;
      Input  : Unit_Sample;
      Output : out Unit_Sample)
   is
      Y_Raw : constant Integer_64 :=
        Mul_Q24 (Coeffs.B0, Input) + Integer_64 (State.Z1);
      Y_Clp : constant Fixed_Sample := Clamp_Fixed (Y_Raw);
      New_Z1 : constant Integer_64 :=
        Mul_Q24 (Coeffs.B1, Input)
        - Mul_Q24 (Coeffs.A1, Y_Clp)
        + Integer_64 (State.Z2);
      New_Z2 : constant Integer_64 :=
        Mul_Q24 (Coeffs.B2, Input) - Mul_Q24 (Coeffs.A2, Y_Clp);
   begin
      State.Z1 := Clamp_Fixed (New_Z1);
      State.Z2 := Clamp_Fixed (New_Z2);
      Output   := Soft_Limit (Y_Clp);
   end Process_Low_Shelf_Sample;

   procedure Process_Binaural_Crossfeed
     (Left_In       : Unit_Sample;
      Right_In      : Unit_Sample;
      Crossfeed_Pct : Small_Percent;
      Left_Out      : out Unit_Sample;
      Right_Out     : out Unit_Sample)
   is
      --  Crossfeed up to 35% of opposite channel (normalized so energy stays <= 1.0)
      Blend : constant Integer_64 := Integer_64 (Crossfeed_Pct) * 35 / 100;
      Main  : constant Integer_64 := 100 - Blend;
      L_Mix : constant Integer_64 :=
        (Integer_64 (Left_In) * Main + Integer_64 (Right_In) * Blend) / 100;
      R_Mix : constant Integer_64 :=
        (Integer_64 (Right_In) * Main + Integer_64 (Left_In) * Blend) / 100;
   begin
      Left_Out  := Soft_Limit (Clamp_Fixed (L_Mix));
      Right_Out := Soft_Limit (Clamp_Fixed (R_Mix));
   end Process_Binaural_Crossfeed;

   function Scale_Reverb
     (Base_Wet_Tenths : Reverb_Wet_Dry_Tenths;
      Base_Decay_Ms   : Reverb_Decay_Millis;
      Wet_Scale_Pct   : Percent_Range;
      Decay_Scale_Pct : Percent_Range) return Scaled_Reverb_Params
   is
      Raw_Wet : constant Natural := (Base_Wet_Tenths * Wet_Scale_Pct) / 100;
      Raw_Dec : constant Natural := (Base_Decay_Ms * Decay_Scale_Pct) / 100;
      Out_Wet : Reverb_Wet_Dry_Tenths;
      Out_Dec : Reverb_Decay_Millis;
   begin
      if Raw_Wet > Reverb_Wet_Dry_Tenths'Last then
         Out_Wet := Reverb_Wet_Dry_Tenths'Last;
      else
         Out_Wet := Raw_Wet;
      end if;

      if Raw_Dec < Reverb_Decay_Millis'First then
         Out_Dec := Reverb_Decay_Millis'First;
      elsif Raw_Dec > Reverb_Decay_Millis'Last then
         Out_Dec := Reverb_Decay_Millis'Last;
      else
         Out_Dec := Raw_Dec;
      end if;

      return (Wet_Dry_Tenths => Out_Wet, Decay_Millis => Out_Dec);
   end Scale_Reverb;

   procedure Process_Spirit_Radio_Sample
     (State  : in out Spirit_Radio_State;
      Input  : Unit_Sample;
      Output : out Unit_Sample)
   is
      --  48 kHz cascaded telephone / Wii Remote speaker filter:
      --  HPF (~380 Hz): coeff = 0.952 (15_971_910 / Q24_One) -> exact DC rejection
      --  LPF (~2.8 kHz): alpha = 0.268 (4_496_294 / Q24_One) -> rolls off highs
      HP_Coeff : constant Integer_64 := 15_971_910;
      LP_Alpha : constant Integer_64 := 4_496_294;
      Diff_In  : constant Integer_64 := Integer_64 (Input) - Integer_64 (State.Prev_In);
      HP_Sum   : constant Integer_64 := Integer_64 (State.HP_Out) + Diff_In;
      HP_New   : constant Fixed_Sample :=
        Clamp_Fixed ((HP_Sum * HP_Coeff) / Integer_64 (Q24_One));
      LP_Diff  : constant Integer_64 := Integer_64 (HP_New) - Integer_64 (State.LP_Out);
      LP_New   : constant Fixed_Sample :=
        Clamp_Fixed (Integer_64 (State.LP_Out) + (LP_Diff * LP_Alpha) / Integer_64 (Q24_One));
      Driven   : constant Fixed_Sample :=
        Clamp_Fixed ((Integer_64 (LP_New) * 135) / 100);
   begin
      State.Prev_In := Input;
      State.HP_Out  := HP_New;
      State.LP_Out  := LP_New;
      Output        := Soft_Limit (Driven);
   end Process_Spirit_Radio_Sample;

   function Classify_Room_Acoustics (Room_ID : Unsigned_32) return Acoustic_Room_Class is
   begin
      if Room_ID = 0 then
         return Acoustic_Normal;
      end if;

      --  Subterranean, stone caverns, B1F/B2F basements, Primeval Passage,
      --  Temple of the Lunar Eclipse, and Cape Tsukiyomi Lighthouse / Lunar Shrine
      if Room_ID in 170 .. 174
        or else Room_ID in 211 .. 214
        or else Room_ID = 250
        or else Room_ID = 307
        or else Room_ID = 315
        or else Room_ID in 319 .. 332
        or else Room_ID in 501 .. 513
      then
         return Acoustic_Subterranean;
      end if;

      --  Grand lobbies, courtyards, multi-floor shafts, and wide halls
      if Room_ID = 132
        or else Room_ID = 161
        or else Room_ID = 201
        or else Room_ID = 202
        or else Room_ID = 207
        or else Room_ID = 208
        or else Room_ID = 216
        or else Room_ID = 236
        or else Room_ID = 251
        or else Room_ID = 301
        or else Room_ID = 310
      then
         return Acoustic_Grand_Hall;
      end if;

      --  Tight patient wards, offices, storage rooms, and upper corridors
      if Room_ID in 101 .. 131
        or else Room_ID in 162 .. 164
        or else Room_ID in 217 .. 235
        or else Room_ID in 237 .. 246
        or else Room_ID in 302 .. 304
        or else Room_ID in 311 .. 313
      then
         return Acoustic_Tight;
      end if;

      return Acoustic_Normal;
   end Classify_Room_Acoustics;

   function Compute_Ghost_Tension
     (Nearest_Dist_Cm : Natural;
      Any_Blossoming  : Boolean;
      Intensity_Pct   : Reactive_Audio_Range) return Tension_Level
   is
      Base   : Natural;
      Scaled : Natural;
   begin
      if Intensity_Pct = 0 then
         return 0;
      end if;

      if Nearest_Dist_Cm <= 150 then
         Base := 650;
      elsif Nearest_Dist_Cm < 1400 then
         Base := ((1400 - Nearest_Dist_Cm) * 650) / 1250;
      else
         Base := 0;
      end if;

      pragma Assert (Base <= 650);
      if Any_Blossoming then
         Base := Base + 350;
      end if;

      Scaled := (Base * Intensity_Pct) / 100;
      if Scaled > Tension_Level'Last then
         return Tension_Level'Last;
      else
         return Scaled;
      end if;
   end Compute_Ghost_Tension;

   function Slew_Tension
     (Current  : Tension_Level;
      Target   : Tension_Level;
      Max_Step : Positive) return Tension_Level
   is
   begin
      if Target > Current then
         if Target - Current > Max_Step then
            return Current + Max_Step;
         else
            return Target;
         end if;
      elsif Current > Target then
         if Current - Target > Max_Step then
            return Current - Max_Step;
         else
            return Target;
         end if;
      else
         return Current;
      end if;
   end Slew_Tension;

   function Compute_Reactive_Sub_Bass_Gain
     (Base_Gain : Sub_Bass_Gain_Tenth_dB;
      Tension   : Tension_Level) return Sub_Bass_Gain_Tenth_dB
   is
      Boost : constant Natural := (Tension * 45) / 1000; --  up to +4.5 dB surge
      Total : constant Natural := Base_Gain + Boost;
   begin
      if Total > Sub_Bass_Gain_Tenth_dB'Last then
         return Sub_Bass_Gain_Tenth_dB'Last;
      else
         return Total;
      end if;
   end Compute_Reactive_Sub_Bass_Gain;

   function Compute_Reactive_Reverb_Scales
     (Base_Wet     : Percent_Range;
      Base_Decay   : Percent_Range;
      Room_Class   : Acoustic_Room_Class;
      Enable_Room  : Boolean;
      Tension      : Tension_Level;
      Enable_Ghost : Boolean) return Reactive_Reverb_Scales
   is
      Room_Wet_Pct   : Natural := 100;
      Room_Decay_Pct : Natural := 100;
      W              : Natural := Base_Wet;
      D              : Natural := Base_Decay;
   begin
      if Enable_Room then
         case Room_Class is
            when Acoustic_Normal =>
               Room_Wet_Pct   := 100;
               Room_Decay_Pct := 100;
            when Acoustic_Tight =>
               Room_Wet_Pct   := 92;
               Room_Decay_Pct := 82;
            when Acoustic_Grand_Hall =>
               Room_Wet_Pct   := 115;
               Room_Decay_Pct := 122;
            when Acoustic_Subterranean =>
               Room_Wet_Pct   := 128;
               Room_Decay_Pct := 142;
         end case;
      end if;

      W := (W * Room_Wet_Pct) / 100;
      D := (D * Room_Decay_Pct) / 100;

      if Enable_Ghost and then Tension > 0 then
         W := W + (Tension * 30) / 1000; --  up to +30% wet bloom under dread
         D := D + (Tension * 35) / 1000; --  up to +35% tail elongation
      end if;

      if W > Percent_Range'Last then
         W := Percent_Range'Last;
      end if;
      if D > Percent_Range'Last then
         D := Percent_Range'Last;
      end if;

      return (Wet_Scale_Pct => W, Decay_Scale_Pct => D);
   end Compute_Reactive_Reverb_Scales;

   function Compute_Reactive_Crossfeed
     (Base_Pct : Small_Percent;
      Tension  : Tension_Level) return Small_Percent
   is
      Delta_Pct : constant Natural := (Tension * 20) / 1000; --  up to +20% intimacy
      Total     : constant Natural := Base_Pct + Delta_Pct;
   begin
      if Total > Small_Percent'Last then
         return Small_Percent'Last;
      else
         return Total;
      end if;
   end Compute_Reactive_Crossfeed;

   function Blend_Spirit_Radio_Sample
     (Dry        : Unit_Sample;
      Radio      : Unit_Sample;
      Mix_0_1000 : Tension_Level) return Unit_Sample
   is
      Dry_W : constant Integer_64 := Integer_64 (1000 - Mix_0_1000);
      Wet_W : constant Integer_64 := Integer_64 (Mix_0_1000);
      Sum   : constant Integer_64 :=
        (Integer_64 (Dry) * Dry_W + Integer_64 (Radio) * Wet_W) / 1000;
   begin
      return Soft_Limit (Clamp_Fixed (Sum));
   end Blend_Spirit_Radio_Sample;

   function Compute_FDN_Reverb_Params
     (Room_Class      : Acoustic_Room_Class;
      Enable_Room     : Boolean;
      Tension         : Tension_Level;
      Enable_Ghost    : Boolean;
      Enable_Reverb   : Boolean;
      Wet_Scale_Pct   : Percent_Range;
      Decay_Scale_Pct : Percent_Range) return FDN_Reverb_Params
   is
      Base_Wet   : Natural := 120; --  12% balanced horror reverb
      Base_FB    : Natural := 660; --  0.66 feedback gain
      Base_Damp  : Natural := 450; --  warm wood/plaster HF absorption
      Wet_Val    : Natural;
      FB_Val     : Natural;
   begin
      if not Enable_Reverb and then not Enable_Room then
         return (Feedback_Q10 => 500, Damp_Q10 => 450, Wet_Q10 => 0);
      end if;

      if Enable_Room then
         case Room_Class is
            when Acoustic_Normal =>
               Base_Wet  := 120;
               Base_FB   := 660;
               Base_Damp := 450;
            when Acoustic_Tight =>
               Base_Wet  := 85;
               Base_FB   := 560;
               Base_Damp := 560;
            when Acoustic_Grand_Hall =>
               Base_Wet  := 165;
               Base_FB   := 740;
               Base_Damp := 380;
            when Acoustic_Subterranean =>
               Base_Wet  := 220;
               Base_FB   := 810;
               Base_Damp := 300;
         end case;
      end if;

      if Enable_Reverb then
         Wet_Val := (Base_Wet * Wet_Scale_Pct) / 100;
         FB_Val  := 450 + ((Base_FB - 450) * Decay_Scale_Pct) / 100;
      else
         Wet_Val := Base_Wet;
         FB_Val  := Base_FB;
      end if;

      if Enable_Ghost and then Tension > 0 then
         Wet_Val := Wet_Val + (Tension * 80) / 1000;
         FB_Val  := FB_Val  + (Tension * 55) / 1000;
      end if;

      if Wet_Val > FDN_Wet_Q10'Last then
         Wet_Val := FDN_Wet_Q10'Last;
      end if;
      if FB_Val < FDN_Feedback_Q10'First then
         FB_Val := FDN_Feedback_Q10'First;
      elsif FB_Val > FDN_Feedback_Q10'Last then
         FB_Val := FDN_Feedback_Q10'Last;
      end if;

      return
        (Feedback_Q10 => FB_Val,
         Damp_Q10     => Base_Damp,
         Wet_Q10      => Wet_Val);
   end Compute_FDN_Reverb_Params;

   procedure Process_FDN_Reverb_Stereo
     (State     : in out FDN_Reverb_State;
      Params    : FDN_Reverb_Params;
      Is_96k    : Boolean;
      Left_In   : Unit_Sample;
      Right_In  : Unit_Sample;
      Left_Out  : out Unit_Sample;
      Right_Out : out Unit_Sample)
   is
      Len0 : constant Positive := (if Is_96k then 2377 else 1187);
      Len1 : constant Positive := (if Is_96k then 3119 else 1559);
      Len2 : constant Positive := (if Is_96k then 3967 else 1987);
      Len3 : constant Positive := (if Is_96k then 4817 else 2411);

      I0 : constant Natural := State.Idx0 mod Len0;
      I1 : constant Natural := State.Idx1 mod Len1;
      I2 : constant Natural := State.Idx2 mod Len2;
      I3 : constant Natural := State.Idx3 mod Len3;

      T0 : constant Integer_64 := Integer_64 (State.D0 (I0));
      T1 : constant Integer_64 := Integer_64 (State.D1 (I1));
      T2 : constant Integer_64 := Integer_64 (State.D2 (I2));
      T3 : constant Integer_64 := Integer_64 (State.D3 (I3));

      --  1-pole HF absorption low-pass inside each feedback line
      Damp : constant Integer_64 := Integer_64 (Params.Damp_Q10);
      Keep : constant Integer_64 := 1024 - Damp;
      F0   : constant Integer_64 := (T0 * Keep + Integer_64 (State.LP0) * Damp) / 1024;
      F1   : constant Integer_64 := (T1 * Keep + Integer_64 (State.LP1) * Damp) / 1024;
      F2   : constant Integer_64 := (T2 * Keep + Integer_64 (State.LP2) * Damp) / 1024;
      F3   : constant Integer_64 := (T3 * Keep + Integer_64 (State.LP3) * Damp) / 1024;

      --  Unitary 4x4 Hadamard mixing matrix (U = 0.5 * H_4, ||U||_2 = 1.0)
      H0 : constant Integer_64 := (F0 + F1 + F2 + F3) / 2;
      H1 : constant Integer_64 := (F0 - F1 + F2 - F3) / 2;
      H2 : constant Integer_64 := (F0 + F1 - F2 - F3) / 2;
      H3 : constant Integer_64 := (F0 - F1 - F2 + F3) / 2;

      FB   : constant Integer_64 := Integer_64 (Params.Feedback_Q10);
      In_L : constant Integer_64 := Integer_64 (Left_In) / 2;
      In_R : constant Integer_64 := Integer_64 (Right_In) / 2;

      W0 : constant Unit_Sample := Soft_Limit (Clamp_Fixed ((H0 * FB) / 1000 + In_L));
      W1 : constant Unit_Sample := Soft_Limit (Clamp_Fixed ((H1 * FB) / 1000 + In_R));
      W2 : constant Unit_Sample := Soft_Limit (Clamp_Fixed ((H2 * FB) / 1000 + In_L));
      W3 : constant Unit_Sample := Soft_Limit (Clamp_Fixed ((H3 * FB) / 1000 - In_R));

      Wet_L : constant Unit_Sample := Unit_Sample ((T0 + T2) / 2);
      Wet_R : constant Unit_Sample := Unit_Sample ((T1 + T3) / 2);
      Wet_W : constant Natural range 0 .. 380 := Params.Wet_Q10;
      Dry_W : constant Natural range 800 .. 1000 := 1000 - (Wet_W / 3);
      Out_L : constant Integer_64 :=
        (Integer_64 (Left_In) * Integer_64 (Dry_W)
         + Integer_64 (Wet_L) * Integer_64 (Wet_W)) / 1000;
      Out_R : constant Integer_64 :=
        (Integer_64 (Right_In) * Integer_64 (Dry_W)
         + Integer_64 (Wet_R) * Integer_64 (Wet_W)) / 1000;
   begin
      State.LP0 := Clamp_Fixed (F0);
      State.LP1 := Clamp_Fixed (F1);
      State.LP2 := Clamp_Fixed (F2);
      State.LP3 := Clamp_Fixed (F3);

      State.D0 (I0) := W0;
      State.D1 (I1) := W1;
      State.D2 (I2) := W2;
      State.D3 (I3) := W3;

      State.Idx0 := (I0 + 1) mod Len0;
      State.Idx1 := (I1 + 1) mod Len1;
      State.Idx2 := (I2 + 1) mod Len2;
      State.Idx3 := (I3 + 1) mod Len3;

      Left_Out  := Soft_Limit (Clamp_Fixed (Out_L));
      Right_Out := Soft_Limit (Clamp_Fixed (Out_R));
   end Process_FDN_Reverb_Stereo;

   function Shape_Exciter_Q24 (H : Fixed_Sample) return Fixed_Sample is
      --  Smooth asymmetric 2nd+3rd harmonic generator: y = h + 0.35*h^2 - 0.12*h^3
      --  Bounded on Unit_Sample; generates airy upper overtones on dull SFX.
      X   : constant Integer_64 := Integer_64 (Soft_Limit (H));
      X2  : constant Integer_64 := (X * X) / Integer_64 (Q24_One);
      X3  : constant Integer_64 := (X2 * X) / Integer_64 (Q24_One);
      Out_V : constant Integer_64 := X + (X2 * 35) / 100 - (X3 * 12) / 100;
   begin
      return Clamp_Fixed (Out_V);
   end Shape_Exciter_Q24;

   procedure Process_Exciter_Sample
     (State       : in out Exciter_State;
      Exciter_Pct : Small_Percent;
      Is_96k      : Boolean;
      Input       : Unit_Sample;
      Output      : out Unit_Sample)
   is
      --  1-pole HPF (~3.2 kHz): coeff 0.66 at 48 kHz, 0.81 at 96 kHz
      HP_Coeff : constant Integer_64 := (if Is_96k then 13_589_545 else 11_072_963);
      DC_Coeff : constant Integer_64 := (if Is_96k then 15_770_583 else 14_763_950);

      Diff_In  : constant Integer_64 := Integer_64 (Input) - Integer_64 (State.Prev_In);
      HP_New   : constant Fixed_Sample :=
        Clamp_Fixed (((Integer_64 (State.HP_In) + Diff_In) * HP_Coeff) / Integer_64 (Q24_One));

      --  2x oversampling: evaluate shaper at midpoint and current sample, then average
      Mid_HP   : constant Fixed_Sample :=
        Clamp_Fixed ((Integer_64 (State.Prev_HP) + Integer_64 (HP_New)) / 2);
      Sh_Mid   : constant Fixed_Sample := Shape_Exciter_Q24 (Mid_HP);
      Sh_Cur   : constant Fixed_Sample := Shape_Exciter_Q24 (HP_New);
      Sh_Avg   : constant Fixed_Sample :=
        Clamp_Fixed ((Integer_64 (Sh_Mid) + Integer_64 (Sh_Cur)) / 2);

      --  Extract ONLY the newly generated upper harmonics (subtract fundamental HP_New)
      --  and DC-block so even-order x^2 never introduces any DC offset.
      Raw_Harm : constant Fixed_Sample :=
        Clamp_Fixed (Integer_64 (Sh_Avg) - Integer_64 (HP_New));
      DC_Diff  : constant Integer_64 := Integer_64 (Raw_Harm) - Integer_64 (State.Prev_Shape);
      Harm_AC  : constant Fixed_Sample :=
        Clamp_Fixed (((Integer_64 (State.DC_Block) + DC_Diff) * DC_Coeff) / Integer_64 (Q24_One));

      --  Blend crispness + synthesized upper harmonics cleanly (0..100%)
      Mix_Gain : constant Integer_64 := Integer_64 (Exciter_Pct);
      Air_Add  : constant Integer_64 :=
        (Integer_64 (Harm_AC) * Mix_Gain * 22 + Integer_64 (HP_New) * Mix_Gain * 3) / 1000;
      Out_Raw  : constant Integer_64 := Integer_64 (Input) + Air_Add;
   begin
      State.Prev_In    := Input;
      State.HP_In      := HP_New;
      State.Prev_HP    := HP_New;
      State.Prev_Shape := Raw_Harm;
      State.DC_Block   := Harm_AC;
      Output           := Soft_Limit (Clamp_Fixed (Out_Raw));
   end Process_Exciter_Sample;

end Lunar_Audio_DSP;
