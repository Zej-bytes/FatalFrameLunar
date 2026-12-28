pragma SPARK_Mode (On);

with Interfaces;  use Interfaces;
with Lunar_Types; use Lunar_Types;

package Lunar_Audio_DSP is

   --  Fixed-point Q24 audio DSP types for deterministic, proof-friendly,
   --  overflow-free real-time XAudio2 XAPO processing (zero NaN/Inf risk).
   type Fixed_Sample is range -33_554_432 .. 33_554_431; --  [-2.0, +2.0) in Q24
   subtype Unit_Sample is Fixed_Sample range -16_777_216 .. 16_777_216;
   subtype Coeff_Q24   is Integer range -67_108_864 .. 67_108_864;

   Q24_One : constant := 16_777_216; --  2**24

   --  2nd-order Biquad Low-Shelf state (Direct Form II Transposed, per channel)
   type Biquad_Coeffs is record
      B0 : Coeff_Q24 := Q24_One;
      B1 : Coeff_Q24 := 0;
      B2 : Coeff_Q24 := 0;
      A1 : Coeff_Q24 := 0;
      A2 : Coeff_Q24 := 0;
   end record;

   --  Jury stability triangle for denominator 1 + A1*z^-1 + A2*z^-2 (poles |z| < 1).
   function Is_Stable_Biquad (C : Biquad_Coeffs) return Boolean is
     (abs C.A2 < Q24_One and then abs C.A1 < Q24_One + C.A2)
     with Global => null;

   subtype Stable_Biquad_Coeffs is Biquad_Coeffs
     with Dynamic_Predicate => Is_Stable_Biquad (Stable_Biquad_Coeffs);

   type Biquad_State is record
      Z1 : Fixed_Sample := 0;
      Z2 : Fixed_Sample := 0;
   end record;

   --  Validated XAudio2FX Reverb scaled values (integer tenths / millibars)
   subtype Reverb_Wet_Dry_Tenths is Natural range 0 .. 1000;   --  0.0 .. 100.0 %
   subtype Reverb_Decay_Millis   is Positive range 100 .. 20_000; -- 0.1 .. 20.0 s

   type Scaled_Reverb_Params is record
      Wet_Dry_Tenths : Reverb_Wet_Dry_Tenths := 500;
      Decay_Millis   : Reverb_Decay_Millis   := 1000;
   end record;

   --  Compute stable low-shelf coefficients for 48 kHz or 96 kHz mastering voice.
   subtype Audio_Sample_Rate_Hz is Positive range 22_050 .. 192_000;

   function Design_Low_Shelf
     (Freq_Hz        : Sub_Bass_Freq_Hz;
      Gain_Tenths    : Sub_Bass_Gain_Tenth_dB;
      Sample_Rate_Hz : Audio_Sample_Rate_Hz := 48_000) return Biquad_Coeffs
     with Global => null,
          Post   => Design_Low_Shelf'Result in Stable_Biquad_Coeffs;

   function Design_Low_Shelf_48k
     (Freq_Hz     : Sub_Bass_Freq_Hz;
      Gain_Tenths : Sub_Bass_Gain_Tenth_dB) return Biquad_Coeffs
     with Global => null,
          Post   => Design_Low_Shelf_48k'Result in Stable_Biquad_Coeffs;

   --  Hard/soft clamp any Q24 sample strictly into [-1.0, +1.0] (Q24).
   function Soft_Limit (X : Fixed_Sample) return Unit_Sample
     with Global => null,
          Post   => Soft_Limit'Result in -Q24_One .. Q24_One;

   --  Process one mono sample through the low-shelf biquad + soft limiter.
   procedure Process_Low_Shelf_Sample
     (Coeffs : Biquad_Coeffs;
      State  : in out Biquad_State;
      Input  : Unit_Sample;
      Output : out Unit_Sample)
     with Global  => null,
          Depends => ((State, Output) => (Coeffs, State, Input));

   --  Stereo binaural crossfeed (subtle ILD blending for headphone fatigue relief).
   procedure Process_Binaural_Crossfeed
     (Left_In       : Unit_Sample;
      Right_In      : Unit_Sample;
      Crossfeed_Pct : Small_Percent;
      Left_Out      : out Unit_Sample;
      Right_Out     : out Unit_Sample)
     with Global  => null,
          Depends => ((Left_Out, Right_Out) => (Left_In, Right_In, Crossfeed_Pct));

   --  Scale XAudio2FX Reverb wet/dry and decay safely within legal API bounds.
   function Scale_Reverb
     (Base_Wet_Tenths : Reverb_Wet_Dry_Tenths;
      Base_Decay_Ms   : Reverb_Decay_Millis;
      Wet_Scale_Pct   : Percent_Range;
      Decay_Scale_Pct : Percent_Range) return Scaled_Reverb_Params
     with Global => null;

   --  #17 Wii-Style "Spirit Radio / Telephone" band-pass state (380 Hz - 2.8 kHz)
   type Spirit_Radio_State is record
      Prev_In : Unit_Sample  := 0;
      HP_Out  : Fixed_Sample := 0;
      LP_Out  : Fixed_Sample := 0;
   end record;

   --  Processes one mono sample through the cascaded 380 Hz HPF + 2.8 kHz LPF
   --  + warm speaker-cone soft-clipper at 48 kHz (zero DC pass-through).
   procedure Process_Spirit_Radio_Sample
     (State  : in out Spirit_Radio_State;
      Input  : Unit_Sample;
      Output : out Unit_Sample)
     with Global  => null,
          Depends => ((State, Output) => (State, Input));

   --  #23 Reactive Horror Audio (Room-Adaptive Reverb + Ghost Proximity / Blossoming)
   subtype Tension_Level is Natural range 0 .. 1000;

   type Acoustic_Room_Class is
     (Acoustic_Normal,
      Acoustic_Tight,
      Acoustic_Grand_Hall,
      Acoustic_Subterranean);

   type Reactive_Reverb_Scales is record
      Wet_Scale_Pct   : Percent_Range := 100;
      Decay_Scale_Pct : Percent_Range := 100;
   end record;

   --  Classify a retail Room ID (R101..R902) into its architectural acoustic profile.
   function Classify_Room_Acoustics (Room_ID : Unsigned_32) return Acoustic_Room_Class
     with Global => null;

   --  Compute instantaneous dread tension (0..1000) from nearest living combat ghost
   --  distance (cm), Blossoming ("Saku") state, and user reactive intensity %.
   function Compute_Ghost_Tension
     (Nearest_Dist_Cm : Natural;
      Any_Blossoming  : Boolean;
      Intensity_Pct   : Reactive_Audio_Range) return Tension_Level
     with Global => null;

   --  Smoothly slew Current tension toward Target by at most Max_Step per buffer.
   function Slew_Tension
     (Current  : Tension_Level;
      Target   : Tension_Level;
      Max_Step : Positive) return Tension_Level
     with Global => null;

   --  Escalate #9 sub-bass gain smoothly with ghost tension (capped safely <= +12.0 dB).
   function Compute_Reactive_Sub_Bass_Gain
     (Base_Gain : Sub_Bass_Gain_Tenth_dB;
      Tension   : Tension_Level) return Sub_Bass_Gain_Tenth_dB
     with Global => null;

   --  Combine base #9 reverb sliders with room acoustic class and ghost tension.
   function Compute_Reactive_Reverb_Scales
     (Base_Wet     : Percent_Range;
      Base_Decay   : Percent_Range;
      Room_Class   : Acoustic_Room_Class;
      Enable_Room  : Boolean;
      Tension      : Tension_Level;
      Enable_Ghost : Boolean) return Reactive_Reverb_Scales
     with Global => null;

   --  Subtly tighten #8 binaural crossfeed during peak dread tension.
   function Compute_Reactive_Crossfeed
     (Base_Pct : Small_Percent;
      Tension  : Tension_Level) return Small_Percent
     with Global => null;

   --  Dry/wet blend helper for #17 proximity Spirit Radio bleed (0 = dry, 1000 = full).
   function Blend_Spirit_Radio_Sample
     (Dry        : Unit_Sample;
      Radio      : Unit_Sample;
      Mix_0_1000 : Tension_Level) return Unit_Sample
     with Global => null;

   --  #9 / #23 Unconditionally BIBO-stable 4-line Hadamard FDN Room Reverb
   --  (A = 0.5 * H_4 * diag(g_i) with max |g_i| <= 0.86 < 1.0 + HF damping).
   FDN_Max_Delay_0 : constant := 2377;
   FDN_Max_Delay_1 : constant := 3119;
   FDN_Max_Delay_2 : constant := 3967;
   FDN_Max_Delay_3 : constant := 4817;

   type FDN_Buf_0 is array (Natural range 0 .. FDN_Max_Delay_0 - 1) of Unit_Sample;
   type FDN_Buf_1 is array (Natural range 0 .. FDN_Max_Delay_1 - 1) of Unit_Sample;
   type FDN_Buf_2 is array (Natural range 0 .. FDN_Max_Delay_2 - 1) of Unit_Sample;
   type FDN_Buf_3 is array (Natural range 0 .. FDN_Max_Delay_3 - 1) of Unit_Sample;

   type FDN_Reverb_State is record
      D0   : FDN_Buf_0 := [others => 0];
      D1   : FDN_Buf_1 := [others => 0];
      D2   : FDN_Buf_2 := [others => 0];
      D3   : FDN_Buf_3 := [others => 0];
      Idx0 : Natural range 0 .. FDN_Max_Delay_0 - 1 := 0;
      Idx1 : Natural range 0 .. FDN_Max_Delay_1 - 1 := 0;
      Idx2 : Natural range 0 .. FDN_Max_Delay_2 - 1 := 0;
      Idx3 : Natural range 0 .. FDN_Max_Delay_3 - 1 := 0;
      LP0  : Fixed_Sample := 0;
      LP1  : Fixed_Sample := 0;
      LP2  : Fixed_Sample := 0;
      LP3  : Fixed_Sample := 0;
   end record;

   subtype FDN_Feedback_Q10 is Natural range 450 .. 860; --  0.45 .. 0.86 (< 1.0)
   subtype FDN_Damp_Q10     is Natural range 200 .. 700; --  HF absorption factor
   subtype FDN_Wet_Q10      is Natural range 0 .. 380;   --  0% .. 38% wet blend

   type FDN_Reverb_Params is record
      Feedback_Q10 : FDN_Feedback_Q10 := 680;
      Damp_Q10     : FDN_Damp_Q10     := 450;
      Wet_Q10      : FDN_Wet_Q10      := 0;
   end record;

   function Compute_FDN_Reverb_Params
     (Room_Class      : Acoustic_Room_Class;
      Enable_Room     : Boolean;
      Tension         : Tension_Level;
      Enable_Ghost    : Boolean;
      Enable_Reverb   : Boolean;
      Wet_Scale_Pct   : Percent_Range;
      Decay_Scale_Pct : Percent_Range) return FDN_Reverb_Params
     with Global => null;

   procedure Process_FDN_Reverb_Stereo
     (State     : in out FDN_Reverb_State;
      Params    : FDN_Reverb_Params;
      Is_96k    : Boolean;
      Left_In   : Unit_Sample;
      Right_In  : Unit_Sample;
      Left_Out  : out Unit_Sample;
      Right_Out : out Unit_Sample)
     with Global  => null,
          Depends => (State     =>+ (Params, Is_96k, Left_In, Right_In),
                      Left_Out  => (State, Params, Is_96k, Left_In),
                      Right_Out => (State, Params, Is_96k, Right_In));

   --  #24 2x-Oversampled Q24 Hi-Fi Clarity Harmonic Exciter (restores upper
   --  harmonics on 10-17 kHz Wii-era MS-ADPCM SFX without aliasing or DC drift).
   type Exciter_State is record
      Prev_In    : Unit_Sample  := 0;
      HP_In      : Fixed_Sample := 0;
      Prev_HP    : Fixed_Sample := 0;
      Prev_Shape : Fixed_Sample := 0;
      DC_Block   : Fixed_Sample := 0;
   end record;

   procedure Process_Exciter_Sample
     (State       : in out Exciter_State;
      Exciter_Pct : Small_Percent;
      Is_96k      : Boolean;
      Input       : Unit_Sample;
      Output      : out Unit_Sample)
     with Global  => null,
          Depends => (State  =>+ (Is_96k, Input),
                      Output => (State, Exciter_Pct, Is_96k, Input));

end Lunar_Audio_DSP;
