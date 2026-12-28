with Ada.Text_IO;    use Ada.Text_IO;
with Interfaces;     use Interfaces;
with Lunar_Types;    use Lunar_Types;
with Lunar_Config;   use Lunar_Config;
with Lunar_VFS_Core; use Lunar_VFS_Core;
with Lunar_KSLT_Core; use Lunar_KSLT_Core;
with Lunar_Audio_DSP; use Lunar_Audio_DSP;
with Lunar_XML_Core;  use Lunar_XML_Core;
with Lunar_AI_Core;   use Lunar_AI_Core;
with Lunar_GMPK_Core; use Lunar_GMPK_Core;
with Lunar_KTSR_Core; use Lunar_KTSR_Core;
with Lunar_FPS_Core;       use Lunar_FPS_Core;
with Lunar_Gyro_Core;      use Lunar_Gyro_Core;
with Lunar_HDR_Core;       use Lunar_HDR_Core;
with Lunar_Telemetry_Core; use Lunar_Telemetry_Core;
with Lunar_Warp_Core;      use Lunar_Warp_Core;

procedure Run_Tests is
   Passed : Natural := 0;

   procedure Check (Cond : Boolean; Label : String) is
   begin
      if not Cond then
         Put_Line ("FAIL: " & Label);
         raise Program_Error with "Assertion failed: " & Label;
      end if;
      Passed := Passed + 1;
   end Check;

   procedure Test_Config_Roundtrip is
      Orig    : constant Mod_Config := Make_Preset (Preset_HDR_Cinema);
      Buf     : Config_Text_Buffer;
      Len     : Config_Text_Length;
      Parsed  : Mod_Config := Make_Preset (Preset_Vanilla);
      Pos     : Positive := 1;
      Applied : Boolean;
      Count   : Natural := 0;
   begin
      Serialize_INI (Orig, Buf, Len);
      Check (Len > 100 and then Len < Max_Config_Text, "INI serialize non-empty");

      while Pos <= Len loop
         declare
            End_Pos : Natural := Pos;
         begin
            while End_Pos <= Len and then Buf (End_Pos) /= ASCII.LF loop
               End_Pos := End_Pos + 1;
            end loop;
            if End_Pos > Pos then
               Apply_INI_Line (Parsed, Buf (Pos .. End_Pos - 1), Applied);
               if Applied then
                  Count := Count + 1;
               end if;
            end if;
            Pos := End_Pos + 1;
         end;
      end loop;

      Check (Count >= 25, "INI parsed >= 25 keys");
      Check (Parsed = Orig, "INI roundtrip exact equality");

      --  Verify Option C Hybrid Yield behavior
      Check (Should_Run_Native_HDR (Parsed), "HDR active before Yield");
      Check (Should_Run_Native_PostFX (Parsed), "PostFX active before Yield");
      Apply_INI_Line (Parsed, "Yield_To_External_Overlay = 1", Applied);
      Check (Applied, "Yield key applied");
      Check (not Should_Run_Native_HDR (Parsed), "HDR yields when Hybrid Yield=1");
      Check (not Should_Run_Native_PostFX (Parsed), "PostFX yields when Hybrid Yield=1");

      --  Verify hex hash parsing
      Apply_INI_Line (Parsed, "FXAA_Shader_Hash=0x1234ABCD5678EF01", Applied);
      Check (Applied and then Parsed.FXAA_Shader_Hash = 16#1234_ABCD_5678_EF01#,
             "FXAA hex u64 parse");
      --  Verify [Enemy_AI] INI keys parse & roundtrip cleanly
      Apply_INI_Line (Parsed, "Enable_AI_Enhancement = 1", Applied);
      Check (Applied and then Parsed.Enable_AI_Enhancement, "AI enable key applied");
      Apply_INI_Line (Parsed, "AI_Aggression_Pct = 225", Applied);
      Check (Applied and then Parsed.AI_Aggression_Pct = 225, "AI aggression key applied");
      Apply_INI_Line (Parsed, "AI_HP_Scale_Pct = 70", Applied);
      Check (Applied and then Parsed.AI_HP_Scale_Pct = 70, "AI HP scale key applied");
      Apply_INI_Line (Parsed, "AI_Fatal_Frame_Pct = 75", Applied);
      Check (Applied and then Parsed.AI_Fatal_Frame_Pct = 75, "AI FF window key applied");
      --  Verify [Extras] INI keys parse cleanly
      Apply_INI_Line (Parsed, "Enable_Costume_Unlock = 1", Applied);
      Check (Applied and then Parsed.Enable_Costume_Unlock, "Extras costume unlock applied");
      Apply_INI_Line (Parsed, "Enable_Mesh_Overrides = 0", Applied);
      Check (Applied and then not Parsed.Enable_Mesh_Overrides, "Extras mesh overrides applied");
      Apply_INI_Line (Parsed, "Enable_Audio_Swaps = 0", Applied);
      Check (Applied and then not Parsed.Enable_Audio_Swaps, "Extras audio swaps applied");
      --  Verify #14..#18 INI keys parse & roundtrip cleanly
      Apply_INI_Line (Parsed, "Enable_FPS_Unlock = 1", Applied);
      Check (Applied and then Parsed.Enable_FPS_Unlock, "FPS unlock key applied");
      Apply_INI_Line (Parsed, "Target_FPS = 144", Applied);
      Check (Applied and then Parsed.Target_FPS = 144, "Target_FPS key applied");
      Apply_INI_Line (Parsed, "Enable_Cloth_Stabilize = 1", Applied);
      Check (Applied and then Parsed.Enable_Cloth_Stabilize, "Cloth stabilize key applied");
      Apply_INI_Line (Parsed, "Enable_Gyro_Aiming = 1", Applied);
      Check (Applied and then Parsed.Enable_Gyro_Aiming, "Gyro aiming key applied");
      Apply_INI_Line (Parsed, "Gyro_Sensitivity_Pct = 175", Applied);
      Check (Applied and then Parsed.Gyro_Sensitivity_Pct = 175, "Gyro sensitivity key applied");
      Apply_INI_Line (Parsed, "Gyro_Invert_Y = 1", Applied);
      Check (Applied and then Parsed.Gyro_Invert_Y, "Gyro invert Y key applied");
      Apply_INI_Line (Parsed, "Gyro_Require_Aim = 0", Applied);
      Check (Applied and then not Parsed.Gyro_Require_Aim, "Gyro require aim key applied");
      Apply_INI_Line (Parsed, "HUD_Mode = Immersive_Zero", Applied);
      Check (Applied and then Parsed.HUD_Mode = HUD_Immersive_Zero, "HUD_Mode key applied");
      Apply_INI_Line (Parsed, "Spirit_Radio_Mode = Voices_Wii_Remote", Applied);
      Check (Applied and then Parsed.Spirit_Radio_Mode = Radio_Voices_Wii_Remote,
             "Spirit_Radio_Mode key applied");
      Apply_INI_Line (Parsed, "Enable_Nightmare_Unlock = 1", Applied);
      Check (Applied and then Parsed.Enable_Nightmare_Unlock, "Nightmare unlock key applied");
      Apply_INI_Line (Parsed, "Disable_Menu_Flashes = 1", Applied);
      Check (Applied and then Parsed.Disable_Menu_Flashes, "Disable menu flashes key applied");

      --  Verify #19..#22 INI keys parse cleanly (including Telemetry_Dir path with spaces)
      Apply_INI_Line (Parsed, "Enable_HDR_PostFX_Hook = 1", Applied);
      Check (Applied and then Parsed.Enable_HDR_PostFX_Hook, "HDR PostFX hook key applied");
      Apply_INI_Line (Parsed, "Fix_HDR_Adaptation_FPS = 1", Applied);
      Check (Applied and then Parsed.Fix_HDR_Adaptation_FPS, "HDR adapt FPS key applied");
      Apply_INI_Line (Parsed, "Native_FXAA_Off = 1", Applied);
      Check (Applied and then Parsed.Native_FXAA_Off, "Native FXAA off key applied");
      Apply_INI_Line (Parsed, "Disable_Film_Grain = 1", Applied);
      Check (Applied and then Parsed.Disable_Film_Grain, "Disable film grain key applied");
      Apply_INI_Line (Parsed, "Disable_Vignette = 1", Applied);
      Check (Applied and then Parsed.Disable_Vignette, "Disable vignette key applied");
      Apply_INI_Line (Parsed, "Disable_DOF = 1", Applied);
      Check (Applied and then Parsed.Disable_DOF, "Disable DOF key applied");
      Apply_INI_Line (Parsed, "Disable_Frameskip_FX = 0", Applied);
      Check (Applied and then not Parsed.Disable_Frameskip_FX, "Disable frameskip key applied");
      Apply_INI_Line (Parsed, "HDR_Exposure_Scale_Pct = 125", Applied);
      Check (Applied and then Parsed.HDR_Exposure_Scale_Pct = 125, "HDR exposure scale applied");
      Apply_INI_Line (Parsed, "HDR_Bloom_Scale_Pct = 60", Applied);
      Check (Applied and then Parsed.HDR_Bloom_Scale_Pct = 60, "HDR bloom scale applied");
      Apply_INI_Line (Parsed, "HDR_Darkness_Scale_Pct = 85", Applied);
      Check (Applied and then Parsed.HDR_Darkness_Scale_Pct = 85, "HDR darkness scale applied");
      Apply_INI_Line (Parsed, "HDR_Adapt_Speed_Pct = 150", Applied);
      Check (Applied and then Parsed.HDR_Adapt_Speed_Pct = 150, "HDR adapt speed applied");
      Apply_INI_Line (Parsed, "Shadow_Quality_Tier = Ultra", Applied);
      Check (Applied and then Parsed.Shadow_Quality_Tier = Shadow_Ultra, "Shadow tier Ultra applied");
      Apply_INI_Line (Parsed, "Log_Shadow_Allocs = 1", Applied);
      Check (Applied and then Parsed.Log_Shadow_Allocs, "Log shadow allocs applied");
      Apply_INI_Line (Parsed, "Enable_Telemetry = 1", Applied);
      Check (Applied and then Parsed.Enable_Telemetry, "Enable telemetry applied");
      Apply_INI_Line (Parsed, "Telemetry_Dir = ""C:\Logs\Session 1""", Applied);
      Check (Applied and then To_String (Parsed.Telemetry_Dir) = "C:\Logs\Session 1",
             "Telemetry_Dir strips surrounding quotes cleanly");
      Apply_INI_Line (Parsed, "Telemetry_Sample_Ms = 500", Applied);
      Check (Applied and then Parsed.Telemetry_Sample_Ms = 500, "Telemetry sample ms applied");
      Apply_INI_Line (Parsed, "Enable_Dev_Hotkeys = 1", Applied);
      Check (Applied and then Parsed.Enable_Dev_Hotkeys, "Enable dev hotkeys applied");

      --  Full serialize/parse roundtrip of the mutated config including #14..#18
      declare
         Round : Mod_Config := Make_Preset (Preset_Vanilla);
         RBuf  : Config_Text_Buffer;
         RLen  : Config_Text_Length;
         RPos  : Positive := 1;
         RApl  : Boolean;
      begin
         Serialize_INI (Parsed, RBuf, RLen);
         while RPos <= RLen loop
            declare
               REnd : Natural := RPos;
            begin
               while REnd <= RLen and then RBuf (REnd) /= ASCII.LF loop
                  REnd := REnd + 1;
               end loop;
               if REnd > RPos then
                  Apply_INI_Line (Round, RBuf (RPos .. REnd - 1), RApl);
               end if;
               RPos := REnd + 1;
            end;
         end loop;
         Check (Round = Parsed, "Full INI roundtrip with #14..#18 exact equality");
      end;
   end Test_Config_Roundtrip;

   procedure Test_VFS_Paths is
      Rel     : Bounded_Path;
      Matched : Boolean;
      Full    : Bounded_Path;
      Ok      : Boolean;
      Root    : constant Bounded_Path := Make_Bounded_Path ("D:\Mods\vfs");
   begin
      Extract_Binary_Relative
        ("C:\Program Files (x86)\Steam\steamapps\common\FATAL FRAME MOL\binary/boot/master.lad",
         Rel, Matched);
      Check (Matched and then To_String (Rel) = "binary\boot\master.lad",
             "VFS normalize absolute path");

      Build_Override_Path (Root, Rel, Full, Ok);
      Check (Ok and then To_String (Full) = "D:\Mods\vfs\binary\boot\master.lad",
             "VFS build override path");

      --  Path traversal must be rejected
      Extract_Binary_Relative ("binary\..\Windows\System32\cmd.exe", Rel, Matched);
      Check (not Matched, "VFS rejects traversal");

      --  Non-binary paths must not match
      Extract_Binary_Relative ("C:\Windows\System32\dinput8.dll", Rel, Matched);
      Check (not Matched, "VFS ignores non-binary path");
   end Test_VFS_Paths;

   procedure Test_KSLT_And_BC3 is
      Blk : RGBA_4x4_Block := [others => (R => 64, G => 160, B => 255, A => 255)];
      Enc : BC3_Block;
      H1, H2 : Unsigned_64;
      Buf : constant Byte_Array (0 .. 127) := [others => 0];
      Hdr : KSLT_Header;
      Valid : Boolean;
   begin
      Blk (0)  := (R => 255, G => 255, B => 255, A => 255);
      Blk (15) := (R => 0, G => 0, B => 0, A => 0);
      Enc := Encode_BC3_Block (Blk);
      Check (Enc (0) = 255 and then Enc (1) = 0, "BC3 alpha endpoints");
      Check (Read_U16_LE (Enc, 8) > Read_U16_LE (Enc, 10), "BC3 opaque 4-color mode");

      H1 := Hash_FNV1a_64 (Enc);
      Enc (0) := Enc (0) xor 1;
      H2 := Hash_FNV1a_64 (Enc);
      Check (H1 /= H2 and then H1 /= 0, "FNV1a-64 avalanche");

      --  Invalid header rejected
      Parse_Header (Buf, Hdr, Valid);
      Check (not Valid, "KSLT rejects zeroed header");
   end Test_KSLT_And_BC3;

   procedure Test_Audio_DSP is
      C_Flat  : constant Biquad_Coeffs := Design_Low_Shelf_48k (65, 0);
      C_Boost : constant Biquad_Coeffs := Design_Low_Shelf_48k (65, 60); --  +6 dB
      St      : Biquad_State := (0, 0);
      Out_S   : Unit_Sample := 0;
      L_Out, R_Out : Unit_Sample;
      Rev     : Scaled_Reverb_Params;
   begin
      --  0 dB gain is exact passthrough
      Process_Low_Shelf_Sample (C_Flat, St, Q24_One / 2, Out_S);
      Check (Out_S = Q24_One / 2, "DSP 0dB exact passthrough");

      --  +6 dB DC step settles above input (approx 2x) while staying strictly bounded
      St := (0, 0);
      for I in 1 .. 4000 loop
         Process_Low_Shelf_Sample (C_Boost, St, Q24_One / 4, Out_S);
      end loop;
      Check (Out_S > (Q24_One * 45) / 100 and then Out_S <= (Q24_One * 55) / 100,
             "DSP +6dB DC gain converges near 2.0x");

      --  Extreme input strictly soft-limited into [-1, +1]
      St := (0, 0);
      for I in 1 .. 2000 loop
         Process_Low_Shelf_Sample (C_Boost, St, Q24_One, Out_S);
      end loop;
      Check (Out_S /= 0, "DSP soft-limiter produced non-zero bounded sample");

      --  Binaural crossfeed preserves mono and blends stereo
      Process_Binaural_Crossfeed (Q24_One / 2, Q24_One / 2, 50, L_Out, R_Out);
      Check (L_Out = Q24_One / 2 and then R_Out = Q24_One / 2,
             "Crossfeed preserves centered mono");

      --  Reverb clamping
      Rev := Scale_Reverb (800, 15_000, 200, 200);
      Check (Rev.Wet_Dry_Tenths = 1000 and then Rev.Decay_Millis = 20_000,
             "Reverb clamps to legal XAudio2FX max");
   end Test_Audio_DSP;

   procedure Test_XML_Scaler is
      Out_B : Scaled_Num_Buffer;
      Out_L : Scaled_Num_Length;
      Ok    : Boolean;
   begin
      Scale_Decimal_String ("0.002000", 50, Out_B, Out_L, Ok);
      Check (Ok and then Out_B (1 .. Out_L) = "0.001000", "XML scale 0.002 * 50%");

      Scale_Decimal_String ("1.15", 100, Out_B, Out_L, Ok);
      Check (Ok and then Out_B (1 .. Out_L) = "1.150000", "XML scale 1.15 * 100%");

      Scale_Decimal_String ("bad", 100, Out_B, Out_L, Ok);
      Check (not Ok, "XML rejects non-numeric");
   end Test_XML_Scaler;

   procedure Test_AI_Core is
   begin
      Check (Is_Safe_Timer_State (State_Orbit_Idle), "AI timer safe in Orbit");
      Check (Is_Safe_Timer_State (State_Pre_Attack_Wait), "AI timer safe in Pre-Attack");
      Check (not Is_Safe_Timer_State (State_Attack_Lunge), "AI timer excluded in Attack");
      Check (not Is_Safe_Timer_State (State_Grab_Capture), "AI timer excluded in Grab");
      Check (Is_Safe_Speed_State (State_Active_Chase), "AI speed safe in Chase");
      Check (not Is_Safe_Speed_State (State_Attack_Lunge), "AI speed excluded in Attack");

      Check (Is_Player_Busy_Or_Grabbed (0), "Player state 0 is busy");
      Check (not Is_Player_Busy_Or_Grabbed (1), "Player state 1 is free");
      Check (not Is_Player_Busy_Or_Grabbed (-1), "Negative player state safe");

      Check (Apply_Extra_Timer_Tick (1000, 16, 200) = 904, "AI 200% timer accel exact");
      Check (Apply_Extra_Timer_Tick (50, 100, 300) = 1, "AI timer floors at 1");
      Check (Apply_Extra_Timer_Tick (0, 33, 250) = 0, "AI zero timer untouched");

      Check (Scale_Warp_Cooldown_Ticks (48_000, 200) = 24_000, "Warp cooldown halves at 200%");
      Check (Scale_Warp_Cooldown_Ticks (1_500, 250) = 1_200, "Warp cooldown floors at 1200");

      Check
        (Should_Nudge_Multi_Ghost (State_Orbit_Idle, State_Flank_Retreat, 0, 0, 120, False),
         "Multi-ghost nudges retreating secondary ghost");
      Check
        (not Should_Nudge_Multi_Ghost (State_Orbit_Idle, State_Flank_Retreat, 0, 0, 120, True),
         "Multi-ghost halts when player is grabbed/busy");

      Check
        (Enhance_Ability_Mask (Passive_Scripted_Mask, True) = Passive_Scripted_Mask,
         "Passive scripted ghost mask preserved");
      Check
        ((Enhance_Ability_Mask (16#007#, True) and (Ability_Phase2_Flank or Ability_Counter_Evade))
         = (Ability_Phase2_Flank or Ability_Counter_Evade),
         "Combat ghost ability mask enhanced");
   end Test_AI_Core;

   procedure Test_GMPK_Core is
      Zero_Buf : constant Byte_Array (0 .. 127) := [others => 0];
      GHdr     : GMPK_Header;
      GValid   : Boolean;
      DHdr     : DDS_Header_Buffer;
      DLen     : Natural;
      DInfo    : DDS_Header_Info;
      DValid   : Boolean;
   begin
      Check (Lunar_GMPK_Core.Align_Up_16 (0) = 0
             and then Lunar_GMPK_Core.Align_Up_16 (1) = 16
             and then Lunar_GMPK_Core.Align_Up_16 (32) = 32,
             "GMPK Align_Up_16 exact");
      Check (Is_Valid_Power_Of_Two (2048) and then not Is_Valid_Power_Of_Two (300),
             "GMPK Power-of-two validation");
      Check (Log2_Dim (1) = 0 and then Log2_Dim (2048) = 11 and then Log2_Dim (4096) = 12,
             "GMPK Log2_Dim exact");
      Check (Decode_G1T_Format (16#59#) = G1T_BC1 and then Encode_G1T_Format (G1T_BC3) = 16#5B#,
             "G1T format encode/decode");
      Check (Compute_Mip_Chain_Bytes (2048, 1024, 1, G1T_BC3) = 2_097_152,
             "G1T BC3 2048x1024 mip 1 size");
      Check (Compute_Mip_Chain_Bytes (2048, 1024, 1, G1T_BC1) = 1_048_576,
             "G1T BC1 2048x1024 mip 1 size");
      Check (Compute_Mip_Chain_Bytes (4096, 4096, 1, G1T_BC7) = 16_777_216,
             "G1T BC7 4096x4096 mip 1 size");

      --  Zeroed GMPK rejected cleanly
      Parse_GMPK_Header (Zero_Buf, GHdr, GValid);
      Check (not GValid, "GMPK rejects zeroed header");

      --  DDS Header Build -> Parse roundtrip across BC1, BC3, BC7 (DX10), and RGBA8
      for Fmt in G1T_RGBA8 .. G1T_BC7 loop
         Build_DDS_Header (64, 32, 3, Fmt, DHdr, DLen);
         --  Truncated DDS (header without pixel payload) must be rejected
         Parse_DDS_Header (DHdr (0 .. DLen - 1), DInfo, DValid);
         Check (not DValid, "DDS rejects truncated " & G1T_Format_Kind'Image (Fmt));

         declare
            Exp      : constant Natural := Compute_Mip_Chain_Bytes (64, 32, 3, Fmt);
            Full_DDS : Byte_Array (0 .. DLen + Exp - 1) := [others => 0];
         begin
            Full_DDS (0 .. DLen - 1) := DHdr (0 .. DLen - 1);
            Parse_DDS_Header (Full_DDS, DInfo, DValid);
            Check (DValid
                   and then DInfo.Width = 64
                   and then DInfo.Height = 32
                   and then DInfo.Mip_Count = 3
                   and then DInfo.Fmt = Fmt
                   and then DInfo.Data_Offset = DLen
                   and then DInfo.Expected_Bytes = Exp,
                   "DDS header roundtrip " & G1T_Format_Kind'Image (Fmt));
         end;
      end loop;
   end Test_GMPK_Core;

   procedure Test_KTSR_Core is
      KHdr   : KOVS_Header_Buffer;
      Buf    : Byte_Array (0 .. 319) := [others => 16#5A#];
      Orig   : constant Byte_Array := Buf;
      WHdr   : WAV_Header_Buffer;
      WavB   : Byte_Array (0 .. 44 + 256 - 1) := [others => 0];
      WInfo  : WAV_PCM16_Info;
      WOk    : Boolean;
      PCM_In : PCM_Block_512;
      Blk    : ADPCM_Block_262;
      PCM_Out : PCM_Block_512;
      Max_Err : Integer_64 := 0;
   begin
      Build_KOVS_Header (123_456, 48_000, KHdr);
      Check (Read_U32_LE (KHdr, 0) = Magic_KOVS
             and then Read_U32_LE (KHdr, 4) = 123_456
             and then Read_U32_LE (KHdr, 8) = 48_000,
             "KOVS header fields exact");

      --  Symmetric XOR roundtrip on 320-byte buffer (only first 256 bytes touched)
      Apply_KOVS_XOR (Buf, 0, Buf'Length);
      Check (Buf (0) = Orig (0) and then Buf (1) = (Orig (1) xor 1)
             and then Buf (256) = Orig (256),
             "KOVS XOR transforms bytes 0..255 only");
      Apply_KOVS_XOR (Buf, 0, Buf'Length);
      Check (Buf = Orig, "KOVS XOR double-application exact identity");

      --  WAV PCM16 Header Build -> Parse roundtrip
      Build_WAV_PCM16_Header (2, 48_000, 256, WHdr);
      WavB (0 .. 43) := WHdr;
      Parse_WAV_PCM16 (WavB, WInfo, WOk);
      Check (WOk and then WInfo.Channels = 2 and then WInfo.Sample_Rate = 48_000
             and then WInfo.Data_Off = 44 and then WInfo.Num_Samples = 64,
             "WAV PCM16 header roundtrip");

      --  MS-ADPCM Encode -> Decode roundtrip on smooth triangular wave
      for I in PCM_In'Range loop
         declare
            Phase : constant Integer := (I mod 64);
            Val   : constant Integer := (if Phase < 32 then Phase * 500 - 8000 else (64 - Phase) * 500 - 8000);
         begin
            PCM_In (I) := Integer_16 (Val);
         end;
      end loop;
      Encode_MSADPCM_Block (PCM_In, Blk);
      Decode_MSADPCM_Block (Blk, PCM_Out);
      Check (PCM_Out (0) = PCM_In (0) and then PCM_Out (1) = PCM_In (1),
             "MS-ADPCM preserves initial two seed samples");
      for I in PCM_In'Range loop
         declare
            Err : constant Integer_64 := abs (Integer_64 (PCM_In (I)) - Integer_64 (PCM_Out (I)));
         begin
            if Err > Max_Err then
               Max_Err := Err;
            end if;
         end;
      end loop;
      Check (Max_Err < 1_500, "MS-ADPCM encode/decode waveform fidelity");
   end Test_KTSR_Core;

   procedure Test_Features_14_To_18 is
      --  #14 FPS & Cloth IEEE-754 encoder tests
      Ticks_120 : constant Unsigned_64 := Compute_Frame_Ticks (10_000_000, 120);
      Sleep_Ms  : constant Natural     := Compute_Coarse_Sleep_Ms (83_333, 10_000_000);

      --  #15 Gyro HID report parser & calibration tests
      DS_Rep : Byte_Array (0 .. 63) := [others => 0];
      SW_Rep : Byte_Array (0 .. 48) := [others => 0];
      Samp   : Raw_IMU_Sample;
      GState : Gyro_Filter_State;
      DX, DY : Pixel_Delta_Type;

      --  #17 Spirit Radio band-pass DSP tests
      RState : Spirit_Radio_State := (0, 0, 0);
      ROut   : Unit_Sample := 0;
      Peak   : Fixed_Sample := 0;
   begin
      --  #14: Exact QPC frame ticks & coarse sleep margin
      Check (Compute_Frame_Ticks (0, 60) = 0, "FPS zero freq returns 0");
      Check (Compute_Frame_Ticks (10_000_000, 60) = 166_666,
             "FPS 60 QPC ticks at 10 MHz exact");
      Check (Ticks_120 = 83_333, "FPS 120 QPC ticks at 10 MHz exact");
      Check (Sleep_Ms = 6, "Coarse sleep leaves 2 ms spin margin (8.33ms -> 6ms)");
      Check (Compute_Coarse_Sleep_Ms (15_000, 10_000_000) = 0,
             "Coarse sleep 0 ms when remaining < 2 ms");
      --  Verify exact IEEE-754 single-precision bit patterns matching retail FATAL_FRAME_MOL.exe
      Check (Stabilized_Cloth_Dt_Bits (60) = 16#3C88_8889#,
             "Cloth dt(60) = 0x3C888889 exact IEEE-754");
      Check (Stabilized_Cloth_Dt_Bits (120) = 16#3C08_8889#,
             "Cloth dt(120) = 0x3C088889 exact IEEE-754");
      Check (Target_FPS_Float_Bits (60) = 16#4270_0000#,
             "Target FPS(60) = 0x42700000 exact IEEE-754");
      Check (Target_FPS_Float_Bits (120) = 16#42F0_0000#,
             "Target FPS(120) = 0x42F00000 exact IEEE-754");

      --  #15: DualSense USB (report 0x01) parsing: L2 at byte 5, Gyro Pitch@16, Yaw@18
      DS_Rep (0)  := 16#01#;
      DS_Rep (5)  := 180; --  L2 aim pressed
      DS_Rep (16) := 16#2C#; DS_Rep (17) := 16#01#; --  +300 pitch
      DS_Rep (18) := 16#D4#; DS_Rep (19) := 16#FE#; --  -300 yaw
      Parse_HID_IMU_Report (IMU_DualSense, DS_Rep, Samp);
      Check (Samp.Valid and then Samp.Aim_Held
             and then Samp.Pitch_Rate = 300 and then Samp.Yaw_Rate = -300,
             "DualSense USB IMU report parsed exact");

      --  #15: Switch Pro (report 0x30) parsing: ZL bit 7 at byte 5, Pitch@21, Yaw@23
      SW_Rep (0)  := 16#30#;
      SW_Rep (5)  := 16#80#; --  ZL pressed
      SW_Rep (21) := 16#F4#; SW_Rep (22) := 16#01#; --  +500 pitch
      SW_Rep (23) := 16#0C#; SW_Rep (24) := 16#FE#; --  -500 yaw
      Parse_HID_IMU_Report (IMU_Switch_Pro, SW_Rep, Samp);
      Check (Samp.Valid and then Samp.Aim_Held
             and then Samp.Pitch_Rate = 500 and then Samp.Yaw_Rate = -500,
             "Switch Pro IMU report parsed exact");

      --  #15: 64-sample stationary calibration absorbs DC bias, then motion yields bounded delta
      Reset_Filter (GState);
      for K in 1 .. 64 loop
         Process_Gyro_Sample
           (GState, (Pitch_Rate => 10, Yaw_Rate => -20, Aim_Held => True, Valid => True),
            100, False, DX, DY);
         Check (DX = 0 and then DY = 0, "Gyro stationary calibration emits zero motion");
      end loop;
      Process_Gyro_Sample
        (GState, (Pitch_Rate => 2010, Yaw_Rate => 1980, Aim_Held => True, Valid => True),
         100, False, DX, DY);
      Check (DX /= 0 and then DY /= 0, "Gyro post-calibration motion emits non-zero delta");

      --  #17: Spirit Radio filter rejects DC (converges near 0) and passes ~1 kHz voice band
      for I in 1 .. 4000 loop
         Process_Spirit_Radio_Sample (RState, Q24_One / 2, ROut);
      end loop;
      Check (abs ROut < Q24_One / 100, "Spirit Radio HPF rejects DC signal");

      RState := (0, 0, 0);
      for I in 0 .. 479 loop
         declare
            --  1 kHz square-ish test wave at 48 kHz (period 48 samples)
            Sig : constant Unit_Sample :=
              (if (I mod 48) < 24 then Q24_One / 3 else -(Q24_One / 3));
         begin
            Process_Spirit_Radio_Sample (RState, Sig, ROut);
            if abs ROut > Peak then
               Peak := abs ROut;
            end if;
         end;
      end loop;
      Check (Peak > Q24_One / 10, "Spirit Radio passes 1 kHz voice band strongly");
   end Test_Features_14_To_18;

   procedure Test_Features_19_To_22 is
      D_Van  : constant Shadow_Tier_Dims := Get_Shadow_Tier_Dims (Shadow_Vanilla);
      D_Enh  : constant Shadow_Tier_Dims := Get_Shadow_Tier_Dims (Shadow_Enhanced);
      D_Ult  : constant Shadow_Tier_Dims := Get_Shadow_Tier_Dims (Shadow_Ultra);
      Buf    : Telemetry_Line_Buffer;
      Len    : Telemetry_Line_Length;
      Snap   : constant HDR_Telemetry_Sample :=
        (Exposure_Milli    => 1_150,
         Range_Min_Milli   => 200,
         Range_Max_Milli   => 3_500,
         Adapt_Rate_Milli  => 450,
         Adapt_Dt_Ms_Milli => 8_333,
         Bloom_W_Milli     => 350,
         Darkness_Milli    => 120,
         Dof_Milli         => 0,
         Vignette_Milli    => 0,
         Grain_On          => False,
         Fxaa_Disabled     => True,
         Frameskip_On      => False,
         Valid             => True);

      function Has_Sub (Haystack, Needle : String) return Boolean is
      begin
         if Needle'Length = 0 or else Needle'Length > Haystack'Length then
            return False;
         end if;
         for I in Haystack'First .. Haystack'Last - Needle'Length + 1 loop
            if Haystack (I .. I + Needle'Length - 1) = Needle then
               return True;
            end if;
         end loop;
         return False;
      end Has_Sub;
   begin
      --  #19 High-FPS eye adaptation dt bits
      Check (Compute_Adaptation_Dt_Bits (False, 120, False) = Retail_Adapt_Dt_30FPS_Bits,
             "Adapt dt disabled preserves retail 1/30s");
      Check (Compute_Adaptation_Dt_Bits (False, 120, True) = 16#3C88_8889#,
             "Adapt dt 60Hz locked equals 1/60s");
      Check (Compute_Adaptation_Dt_Bits (True, 120, True) = 16#3C08_8889#,
             "Adapt dt 120Hz unlocked equals 1/120s");

      --  #20 Shadow tier dimensions strictly monotonic and bounded <= 8192
      Check (D_Van.Cascade_W_Low = 2048 and then D_Van.Primary_Spot_High = 1536,
             "Shadow Vanilla tier exact");
      Check (D_Enh.Cascade_W_Low = 4096 and then D_Enh.Primary_Spot_High = 2048
             and then D_Enh.High_Spot = 3072,
             "Shadow Enhanced tier exact");
      Check (D_Ult.Cascade_W_Low = 4096 and then D_Ult.Cascade_W_High = 8192
             and then D_Ult.Cascade_H_High1 = 8192 and then D_Ult.High_Spot = 4096,
             "Shadow Ultra tier exact and <= 8192");

      --  #20/#21 CreateTexture2D allocation filter & classification
      Check (Should_Log_Texture_Alloc (4096, 4096, 39, 16#48#),
             "Log 4096x4096 R32_TYPELESS depth shadow map");
      Check (Classify_Texture_Alloc (4096, 4096, 39, 16#48#) = "shadow_cascade_depth",
             "Classify 4096x4096 DSV+SRV as shadow_cascade_depth");
      Check (not Should_Log_Texture_Alloc (64, 64, 71, 16#08#),
             "Ignore small 64x64 non-DSV/RT texture");

      --  #21 CSV & JSONL formatting + JSON backslash/quote escaping
      Check (Has_Sub (Frametimes_CSV_Header, "frame_idx,timestamp_ms,dt_ms,fps,ab_bypass"),
             "CSV header columns present");
      Format_Frametime_CSV
        (Frame_Idx => 42, Timestamp_Ms => 12_345, Dt_Ms_Milli => 8_333,
         FPS_Tenth => 1200, AB_Bypass => False, AB_Mode => AB_All_Modded,
         HDR_Active => True, Shadow_Tier => Shadow_Enhanced, HDR_Snap => Snap,
         Buf => Buf, Len => Len);
      Check (Len > 40
             and then Has_Sub (Buf (1 .. Len), "42,12345,8.333,120.0,0,All_Modded,1,1.150")
             and then Has_Sub (Buf (1 .. Len), ",Enhanced"),
             "CSV frametime row formatted cleanly");

      Format_Tex_Alloc_JSONL
        (Timestamp_Ms => 500, Frame_Idx => 1, Width => 4096, Height => 4096,
         Format => 39, Bind_Flags => 16#48#, Mip_Levels => 1, Sample_Count => 1,
         Shadow_Tier => Shadow_Enhanced, Buf => Buf, Len => Len);
      Check (Len > 40 and then Buf (1) = '{' and then Buf (Len) = '}'
             and then Has_Sub (Buf (1 .. Len), """width"":4096,""height"":4096")
             and then Has_Sub (Buf (1 .. Len), """category"":""shadow_cascade_depth"""),
             "JSONL tex_alloc exact format");

      Format_Patch_JSONL
        (Timestamp_Ms => 100, Subsystem => "HDR", Target_Name => "Test",
         RVA => 16#00EB_B9AE#, Status => "ok", Detail => "C:\Logs\""test""",
         Buf => Buf, Len => Len);
      Check (Len > 30 and then Buf (1) = '{' and then Buf (Len) = '}'
             and then Has_Sub (Buf (1 .. Len), "C:\\Logs\\\""test\"""),
             "JSONL escapes backslashes and quotes safely");

      --  #22 A/B mode cycle wraps cleanly
      Check (Next_AB_PostFX_Mode (AB_All_Modded) = AB_Vanilla_HDR_Only
             and then Next_AB_PostFX_Mode (AB_Raw_Minimal_PostFX) = AB_All_Modded,
             "A/B Post-FX mode cycle wraps cleanly");
   end Test_Features_19_To_22;

   procedure Test_Live_Warp_Core is
      Cnt_Playable   : Natural := 0;
      Cnt_Haibara    : Natural := 0;
      Cnt_Rogetsu    : Natural := 0;
      Cnt_Yomotsuki  : Natural := 0;
      Cnt_Lighthouse : Natural := 0;
      Cnt_Special    : Natural := 0;
   begin
      --  Exact C-ABI shared-memory struct size invariant (128 bytes = 1024 bits)
      Check (Warp_Bridge_Block'Size = 1024, "Warp_Bridge_Block exact 128-byte size");

      --  Catalog completeness & area filter counts across all 84 retail rooms
      for I in Room_Catalog_Index loop
         declare
            E : constant Room_Catalog_Entry := Get_Room_Entry (I);
         begin
            Check (Is_Valid_Room_ID (E.Room_ID) and then E.Len > 0,
                   "Catalog entry valid ID and non-empty label");
            if Room_Matches_Filter (E.Area, Area_All_Playable) then
               Cnt_Playable := Cnt_Playable + 1;
            end if;
            if Room_Matches_Filter (E.Area, Area_Haibara_Infirmary) then
               Cnt_Haibara := Cnt_Haibara + 1;
            end if;
            if Room_Matches_Filter (E.Area, Area_Rogetsu_Hall) then
               Cnt_Rogetsu := Cnt_Rogetsu + 1;
            end if;
            if Room_Matches_Filter (E.Area, Area_Yomotsuki_Temple) then
               Cnt_Yomotsuki := Cnt_Yomotsuki + 1;
            end if;
            if Room_Matches_Filter (E.Area, Area_Lighthouse_Shrine) then
               Cnt_Lighthouse := Cnt_Lighthouse + 1;
            end if;
            if Room_Matches_Filter (E.Area, Area_Special_Cutscene) then
               Cnt_Special := Cnt_Special + 1;
            end if;
         end;
      end loop;

      Check (Cnt_Playable = 79,   "Playable room count = 79");
      Check (Cnt_Haibara = 23,    "Haibara Infirmary room count = 23");
      Check (Cnt_Rogetsu = 35,    "Rogetsu Hall room count = 35");
      Check (Cnt_Yomotsuki = 16,  "Yomotsuki/Temple room count = 16");
      Check (Cnt_Lighthouse = 5,  "Lighthouse/Shrine room count = 5");
      Check (Cnt_Special = 5,     "Special/Cutscene room count = 5");

      --  Verified lookups & boundary validation
      Check (Is_Known_Retail_Room (202) and then Is_Known_Retail_Room (513)
             and then not Is_Known_Retail_Room (0)
             and then not Is_Known_Retail_Room (9999),
             "Known retail room lookup exact");
      Check (Is_Valid_Position_MM (-500_000, 0, 500_000)
             and then not Is_Valid_Position_MM (500_001, 0, 0)
             and then not Is_Valid_Position_MM (0, -500_001, 0),
             "Warp coordinate bounds +/-500m enforced");

      --  Heartbeat & liveness check
      Check (Is_Bridge_Live (Warp_Bridge_Magic, Warp_Bridge_Version, 1, 10_000, 11_500),
             "Bridge live within 2000ms heartbeat window");
      Check (not Is_Bridge_Live (Warp_Bridge_Magic, Warp_Bridge_Version, 1, 10_000, 12_001),
             "Bridge stale past 2000ms heartbeat window");
      Check (not Is_Bridge_Live (Warp_Bridge_Magic, Warp_Bridge_Version, 0, 10_000, 10_100),
             "Bridge not live when In_Game = 0");
      Check (not Is_Bridge_Live (Warp_Bridge_Magic, Warp_Bridge_Version, 1, 12_000, 10_000),
             "Bridge not live on clock skew");
   end Test_Live_Warp_Core;

   procedure Test_Supersampling_And_Reactive_Audio is
      R100 : constant Scaled_Resolution := Compute_Supersampled_Res (2560, 1440, 100);
      R125 : constant Scaled_Resolution := Compute_Supersampled_Res (2560, 1440, 125);
      R150 : constant Scaled_Resolution := Compute_Supersampled_Res (2560, 1440, 150);
      R200 : constant Scaled_Resolution := Compute_Supersampled_Res (3840, 2160, 200);
      Cap  : constant Scaled_Resolution := Compute_Supersampled_Res (5120, 2880, 200);

      T_Far   : constant Tension_Level := Compute_Ghost_Tension (2000, False, 100);
      T_Mid   : constant Tension_Level := Compute_Ghost_Tension (775, False, 100);
      T_Close : constant Tension_Level := Compute_Ghost_Tension (120, False, 100);
      T_Blos  : constant Tension_Level := Compute_Ghost_Tension (120, True, 100);
      T_Zero  : constant Tension_Level := Compute_Ghost_Tension (120, True, 0);

      Rev_Tight : constant Reactive_Reverb_Scales :=
        Compute_Reactive_Reverb_Scales (130, 125, Acoustic_Tight, True, 0, False);
      Rev_Sub   : constant Reactive_Reverb_Scales :=
        Compute_Reactive_Reverb_Scales (130, 125, Acoustic_Subterranean, True, 1000, True);
      Blend_Mid : constant Unit_Sample := Blend_Spirit_Radio_Sample (Q24_One / 2, 0, 500);

      Cfg_Test  : Mod_Config := Make_Preset (Preset_Vanilla);
      Applied   : Boolean;
   begin
      --  Supersampling exact math, 16px alignment, and 8K upper clamp
      Check (R100.Width = 2560 and then R100.Height = 1440, "100% scale exact passthrough");
      Check (R125.Width = 3200 and then R125.Height = 1792
             and then R125.Width mod 16 = 0 and then R125.Height mod 16 = 0,
             "125% of 1440p is 16px aligned (3200x1792)");
      Check (R150.Width = 3840 and then R150.Height = 2160, "150% of 1440p = exact 4K");
      Check (R200.Width = 7680 and then R200.Height = 4320, "200% of 4K = exact 8K");
      Check (Cap.Width = 7680 and then Cap.Height = 4320,   "Supersampling clamps safely at 8K");

      --  Room acoustic classification across verified retail rooms
      Check (Classify_Room_Acoustics (101) = Acoustic_Tight,        "R101 infirmary room = Tight");
      Check (Classify_Room_Acoustics (202) = Acoustic_Grand_Hall,   "R202 Rogetsu Hall = Grand_Hall");
      Check (Classify_Room_Acoustics (513) = Acoustic_Subterranean, "R513 Lighthouse = Subterranean");
      Check (Classify_Room_Acoustics (174) = Acoustic_Subterranean, "R174 Shugen Temple = Subterranean");

      --  Ghost proximity & Blossoming tension curve + slew + sub-bass/reverb/radio scaling
      Check (T_Far = 0, "Ghost >= 14m yields zero tension");
      Check (T_Mid > 250 and then T_Mid < 400, "Mid-range ghost tension ramps smoothly");
      Check (T_Close = 650, "Point-blank non-blossoming ghost hits 650 tension");
      Check (T_Blos = 1000, "Point-blank Blossoming ghost hits max 1000 tension");
      Check (T_Zero = 0,    "Zero reactive intensity disables tension");
      Check (Slew_Tension (0, 500, 20) = 20 and then Slew_Tension (500, 490, 20) = 490,
             "Tension slew respects Max_Step without overshoot");
      Check (Compute_Reactive_Sub_Bass_Gain (45, 1000) = 90
             and then Compute_Reactive_Sub_Bass_Gain (100, 1000) = 120,
             "Reactive sub-bass surges cleanly and clamps <= +12.0 dB");
      Check (Rev_Tight.Decay_Scale_Pct < 125 and then Rev_Sub.Decay_Scale_Pct = 200,
             "Room acoustics tighten small rooms and expand subterranean reverb safely");
      Check (Compute_Reactive_Crossfeed (35, 1000) = 55,
             "Reactive crossfeed narrows binaural focus under dread");
      Check (Blend_Mid >= (Q24_One / 4) - 4 and then Blend_Mid <= (Q24_One / 4) + 4,
             "Spirit Radio dry/wet blend 50% exact");

      --  INI parse round-trip for new settings
      Apply_INI_Line (Cfg_Test, "Render_Scale_Pct = 150", Applied);
      Check (Applied and then Cfg_Test.Render_Scale_Pct = 150, "INI parses Render_Scale_Pct");
      Apply_INI_Line (Cfg_Test, "Enable_Reactive_Audio = 1", Applied);
      Check (Applied and then Cfg_Test.Enable_Reactive_Audio, "INI parses Enable_Reactive_Audio");
      Apply_INI_Line (Cfg_Test, "Enable_Room_Acoustics = 1", Applied);
      Check (Applied and then Cfg_Test.Enable_Room_Acoustics, "INI parses Enable_Room_Acoustics");
      Apply_INI_Line (Cfg_Test, "Enable_Ghost_Audio_Scale = 1", Applied);
      Check (Applied and then Cfg_Test.Enable_Ghost_Audio_Scale, "INI parses Enable_Ghost_Audio_Scale");
      Apply_INI_Line (Cfg_Test, "Reactive_Audio_Pct = 140", Applied);
      Check (Applied and then Cfg_Test.Reactive_Audio_Pct = 140, "INI parses Reactive_Audio_Pct");
      Apply_INI_Line (Cfg_Test, "Audio_Rate_Mode = HiRes_96k", Applied);
      Check (Applied and then Cfg_Test.Audio_Rate_Mode = Audio_Rate_HiRes_96k,
             "INI parses Audio_Rate_Mode=HiRes_96k");
      Apply_INI_Line (Cfg_Test, "Enable_Audio_Exciter = 1", Applied);
      Check (Applied and then Cfg_Test.Enable_Audio_Exciter, "INI parses Enable_Audio_Exciter");
      Apply_INI_Line (Cfg_Test, "Audio_Exciter_Pct = 55", Applied);
      Check (Applied and then Cfg_Test.Audio_Exciter_Pct = 55, "INI parses Audio_Exciter_Pct");

      --  #9 / #23 FDN Room Reverb BIBO stability + audible wet tail verification
      declare
         FDN_St : FDN_Reverb_State;
         P_Sub  : constant FDN_Reverb_Params :=
           Compute_FDN_Reverb_Params
             (Acoustic_Subterranean, True, 800, True, True, 140, 135);
         P_Tgt  : constant FDN_Reverb_Params :=
           Compute_FDN_Reverb_Params
             (Acoustic_Tight, True, 0, False, True, 100, 100);
         L_Out, R_Out : Unit_Sample;
         Tail_Peak    : Integer_64 := 0;
      begin
         Check (P_Sub.Feedback_Q10 > P_Tgt.Feedback_Q10
                and then P_Sub.Wet_Q10 > P_Tgt.Wet_Q10,
                "FDN reverb gives deeper tail in subterranean rooms than tight rooms");
         --  Feed an impulse then measure reverb tail after 1600 samples (~33 ms @ 48k)
         Process_FDN_Reverb_Stereo (FDN_St, P_Sub, False, Q24_One / 2, Q24_One / 2, L_Out, R_Out);
         for K in 1 .. 3000 loop
            Process_FDN_Reverb_Stereo (FDN_St, P_Sub, False, 0, 0, L_Out, R_Out);
            if K >= 1180 and then abs (Integer_64 (L_Out)) > Tail_Peak then
               Tail_Peak := abs (Integer_64 (L_Out));
            end if;
         end loop;
         Check (Tail_Peak > 50_000 and then Tail_Peak <= Integer_64 (Q24_One),
                "FDN reverb produces audible bounded impulse tail");
      end;

      --  #24 Hi-Fi Clarity Harmonic Exciter: zero DC on silence, boosts high-band signal
      declare
         Ex_St   : Exciter_State;
         Out_S   : Unit_Sample;
         Ex_Diff : Integer_64 := 0;
         S_In    : Unit_Sample;
      begin
         Process_Exciter_Sample (Ex_St, 50, False, 0, Out_S);
         Check (Out_S = 0, "Exciter outputs exact zero on silence");
         --  Alternating high-frequency signal (+0.25 / -0.25)
         for K in 1 .. 64 loop
            S_In := (if K mod 2 = 0 then Q24_One / 4 else -(Q24_One / 4));
            Process_Exciter_Sample (Ex_St, 50, False, S_In, Out_S);
            Ex_Diff := Ex_Diff + abs (Integer_64 (Out_S) - Integer_64 (S_In));
         end loop;
         Check (Ex_Diff > 100_000, "Exciter adds measurable harmonic clarity to high band");
      end;
   end Test_Supersampling_And_Reactive_Audio;

begin
   Test_Config_Roundtrip;
   Test_VFS_Paths;
   Test_KSLT_And_BC3;
   Test_Audio_DSP;
   Test_XML_Scaler;
   Test_AI_Core;
   Test_GMPK_Core;
   Test_KTSR_Core;
   Test_Features_14_To_18;
   Test_Features_19_To_22;
   Test_Live_Warp_Core;
   Test_Supersampling_And_Reactive_Audio;
   Put_Line ("ALL TESTS PASSED (" & Natural'Image (Passed) & " checks)");
end Run_Tests;
