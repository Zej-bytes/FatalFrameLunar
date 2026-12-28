pragma SPARK_Mode (Off);

with Ada.Unchecked_Conversion;
with Interfaces;              use Interfaces;
with Interfaces.C;            use Interfaces.C;
with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;
with Lunar_Types;             use Lunar_Types;
with Lunar_Config;            use Lunar_Config;
with Lunar_Audio_DSP;         use Lunar_Audio_DSP;
with Lunar_Win32_FFI;         use Lunar_Win32_FFI;
with Lunar_Hook_State;        use Lunar_Hook_State;
with Lunar_Telemetry;         use Lunar_Telemetry;

package body Lunar_XAudio_Hook is

   --  Verified XAudio2.8 / XAPO COM & struct definitions.
   --  !ruin: xaudio2.h wraps all XAudio2 structs in #pragma pack(push, 1).
   --  XAUDIO2_EFFECT_CHAIN.pEffectDescriptors MUST sit at byte offset +4 (not +8),
   --  otherwise xaudio2_9.dll dereferences garbage at SetEffectChain.
   XAPO_BUFFER_VALID  : constant Unsigned_32 := 1;
   E_NOINTERFACE      : constant Win_HRESULT := -2147467262; --  0x80004002
   E_POINTER          : constant Win_HRESULT := -2147467261; --  0x80004003
   E_OUTOFMEMORY      : constant Win_HRESULT := -2147024882; --  0x8007000E
   XAPO_E_FORMAT_UNSUPPORTED : constant Win_HRESULT := -2003173375; --  0x88970001

   --  IID_IUnknown = {00000000-0000-0000-C000-000000000046}
   IID_IUnknown : constant GUID :=
     (Data1 => 16#0000_0000#, Data2 => 16#0000#, Data3 => 16#0000#,
      Data4 => [char'Val (16#C0#), char'Val (16#00#), char'Val (16#00#), char'Val (16#00#),
                char'Val (16#00#), char'Val (16#00#), char'Val (16#00#), char'Val (16#46#)]);

   --  IID_IXAPO (XAudio2.8/2.9) = {A410B984-9839-4819-A0BE-2856AE6B3ADB}
   IID_IXAPO : constant GUID :=
     (Data1 => 16#A410_B984#, Data2 => 16#9839#, Data3 => 16#4819#,
      Data4 => [char'Val (16#A0#), char'Val (16#BE#), char'Val (16#28#), char'Val (16#56#),
                char'Val (16#AE#), char'Val (16#6B#), char'Val (16#3A#), char'Val (16#DB#)]);

   --  Custom CLSID for our mastering DSP XAPO
   CLSID_LunarMasterXAPO : constant GUID :=
     (Data1 => 16#5B14_9A21#, Data2 => 16#7C3E#, Data3 => 16#4D92#,
      Data4 => [char'Val (16#91#), char'Val (16#4F#), char'Val (16#22#), char'Val (16#8A#),
                char'Val (16#6C#), char'Val (16#31#), char'Val (16#E5#), char'Val (16#09#)]);

   type CoTaskMemAlloc_Fn is access function (Size : size_t) return Address
     with Convention => Stdcall;

   function Alloc_COM_Mem (Size : size_t) return Address is
      function To_Alloc is new Ada.Unchecked_Conversion (Address, CoTaskMemAlloc_Fn);
      HMod : constant Win_HModule := LoadLibraryA (To_C ("ole32.dll"));
      Fn_A : Address;
   begin
      if HMod = Null_Module then
         return Null_Address;
      end if;
      Fn_A := GetProcAddress (HMod, To_C ("CoTaskMemAlloc"));
      if Fn_A = Null_Address then
         return Null_Address;
      end if;
      return To_Alloc (Fn_A) (Size);
   end Alloc_COM_Mem;

   type WAVEFORMATEX is record
      wFormatTag      : Unsigned_16;
      nChannels       : Unsigned_16;
      nSamplesPerSec  : Unsigned_32;
      nAvgBytesPerSec : Unsigned_32;
      nBlockAlign     : Unsigned_16;
      wBitsPerSample  : Unsigned_16;
      cbSize          : Unsigned_16;
   end record with Convention => C;

   type WChar_256 is array (0 .. 255) of Unsigned_16 with Convention => C;

   --  Exact layout of XAPO_REGISTRATION_PROPERTIES from xapo.h (1068 bytes)
   type XAPO_REGISTRATION_PROPERTIES is record
      clsid                : GUID;
      FriendlyName         : WChar_256;
      CopyrightInfo        : WChar_256;
      MajorVersion         : Unsigned_32;
      MinorVersion         : Unsigned_32;
      Flags                : Unsigned_32;
      MinInputBufferCount  : Unsigned_32;
      MaxInputBufferCount  : Unsigned_32;
      MinOutputBufferCount : Unsigned_32;
      MaxOutputBufferCount : Unsigned_32;
   end record with Convention => C;

   type XAPO_LOCK_PARAM is record
      pFormat       : access constant WAVEFORMATEX;
      MaxFrameCount : Unsigned_32;
   end record with Convention => C;

   type XAPO_PROCESS_BUFFER is record
      pBuffer         : Address;
      BufferFlags     : Unsigned_32;
      ValidFrameCount : Unsigned_32;
   end record with Convention => C;

   --  Packed per xaudio2.h (#pragma pack(push, 1))
   type XAUDIO2_EFFECT_DESCRIPTOR is record
      pEffect        : Address;
      InitialState   : Win_BOOL;
      OutputChannels : Unsigned_32;
   end record with Convention => C;

   for XAUDIO2_EFFECT_DESCRIPTOR use record
      pEffect        at 0  range 0 .. 63;
      InitialState   at 8  range 0 .. 31;
      OutputChannels at 12 range 0 .. 31;
   end record;
   for XAUDIO2_EFFECT_DESCRIPTOR'Size use 128;

   --  Packed per xaudio2.h (#pragma pack(push, 1)): 12 bytes total!
   type XAUDIO2_EFFECT_CHAIN is record
      EffectCount        : Unsigned_32;
      pEffectDescriptors : Address;
   end record with Convention => C;

   for XAUDIO2_EFFECT_CHAIN use record
      EffectCount        at 0 range 0 .. 31;
      pEffectDescriptors at 4 range 0 .. 63;
   end record;
   for XAUDIO2_EFFECT_CHAIN'Size use 96;
   for XAUDIO2_EFFECT_CHAIN'Alignment use 1;

   --  COM IXAPO implementing #8 (Binaural), #9 (Sub-Bass + FDN Reverb),
   --  #17 (Spirit Radio), #23 (Reactive Horror Audio), and #24 (Hi-Fi Exciter)
   Max_XAPO_Channels : constant := 8;
   type State_Per_Channel is array (0 .. Max_XAPO_Channels - 1) of Biquad_State;
   type Radio_State_Per_Channel is array (0 .. Max_XAPO_Channels - 1) of Spirit_Radio_State;
   type Exciter_State_Per_Channel is array (0 .. Max_XAPO_Channels - 1) of Exciter_State;
   type XAPO_VTable_Array is array (0 .. 12) of Address with Convention => C;

   --  Static BSS FDN delay tank (~57 KB; kept off the real-time audio stack)
   G_FDN_State : FDN_Reverb_State;

   --  Lock-free XAPO live diagnostics flushed safely on the main game thread
   G_XAPO_Live_Calls   : Unsigned_64 := 0 with Volatile;
   G_XAPO_Logged_Live  : Boolean := False;
   G_XAPO_Lock_Rate    : Unsigned_32 := 48_000 with Volatile;
   G_XAPO_Lock_Ch      : Unsigned_32 := 2 with Volatile;

   type Lunar_XAPO_Object is record
      VTable           : access XAPO_VTable_Array;
      RefCount         : Unsigned_32 := 1;
      Channels         : Unsigned_32 := 2;
      Sample_Rate      : Unsigned_32 := 48_000;
      Smoothed_Tension : Tension_Level := 0;
      States           : State_Per_Channel := [others => (Z1 => 0, Z2 => 0)];
      Radio_States     : Radio_State_Per_Channel :=
        [others => (Prev_In => 0, HP_Out => 0, LP_Out => 0)];
      Exciter_States   : Exciter_State_Per_Channel :=
        [others => (Prev_In => 0, HP_In => 0, Prev_HP => 0, Prev_Shape => 0, DC_Block => 0)];
   end record with Convention => C;

   function Equal_GUID (A : Address; B : GUID) return Boolean is
   begin
      if A = Null_Address then
         return False;
      end if;
      declare
         G : GUID with Import, Address => A;
      begin
         return G.Data1 = B.Data1
           and then G.Data2 = B.Data2
           and then G.Data3 = B.Data3
           and then G.Data4 = B.Data4;
      end;
   end Equal_GUID;

   --  XAPO COM method callbacks
   function XAPO_QueryInterface
     (This : access Lunar_XAPO_Object;
      RIID : Address;
      OutP : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function XAPO_AddRef (This : access Lunar_XAPO_Object) return Unsigned_32
     with Convention => Stdcall;

   function XAPO_Release (This : access Lunar_XAPO_Object) return Unsigned_32
     with Convention => Stdcall;

   function XAPO_GetRegProps
     (This : access Lunar_XAPO_Object;
      OutP : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function XAPO_IsFormatSupported
     (This   : access Lunar_XAPO_Object;
      FmtA   : access constant WAVEFORMATEX;
      FmtB   : access constant WAVEFORMATEX;
      OutFmt : access Address) return Win_HRESULT
     with Convention => Stdcall;

   function XAPO_Initialize
     (This : access Lunar_XAPO_Object;
      Data : Address;
      Size : Unsigned_32) return Win_HRESULT
     with Convention => Stdcall;

   procedure XAPO_Reset (This : access Lunar_XAPO_Object)
     with Convention => Stdcall;

   function XAPO_LockForProcess
     (This    : access Lunar_XAPO_Object;
      InCnt   : Unsigned_32;
      InParms : access constant XAPO_LOCK_PARAM;
      OutCnt  : Unsigned_32;
      OutPrms : Address) return Win_HRESULT
     with Convention => Stdcall;

   procedure XAPO_UnlockForProcess (This : access Lunar_XAPO_Object)
     with Convention => Stdcall;

   procedure XAPO_Process
     (This    : access Lunar_XAPO_Object;
      InCnt   : Unsigned_32;
      InBufs  : access XAPO_PROCESS_BUFFER;
      OutCnt  : Unsigned_32;
      OutBufs : access XAPO_PROCESS_BUFFER;
      Enabled : Win_BOOL)
     with Convention => Stdcall;

   function XAPO_CalcFrames
     (This   : access Lunar_XAPO_Object;
      Frames : Unsigned_32) return Unsigned_32
     with Convention => Stdcall;

   function XAPO_QueryInterface
     (This : access Lunar_XAPO_Object;
      RIID : Address;
      OutP : access Address) return Win_HRESULT
   is
   begin
      if OutP = null then
         return E_POINTER;
      end if;
      --  Only claim IUnknown and IXAPO; reject IXAPOParameters so XAudio2
      --  never dispatches non-existent parameter methods on this vtable.
      if Equal_GUID (RIID, IID_IUnknown) or else Equal_GUID (RIID, IID_IXAPO) then
         This.RefCount := This.RefCount + 1;
         OutP.all := This.all'Address;
         return 0;
      end if;
      OutP.all := Null_Address;
      return E_NOINTERFACE;
   end XAPO_QueryInterface;

   function XAPO_AddRef (This : access Lunar_XAPO_Object) return Unsigned_32 is
   begin
      This.RefCount := This.RefCount + 1;
      return This.RefCount;
   end XAPO_AddRef;

   function XAPO_Release (This : access Lunar_XAPO_Object) return Unsigned_32 is
   begin
      if This.RefCount > 1 then
         This.RefCount := This.RefCount - 1;
      end if;
      return This.RefCount;
   end XAPO_Release;

   function XAPO_GetRegProps
     (This : access Lunar_XAPO_Object;
      OutP : access Address) return Win_HRESULT
   is
      pragma Unreferenced (This);
      Alloc_Sz : constant size_t := XAPO_REGISTRATION_PROPERTIES'Size / 8;
      Mem      : Address;
   begin
      if OutP = null then
         return E_POINTER;
      end if;
      Mem := Alloc_COM_Mem (Alloc_Sz);
      if Mem = Null_Address then
         OutP.all := Null_Address;
         return E_OUTOFMEMORY;
      end if;
      declare
         Props : XAPO_REGISTRATION_PROPERTIES with Import, Address => Mem;
      begin
         Props.clsid                := CLSID_LunarMasterXAPO;
         Props.FriendlyName         := [others => 0];
         Props.CopyrightInfo        := [others => 0];
         Props.MajorVersion         := 1;
         Props.MinorVersion         := 0;
         --  CHANNELS|FRAMERATE|BITSPERSAMPLE|BUFFERCOUNT|INPLACE_SUPPORTED|INPLACE_REQUIRED
         Props.Flags                := 16#0000_003F#;
         Props.MinInputBufferCount  := 1;
         Props.MaxInputBufferCount  := 1;
         Props.MinOutputBufferCount := 1;
         Props.MaxOutputBufferCount := 1;
      end;
      OutP.all := Mem;
      return 0; --  S_OK
   end XAPO_GetRegProps;

   function XAPO_IsFormatSupported
     (This   : access Lunar_XAPO_Object;
      FmtA   : access constant WAVEFORMATEX;
      FmtB   : access constant WAVEFORMATEX;
      OutFmt : access Address) return Win_HRESULT
   is
      pragma Unreferenced (This, FmtA);
   begin
      if OutFmt /= null then
         OutFmt.all := Null_Address;
      end if;
      if FmtB /= null then
         --  Require 32-bit IEEE float (tag=3 or extensible 0xFFFE) and 1..8 channels
         if FmtB.nChannels = 0 or else FmtB.nChannels > Max_XAPO_Channels then
            return XAPO_E_FORMAT_UNSUPPORTED;
         end if;
         if FmtB.wBitsPerSample /= 32 then
            return XAPO_E_FORMAT_UNSUPPORTED;
         end if;
      end if;
      return 0; --  S_OK
   end XAPO_IsFormatSupported;

   function XAPO_Initialize
     (This : access Lunar_XAPO_Object;
      Data : Address;
      Size : Unsigned_32) return Win_HRESULT
   is
      pragma Unreferenced (This, Data, Size);
   begin
      return 0;
   end XAPO_Initialize;

   procedure XAPO_Reset (This : access Lunar_XAPO_Object) is
   begin
      This.States := [others => (Z1 => 0, Z2 => 0)];
      This.Radio_States := [others => (Prev_In => 0, HP_Out => 0, LP_Out => 0)];
      This.Exciter_States :=
        [others => (Prev_In => 0, HP_In => 0, Prev_HP => 0, Prev_Shape => 0, DC_Block => 0)];
      G_FDN_State.D0 := [others => 0];
      G_FDN_State.D1 := [others => 0];
      G_FDN_State.D2 := [others => 0];
      G_FDN_State.D3 := [others => 0];
      G_FDN_State.LP0 := 0;
      G_FDN_State.LP1 := 0;
      G_FDN_State.LP2 := 0;
      G_FDN_State.LP3 := 0;
   end XAPO_Reset;

   function XAPO_LockForProcess
     (This    : access Lunar_XAPO_Object;
      InCnt   : Unsigned_32;
      InParms : access constant XAPO_LOCK_PARAM;
      OutCnt  : Unsigned_32;
      OutPrms : Address) return Win_HRESULT
   is
      pragma Unreferenced (OutCnt, OutPrms);
   begin
      if InCnt > 0 and then InParms /= null and then InParms.pFormat /= null then
         declare
            Ch : constant Unsigned_32 := Unsigned_32 (InParms.pFormat.nChannels);
            SR : constant Unsigned_32 := InParms.pFormat.nSamplesPerSec;
         begin
            if Ch >= 1 and then Ch <= Max_XAPO_Channels then
               This.Channels := Ch;
               G_XAPO_Lock_Ch := Ch;
            end if;
            if SR >= 22_050 and then SR <= 192_000 then
               This.Sample_Rate := SR;
               G_XAPO_Lock_Rate := SR;
            end if;
         end;
      end if;
      XAPO_Reset (This);
      return 0;
   end XAPO_LockForProcess;

   procedure XAPO_UnlockForProcess (This : access Lunar_XAPO_Object) is
      pragma Unreferenced (This);
   begin
      null;
   end XAPO_UnlockForProcess;

   function Float_To_Unit_Q24 (X : Interfaces.C.C_float) return Unit_Sample is
   begin
      if not X'Valid then
         return 0;
      elsif X >= 1.0 then
         return Q24_One;
      elsif X <= -1.0 then
         return -Q24_One;
      else
         return Unit_Sample (Integer_64 (Float (X) * Float (Q24_One)));
      end if;
   end Float_To_Unit_Q24;

   function Unit_Q24_To_Float (S : Unit_Sample) return Interfaces.C.C_float is
     (Interfaces.C.C_float (Float (S) / Float (Q24_One)));

   procedure XAPO_Process
     (This    : access Lunar_XAPO_Object;
      InCnt   : Unsigned_32;
      InBufs  : access XAPO_PROCESS_BUFFER;
      OutCnt  : Unsigned_32;
      OutBufs : access XAPO_PROCESS_BUFFER;
      Enabled : Win_BOOL)
   is
      pragma Unreferenced (OutCnt, OutBufs);
      Cfg : constant Mod_Config := Current_Config;
   begin
      if Enabled = 0 or else InCnt = 0 or else InBufs = null then
         return;
      end if;
      if InBufs.BufferFlags /= XAPO_BUFFER_VALID
        or else InBufs.pBuffer = Null_Address
        or else InBufs.ValidFrameCount = 0
      then
         return;
      end if;

      G_XAPO_Live_Calls := G_XAPO_Live_Calls + 1;

      --  F8 Live A/B Vanilla Bypass toggles audio DSP cleanly alongside visuals
      if Is_AB_Bypass_Active then
         return;
      end if;

      if (not Cfg.Enable_Sub_Bass_Boost)
        and then not Cfg.Enable_Reverb_Tuning
        and then not Cfg.Enable_Audio_Exciter
        and then Cfg.Spatial_Mode /= Spatial_Binaural
        and then Cfg.Spirit_Radio_Mode /= Radio_Full_Telephone
        and then not Cfg.Enable_Reactive_Audio
      then
         return;
      end if;

      declare
         Ch          : constant Natural := Natural (This.Channels);
         Frames      : constant Natural := Natural (InBufs.ValidFrameCount);
         Total       : constant Natural := Frames * Ch;
         SR_Hz       : constant Audio_Sample_Rate_Hz :=
           (if This.Sample_Rate >= 22_050 and then This.Sample_Rate <= 192_000
            then Audio_Sample_Rate_Hz (This.Sample_Rate) else 48_000);
         Is_96k      : constant Boolean := (SR_Hz >= 80_000);
         Ctx         : constant Live_Horror_Audio_Context :=
           Read_Live_Horror_Audio_Context;
         Ghost_On    : constant Boolean :=
           Cfg.Enable_Reactive_Audio and then Cfg.Enable_Ghost_Audio_Scale;
         Room_On     : constant Boolean :=
           Cfg.Enable_Reactive_Audio and then Cfg.Enable_Room_Acoustics;
         Target_Tens : constant Tension_Level :=
           (if Ghost_On and then Ctx.Ghost_Active
            then Compute_Ghost_Tension
                   (Ctx.Nearest_Dist_Cm, Ctx.Any_Blossoming, Cfg.Reactive_Audio_Pct)
            else 0);
         Base_Gain   : constant Sub_Bass_Gain_Tenth_dB :=
           (if Cfg.Enable_Sub_Bass_Boost then Cfg.Sub_Bass_Gain_Tenths else 0);
         Eff_Gain    : Sub_Bass_Gain_Tenth_dB;
         Eff_Cross   : Small_Percent;
         Radio_Mix   : Tension_Level := 0;
         Run_Sub     : Boolean;
         Run_Exciter : constant Boolean :=
           Cfg.Enable_Audio_Exciter and then Cfg.Audio_Exciter_Pct > 0;
         FDN_Parms   : FDN_Reverb_Params;
         Run_FDN     : Boolean;
         Coeffs      : Biquad_Coeffs;
         PCM         : array (0 .. Total - 1) of Interfaces.C.C_float
           with Import, Address => InBufs.pBuffer;
      begin
         if Total = 0 or else Ch = 0 or else Ch > Max_XAPO_Channels then
            return;
         end if;

         --  Zipper-free slew (~0.5s ramp across 10 ms XAudio2 audio quanta)
         This.Smoothed_Tension := Slew_Tension (This.Smoothed_Tension, Target_Tens, 20);
         Eff_Gain :=
           (if Ghost_On
            then Compute_Reactive_Sub_Bass_Gain (Base_Gain, This.Smoothed_Tension)
            else Base_Gain);
         Run_Sub := (Eff_Gain > 0);
         if Run_Sub then
            Coeffs := Design_Low_Shelf (Cfg.Sub_Bass_Freq, Eff_Gain, SR_Hz);
         end if;

         --  Built-in Hadamard FDN Room Reverb (active whenever native XAudio2FX
         --  Reverb is absent, giving genuine room-adaptive & reactive acoustics)
         FDN_Parms := Compute_FDN_Reverb_Params
           (Room_Class      => Classify_Room_Acoustics (Ctx.Room_ID),
            Enable_Room     => Room_On,
            Tension         => This.Smoothed_Tension,
            Enable_Ghost    => Ghost_On,
            Enable_Reverb   => Cfg.Enable_Reverb_Tuning,
            Wet_Scale_Pct   => Cfg.Reverb_Wet_Scale_Pct,
            Decay_Scale_Pct => Cfg.Reverb_Decay_Scale_Pct);
         Run_FDN := (FDN_Parms.Wet_Q10 > 0) and then (Ch >= 2);

         if Cfg.Spirit_Radio_Mode = Radio_Full_Telephone then
            Radio_Mix := 1000;
         elsif Ghost_On and then This.Smoothed_Tension > 120 then
            --  Subtle paranormal Spirit Radio texture (0%..38% wet) as ghost stalks/Blossoms
            Radio_Mix := ((This.Smoothed_Tension - 120) * 380) / 880;
         end if;

         Eff_Cross :=
           (if Ghost_On
            then Compute_Reactive_Crossfeed (Cfg.Binaural_Crossfeed_Pct, This.Smoothed_Tension)
            else Cfg.Binaural_Crossfeed_Pct);

         for F in 0 .. Frames - 1 loop
            declare
               Base : constant Natural := F * Ch;
            begin
               if Run_Sub then
                  for C in 0 .. Ch - 1 loop
                     declare
                        In_S  : constant Unit_Sample := Float_To_Unit_Q24 (PCM (Base + C));
                        Out_S : Unit_Sample;
                     begin
                        Process_Low_Shelf_Sample (Coeffs, This.States (C), In_S, Out_S);
                        PCM (Base + C) := Unit_Q24_To_Float (Out_S);
                     end;
                  end loop;
               end if;

               if Run_Exciter then
                  for C in 0 .. Ch - 1 loop
                     --  Skip LFE (.1) channel index 3 on 5.1/7.1 surround mixes
                     if not (Ch >= 6 and then C = 3) then
                        declare
                           In_S  : constant Unit_Sample := Float_To_Unit_Q24 (PCM (Base + C));
                           Out_S : Unit_Sample;
                        begin
                           Process_Exciter_Sample
                             (This.Exciter_States (C), Cfg.Audio_Exciter_Pct, Is_96k, In_S, Out_S);
                           PCM (Base + C) := Unit_Q24_To_Float (Out_S);
                        end;
                     end if;
                  end loop;
               end if;

               if Run_FDN then
                  declare
                     L_In  : constant Unit_Sample := Float_To_Unit_Q24 (PCM (Base));
                     R_In  : constant Unit_Sample := Float_To_Unit_Q24 (PCM (Base + 1));
                     L_Out, R_Out : Unit_Sample;
                  begin
                     Process_FDN_Reverb_Stereo
                       (G_FDN_State, FDN_Parms, Is_96k, L_In, R_In, L_Out, R_Out);
                     PCM (Base)     := Unit_Q24_To_Float (L_Out);
                     PCM (Base + 1) := Unit_Q24_To_Float (R_Out);
                     --  Add subtle diffuse reverb tail to surround rear/side channels on 5.1/7.1
                     if Ch >= 6 then
                        declare
                           Wet_L : constant Interfaces.C.C_float :=
                             (Unit_Q24_To_Float (L_Out) - Unit_Q24_To_Float (L_In)) * 0.65;
                           Wet_R : constant Interfaces.C.C_float :=
                             (Unit_Q24_To_Float (R_Out) - Unit_Q24_To_Float (R_In)) * 0.65;
                        begin
                           PCM (Base + 4) := Unit_Q24_To_Float
                             (Float_To_Unit_Q24 (PCM (Base + 4) + Wet_L));
                           PCM (Base + 5) := Unit_Q24_To_Float
                             (Float_To_Unit_Q24 (PCM (Base + 5) + Wet_R));
                           if Ch >= 8 then
                              PCM (Base + 6) := Unit_Q24_To_Float
                                (Float_To_Unit_Q24 (PCM (Base + 6) + Wet_L * 0.8));
                              PCM (Base + 7) := Unit_Q24_To_Float
                                (Float_To_Unit_Q24 (PCM (Base + 7) + Wet_R * 0.8));
                           end if;
                        end;
                     end if;
                  end;
               end if;

               if Radio_Mix > 0 then
                  for C in 0 .. Ch - 1 loop
                     declare
                        In_S    : constant Unit_Sample := Float_To_Unit_Q24 (PCM (Base + C));
                        Radio_S : Unit_Sample;
                        Out_S   : Unit_Sample;
                     begin
                        Process_Spirit_Radio_Sample (This.Radio_States (C), In_S, Radio_S);
                        if Radio_Mix = 1000 then
                           Out_S := Radio_S;
                        else
                           Out_S := Blend_Spirit_Radio_Sample (In_S, Radio_S, Radio_Mix);
                        end if;
                        PCM (Base + C) := Unit_Q24_To_Float (Out_S);
                     end;
                  end loop;
               end if;

               if Cfg.Spatial_Mode = Spatial_Binaural and then Ch >= 2 then
                  declare
                     L_In  : constant Unit_Sample := Float_To_Unit_Q24 (PCM (Base));
                     R_In  : constant Unit_Sample := Float_To_Unit_Q24 (PCM (Base + 1));
                     L_Out, R_Out : Unit_Sample;
                  begin
                     Process_Binaural_Crossfeed (L_In, R_In, Eff_Cross, L_Out, R_Out);
                     PCM (Base)     := Unit_Q24_To_Float (L_Out);
                     PCM (Base + 1) := Unit_Q24_To_Float (R_Out);
                  end;
               end if;
            end;
         end loop;
      end;
   exception
      when others =>
         null;
   end XAPO_Process;

   function XAPO_CalcFrames
     (This   : access Lunar_XAPO_Object;
      Frames : Unsigned_32) return Unsigned_32
   is
      pragma Unreferenced (This);
   begin
      return Frames;
   end XAPO_CalcFrames;

   G_XAPO_VTable : aliased XAPO_VTable_Array :=
     [0  => XAPO_QueryInterface'Address,
      1  => XAPO_AddRef'Address,
      2  => XAPO_Release'Address,
      3  => XAPO_GetRegProps'Address,
      4  => XAPO_IsFormatSupported'Address,
      5  => XAPO_IsFormatSupported'Address,
      6  => XAPO_Initialize'Address,
      7  => XAPO_Reset'Address,
      8  => XAPO_LockForProcess'Address,
      9  => XAPO_UnlockForProcess'Address,
      10 => XAPO_Process'Address,
      11 => XAPO_CalcFrames'Address,
      12 => XAPO_CalcFrames'Address];

   G_Master_XAPO : aliased Lunar_XAPO_Object :=
     (VTable           => G_XAPO_VTable'Access,
      RefCount         => 1,
      Channels         => 2,
      Sample_Rate      => 48_000,
      Smoothed_Tension => 0,
      States           => [others => (Z1 => 0, Z2 => 0)],
      Radio_States     => [others => (Prev_In => 0, HP_Out => 0, LP_Out => 0)],
      Exciter_States   =>
        [others => (Prev_In => 0, HP_In => 0, Prev_HP => 0, Prev_Shape => 0, DC_Block => 0)]);

   --  #17 Wii Remote Speaker BandPass filter parameters (packed per xaudio2.h)
   XAUDIO2_VOICE_USEFILTER : constant Unsigned_32 := 16#0002#;
   type XAUDIO2_FILTER_PARAMETERS is record
      Filter_Type : Unsigned_32 := 1; --  BandPassFilter
      Frequency   : Interfaces.C.C_float := 0.1504; --  ~1150 Hz @ 48 kHz
      OneOverQ    : Interfaces.C.C_float := 0.70;
   end record with Convention => C;

   type CreateSourceVoice_Fn is access function
     (This       : Address;
      OutVoice   : access Address;
      SrcFormat  : access constant WAVEFORMATEX;
      Flags      : Unsigned_32;
      MaxFreqRat : Interfaces.C.C_float;
      Callback   : Address;
      SendList   : Address;
      EffectCh   : Address) return Win_HRESULT with Convention => Stdcall;

   type SetFilterParams_Fn is access function
     (This   : Address;
      Params : access constant XAUDIO2_FILTER_PARAMETERS;
      OpSet  : Unsigned_32) return Win_HRESULT with Convention => Stdcall;

   type XAudio2Create_Fn is access function
     (OutXA2    : access Address;
      Flags     : Unsigned_32;
      Processor : Unsigned_32) return Win_HRESULT with Convention => Stdcall;

   type CreateSubmixVoice_Fn is access function
     (This       : Address;
      OutVoice   : access Address;
      InputCh    : Unsigned_32;
      InputRate  : Unsigned_32;
      Flags      : Unsigned_32;
      Stage      : Unsigned_32;
      SendList   : Address;
      EffectCh   : Address) return Win_HRESULT with Convention => Stdcall;

   type CreateMasteringVoice_Fn is access function
     (This       : Address;
      OutVoice   : access Address;
      InputCh    : Unsigned_32;
      InputRate  : Unsigned_32;
      Flags      : Unsigned_32;
      DeviceId   : Address;
      EffectCh   : Address;
      StreamCat  : Unsigned_32) return Win_HRESULT with Convention => Stdcall;

   type GetVoiceDetails_Fn is access procedure
     (This    : Address;
      Details : Address) with Convention => Stdcall;

   type SetEffectChain_Fn is access function
     (This  : Address;
      Chain : access XAUDIO2_EFFECT_CHAIN) return Win_HRESULT with Convention => Stdcall;

   type SetEffectParams_Fn is access function
     (This     : Address;
      Index    : Unsigned_32;
      Params   : Address;
      ByteSize : Unsigned_32;
      OpSet    : Unsigned_32) return Win_HRESULT with Convention => Stdcall;

   --  Packed per xaudio2.h (#pragma pack(push, 1))
   type XAUDIO2_VOICE_DETAILS is record
      CreationFlags   : Unsigned_32;
      ActiveFlags     : Unsigned_32;
      InputChannels   : Unsigned_32;
      InputSampleRate : Unsigned_32;
   end record with Convention => C;

   Orig_XAudio2Create      : XAudio2Create_Fn        := null;
   Orig_CreateSource       : CreateSourceVoice_Fn    := null;
   Orig_CreateSubmix       : CreateSubmixVoice_Fn    := null;
   Orig_CreateMastering    : CreateMasteringVoice_Fn := null;
   Orig_Master_SetChain    : SetEffectChain_Fn       := null;
   Orig_SetEffectParams    : SetEffectParams_Fn      := null;
   Orig_Submix_SetEffParms : SetEffectParams_Fn      := null;
   G_Master_Voice_Ptr      : Address                 := Null_Address;
   G_Master_Actual_Ch      : Unsigned_32             := 2;
   G_Logged_Reverb         : Boolean                 := False;
   G_Logged_Radio_Voice    : Boolean                 := False;

   --  Cached active XAudio2FX Reverb voice for main-thread room/tension updates
   G_Reverb_Cached         : Boolean                 := False;
   G_Reverb_Voice          : Address                 := Null_Address;
   G_Reverb_Orig_Fn        : SetEffectParams_Fn      := null;
   G_Reverb_Index          : Unsigned_32             := 0;
   G_Reverb_Base_Raw       : Byte_Array (0 .. 56)    := [others => 0];
   G_Last_Rev_Sync_Ms      : Unsigned_64             := 0;
   G_Last_Rev_Room_Class   : Acoustic_Room_Class     := Acoustic_Normal;
   G_Last_Rev_Tens_Bucket  : Natural                 := 0;

   function To_XA2Create  is new Ada.Unchecked_Conversion (Address, XAudio2Create_Fn);
   function To_CreateSV   is new Ada.Unchecked_Conversion (Address, CreateSourceVoice_Fn);
   function To_SetFilter  is new Ada.Unchecked_Conversion (Address, SetFilterParams_Fn);
   function To_CreateSM   is new Ada.Unchecked_Conversion (Address, CreateSubmixVoice_Fn);
   function To_CreateMV   is new Ada.Unchecked_Conversion (Address, CreateMasteringVoice_Fn);
   function To_GetDetails is new Ada.Unchecked_Conversion (Address, GetVoiceDetails_Fn);
   function To_SetChain   is new Ada.Unchecked_Conversion (Address, SetEffectChain_Fn);
   function To_SetEffParm is new Ada.Unchecked_Conversion (Address, SetEffectParams_Fn);

   function Get_VT (Obj : Address; Slot : Natural) return Address is
      VT : Address with Import, Address => Obj;
      Fn : Address with Import, Address => VT + Storage_Offset (Slot) * 8;
   begin
      return Fn;
   end Get_VT;

   --  Shared #9 / #23 helper: scale 57-byte packed XAUDIO2FX_REVERB_PARAMETERS
   function Apply_Reverb_Scaling
     (Orig_Fn  : SetEffectParams_Fn;
      This     : Address;
      Index    : Unsigned_32;
      Params   : Address;
      ByteSize : Unsigned_32;
      OpSet    : Unsigned_32) return Win_HRESULT
   is
      Cfg : constant Mod_Config := Current_Config;
   begin
      if Params /= Null_Address and then ByteSize = 57 then
         declare
            Raw  : aliased Byte_Array (0 .. 56);
            Src  : Byte_Array (0 .. 56) with Import, Address => Params;
            function U32_To_F32 is new Ada.Unchecked_Conversion (Unsigned_32, Interfaces.C.C_float);
            function F32_To_U32 is new Ada.Unchecked_Conversion (Interfaces.C.C_float, Unsigned_32);
            Wet_F : constant Interfaces.C.C_float := U32_To_F32 (Read_U32_LE (Src, 0));
            Dec_F : constant Interfaces.C.C_float := U32_To_F32 (Read_U32_LE (Src, 41));
         begin
            Raw := Src;
            if Wet_F'Valid and then Dec_F'Valid
              and then Wet_F >= 0.0 and then Wet_F <= 100.0
              and then Dec_F >= 0.1 and then Dec_F <= 20.0
            then
               --  Cache base retail reverb parameters for safe main-thread reactive updates
               G_Reverb_Voice    := This;
               G_Reverb_Orig_Fn  := Orig_Fn;
               G_Reverb_Index    := Index;
               G_Reverb_Base_Raw := Src;
               G_Reverb_Cached   := True;

               if Cfg.Enable_Reverb_Tuning or else Cfg.Enable_Reactive_Audio then
                  declare
                     Ctx        : constant Live_Horror_Audio_Context :=
                       Read_Live_Horror_Audio_Context;
                     Base_Wet_P : constant Percent_Range :=
                       (if Cfg.Enable_Reverb_Tuning then Cfg.Reverb_Wet_Scale_Pct else 100);
                     Base_Dec_P : constant Percent_Range :=
                       (if Cfg.Enable_Reverb_Tuning then Cfg.Reverb_Decay_Scale_Pct else 100);
                     R_Class    : constant Acoustic_Room_Class :=
                       Classify_Room_Acoustics (Ctx.Room_ID);
                     Tens       : constant Tension_Level :=
                       (if Cfg.Enable_Reactive_Audio
                          and then Cfg.Enable_Ghost_Audio_Scale
                          and then Ctx.Ghost_Active
                        then Compute_Ghost_Tension
                               (Ctx.Nearest_Dist_Cm, Ctx.Any_Blossoming, Cfg.Reactive_Audio_Pct)
                        else 0);
                     Dyn_Scales : constant Reactive_Reverb_Scales :=
                       (if Cfg.Enable_Reactive_Audio
                        then Compute_Reactive_Reverb_Scales
                               (Base_Wet     => Base_Wet_P,
                                Base_Decay   => Base_Dec_P,
                                Room_Class   => R_Class,
                                Enable_Room  => Cfg.Enable_Room_Acoustics,
                                Tension      => Tens,
                                Enable_Ghost => Cfg.Enable_Ghost_Audio_Scale)
                        else (Wet_Scale_Pct => Base_Wet_P, Decay_Scale_Pct => Base_Dec_P));
                     Scaled     : constant Scaled_Reverb_Params :=
                       Scale_Reverb
                         (Base_Wet_Tenths => Reverb_Wet_Dry_Tenths (Natural (Float (Wet_F) * 10.0)),
                          Base_Decay_Ms   => Reverb_Decay_Millis (Positive (Float (Dec_F) * 1000.0)),
                          Wet_Scale_Pct   => Dyn_Scales.Wet_Scale_Pct,
                          Decay_Scale_Pct => Dyn_Scales.Decay_Scale_Pct);
                     New_Wet    : constant Interfaces.C.C_float :=
                       Interfaces.C.C_float (Float (Scaled.Wet_Dry_Tenths) / 10.0);
                     New_Dec    : constant Interfaces.C.C_float :=
                       Interfaces.C.C_float (Float (Scaled.Decay_Millis) / 1000.0);
                  begin
                     Write_U32_LE (Raw, 0, F32_To_U32 (New_Wet));
                     Write_U32_LE (Raw, 41, F32_To_U32 (New_Dec));
                     G_Last_Rev_Room_Class  := R_Class;
                     G_Last_Rev_Tens_Bucket := Tens / 100;
                     if not G_Logged_Reverb then
                        G_Logged_Reverb := True;
                        Log_Line ("XAudio2: Reverb tuning active (Wet="
                                  & Natural'Image (Dyn_Scales.Wet_Scale_Pct) & "% Decay="
                                  & Natural'Image (Dyn_Scales.Decay_Scale_Pct) & "%)");
                     end if;
                     return Orig_Fn (This, Index, Raw (0)'Address, ByteSize, OpSet);
                  end;
               end if;
            end if;
         end;
      end if;

      return Orig_Fn (This, Index, Params, ByteSize, OpSet);
   exception
      when others =>
         return Orig_Fn (This, Index, Params, ByteSize, OpSet);
   end Apply_Reverb_Scaling;

   --  Called safely on the main game thread (never inside XAPO_Process)
   procedure Sync_Reactive_Reverb is
      Now : constant Unsigned_64 := GetTickCount64;
      Cfg : Mod_Config;
   begin
      --  Log first verified live XAPO audio callback safely from the game thread
      if not G_XAPO_Logged_Live and then G_XAPO_Live_Calls > 0 then
         G_XAPO_Logged_Live := True;
         Cfg := Current_Config;
         Log_Line ("XAudio2: Master XAPO processing LIVE ("
                   & Unsigned_32'Image (G_XAPO_Lock_Rate) & " Hz,"
                   & Unsigned_32'Image (G_XAPO_Lock_Ch) & " ch, FDN_Reverb="
                   & (if Cfg.Enable_Reverb_Tuning or else Cfg.Enable_Room_Acoustics then "ON" else "OFF")
                   & ", Exciter="
                   & (if Cfg.Enable_Audio_Exciter then Natural'Image (Cfg.Audio_Exciter_Pct) & "%" else "OFF")
                   & ", SubBass=" & Natural'Image (Cfg.Sub_Bass_Gain_Tenths) & "dB/10)");
         Record_Patch_Status
           ("Audio", "Master_XAPO_Live", 0, "active",
            Unsigned_32'Image (G_XAPO_Lock_Rate) & "Hz "
            & Unsigned_32'Image (G_XAPO_Lock_Ch) & "ch");
      end if;

      if not G_Reverb_Cached
        or else G_Reverb_Voice = Null_Address
        or else G_Reverb_Orig_Fn = null
        or else Now - G_Last_Rev_Sync_Ms < 250
      then
         return;
      end if;

      Cfg := Current_Config;
      if not Cfg.Enable_Reactive_Audio then
         return;
      end if;

      declare
         Ctx     : constant Live_Horror_Audio_Context := Read_Live_Horror_Audio_Context;
         R_Class : constant Acoustic_Room_Class := Classify_Room_Acoustics (Ctx.Room_ID);
         Tens    : constant Tension_Level :=
           (if Cfg.Enable_Ghost_Audio_Scale and then Ctx.Ghost_Active
            then Compute_Ghost_Tension
                   (Ctx.Nearest_Dist_Cm, Ctx.Any_Blossoming, Cfg.Reactive_Audio_Pct)
            else 0);
         Bucket  : constant Natural := Tens / 100;
      begin
         if R_Class = G_Last_Rev_Room_Class and then Bucket = G_Last_Rev_Tens_Bucket then
            return;
         end if;
         G_Last_Rev_Sync_Ms := Now;
         declare
            Base_Copy : aliased Byte_Array (0 .. 56) := G_Reverb_Base_Raw;
            HR        : constant Win_HRESULT :=
              Apply_Reverb_Scaling
                (G_Reverb_Orig_Fn, G_Reverb_Voice, G_Reverb_Index,
                 Base_Copy (0)'Address, 57, 0);
            pragma Unreferenced (HR);
         begin
            null;
         end;
      end;
   exception
      when others =>
         null;
   end Sync_Reactive_Reverb;

   function Hooked_SetEffectParameters
     (This     : Address;
      Index    : Unsigned_32;
      Params   : Address;
      ByteSize : Unsigned_32;
      OpSet    : Unsigned_32) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_SetEffectParameters
     (This     : Address;
      Index    : Unsigned_32;
      Params   : Address;
      ByteSize : Unsigned_32;
      OpSet    : Unsigned_32) return Win_HRESULT is
     (Apply_Reverb_Scaling (Orig_SetEffectParams, This, Index, Params, ByteSize, OpSet));

   function Hooked_Submix_SetEffectParameters
     (This     : Address;
      Index    : Unsigned_32;
      Params   : Address;
      ByteSize : Unsigned_32;
      OpSet    : Unsigned_32) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_Submix_SetEffectParameters
     (This     : Address;
      Index    : Unsigned_32;
      Params   : Address;
      ByteSize : Unsigned_32;
      OpSet    : Unsigned_32) return Win_HRESULT is
     (Apply_Reverb_Scaling (Orig_Submix_SetEffParms, This, Index, Params, ByteSize, OpSet));

   --  #17 Wii Remote Speaker filter on mono voice/whisper SourceVoices
   function Hooked_CreateSourceVoice
     (This       : Address;
      OutVoice   : access Address;
      SrcFormat  : access constant WAVEFORMATEX;
      Flags      : Unsigned_32;
      MaxFreqRat : Interfaces.C.C_float;
      Callback   : Address;
      SendList   : Address;
      EffectCh   : Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateSourceVoice
     (This       : Address;
      OutVoice   : access Address;
      SrcFormat  : access constant WAVEFORMATEX;
      Flags      : Unsigned_32;
      MaxFreqRat : Interfaces.C.C_float;
      Callback   : Address;
      SendList   : Address;
      EffectCh   : Address) return Win_HRESULT
   is
      Cfg        : constant Mod_Config := Current_Config;
      Use_Radio  : constant Boolean :=
        Cfg.Spirit_Radio_Mode = Radio_Voices_Wii_Remote
        and then SrcFormat /= null
        and then SrcFormat.nChannels = 1;
      Adj_Flags  : constant Unsigned_32 :=
        (if Use_Radio then Flags or XAUDIO2_VOICE_USEFILTER else Flags);
      HR         : constant Win_HRESULT :=
        Orig_CreateSource
          (This, OutVoice, SrcFormat, Adj_Flags, MaxFreqRat, Callback, SendList, EffectCh);
   begin
      if Use_Radio and then HR >= 0
        and then OutVoice /= null and then OutVoice.all /= Null_Address
      then
         declare
            FP  : aliased constant XAUDIO2_FILTER_PARAMETERS :=
              (Filter_Type => 1, Frequency => 0.1504, OneOverQ => 0.70);
            HR2 : Win_HRESULT;
            pragma Unreferenced (HR2);
         begin
            --  IXAudio2Voice::SetFilterParameters is vtable slot 14
            HR2 := To_SetFilter (Get_VT (OutVoice.all, 14)) (OutVoice.all, FP'Access, 0);
            if not G_Logged_Radio_Voice then
               G_Logged_Radio_Voice := True;
               Log_Line ("XAudio2: Wii-Style Spirit Radio bandpass active on mono voices");
            end if;
         end;
      end if;
      return HR;
   exception
      when others =>
         return Orig_CreateSource
           (This, OutVoice, SrcFormat, Flags, MaxFreqRat, Callback, SendList, EffectCh);
   end Hooked_CreateSourceVoice;

   function Hooked_CreateSubmixVoice
     (This       : Address;
      OutVoice   : access Address;
      InputCh    : Unsigned_32;
      InputRate  : Unsigned_32;
      Flags      : Unsigned_32;
      Stage      : Unsigned_32;
      SendList   : Address;
      EffectCh   : Address) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateSubmixVoice
     (This       : Address;
      OutVoice   : access Address;
      InputCh    : Unsigned_32;
      InputRate  : Unsigned_32;
      Flags      : Unsigned_32;
      Stage      : Unsigned_32;
      SendList   : Address;
      EffectCh   : Address) return Win_HRESULT
   is
      HR : constant Win_HRESULT :=
        Orig_CreateSubmix
          (This, OutVoice, InputCh, InputRate, Flags, Stage, SendList, EffectCh);
   begin
      if HR >= 0 and then OutVoice /= null and then OutVoice.all /= Null_Address then
         declare
            Orig_SE : Address;
         begin
            --  IXAudio2SubmixVoice::SetEffectParameters is vtable slot 6
            if Orig_Submix_SetEffParms = null
              and then Hook_VTable_Slot
                (OutVoice.all, 6, Hooked_Submix_SetEffectParameters'Address, Orig_SE)
            then
               Orig_Submix_SetEffParms := To_SetEffParm (Orig_SE);
               Log_Line ("XAudio2: Hooked IXAudio2SubmixVoice::SetEffectParameters (Reverb)");
            end if;
         end;
      end if;
      return HR;
   end Hooked_CreateSubmixVoice;

   --  Guard MasteringVoice::SetEffectChain so the game cannot silently drop G_Master_XAPO
   function Hooked_Master_SetEffectChain
     (This  : Address;
      Chain : access XAUDIO2_EFFECT_CHAIN) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_Master_SetEffectChain
     (This  : Address;
      Chain : access XAUDIO2_EFFECT_CHAIN) return Win_HRESULT
   is
   begin
      if This = G_Master_Voice_Ptr
        and then (Chain = null or else Chain.EffectCount = 0)
      then
         declare
            Desc : aliased XAUDIO2_EFFECT_DESCRIPTOR :=
              (pEffect        => G_Master_XAPO'Address,
               InitialState   => 1,
               OutputChannels => G_Master_Actual_Ch);
            Keep : aliased XAUDIO2_EFFECT_CHAIN :=
              (EffectCount        => 1,
               pEffectDescriptors => Desc'Address);
         begin
            Log_Line ("XAudio2: Prevented MasteringVoice::SetEffectChain(NULL) from removing DSP");
            return Orig_Master_SetChain (This, Keep'Access);
         end;
      end if;
      return Orig_Master_SetChain (This, Chain);
   exception
      when others =>
         return Orig_Master_SetChain (This, Chain);
   end Hooked_Master_SetEffectChain;

   --  #8 + #9 + #23 + #24: Override Mastering Voice channels/rate & attach Master XAPO
   function Hooked_CreateMasteringVoice
     (This       : Address;
      OutVoice   : access Address;
      InputCh    : Unsigned_32;
      InputRate  : Unsigned_32;
      Flags      : Unsigned_32;
      DeviceId   : Address;
      EffectCh   : Address;
      StreamCat  : Unsigned_32) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_CreateMasteringVoice
     (This       : Address;
      OutVoice   : access Address;
      InputCh    : Unsigned_32;
      InputRate  : Unsigned_32;
      Flags      : Unsigned_32;
      DeviceId   : Address;
      EffectCh   : Address;
      StreamCat  : Unsigned_32) return Win_HRESULT
   is
      Cfg  : constant Mod_Config := Current_Config;
      Ch   : Unsigned_32 := InputCh;
      Rate : Unsigned_32 := InputRate;
      HR   : Win_HRESULT;
   begin
      case Cfg.Spatial_Mode is
         when Spatial_Force_5_1 =>
            Ch := 6;
         when Spatial_Force_7_1 =>
            Ch := 8;
         when Spatial_Vanilla | Spatial_Binaural =>
            null;
      end case;

      if Cfg.Audio_Rate_Mode = Audio_Rate_HiRes_96k then
         Rate := 96_000;
      end if;

      HR := Orig_CreateMastering
        (This, OutVoice, Ch, Rate, Flags, DeviceId, EffectCh, StreamCat);

      if HR < 0 and then Rate /= InputRate then
         Log_Line ("XAudio2: 96 kHz mastering rejected by audio device; falling back to native rate");
         Rate := InputRate;
         HR := Orig_CreateMastering
           (This, OutVoice, Ch, Rate, Flags, DeviceId, EffectCh, StreamCat);
      end if;

      if HR < 0 and then Ch /= InputCh then
         Log_Line ("XAudio2: Forced surround channel count rejected; falling back to default");
         HR := Orig_CreateMastering
           (This, OutVoice, InputCh, InputRate, Flags, DeviceId, EffectCh, StreamCat);
      end if;

      if HR >= 0 and then OutVoice /= null and then OutVoice.all /= Null_Address then
         declare
            Orig_SE   : Address;
            Orig_SC   : Address;
            Details   : aliased XAUDIO2_VOICE_DETAILS := (0, 0, 2, 48000);
            Actual_Ch : Unsigned_32 := 2;
         begin
            --  IXAudio2Voice::GetVoiceDetails is vtable slot 0
            To_GetDetails (Get_VT (OutVoice.all, 0)) (OutVoice.all, Details'Address);
            if Details.InputChannels >= 1 and then Details.InputChannels <= Max_XAPO_Channels then
               Actual_Ch := Details.InputChannels;
            end if;
            G_Master_Voice_Ptr := OutVoice.all;
            G_Master_Actual_Ch := Actual_Ch;

            --  IXAudio2Voice::SetEffectParameters is vtable slot 6
            if Orig_SetEffectParams = null
              and then Hook_VTable_Slot
                (OutVoice.all, 6, Hooked_SetEffectParameters'Address, Orig_SE)
            then
               Orig_SetEffectParams := To_SetEffParm (Orig_SE);
            end if;

            --  Attach Master XAPO whenever ANY audio enhancement is enabled (or always
            --  for live F9 hot-reload + F8 A/B comparison, costing ~0% CPU when bypassed)
            declare
               Desc  : aliased XAUDIO2_EFFECT_DESCRIPTOR :=
                 (pEffect        => G_Master_XAPO'Address,
                  InitialState   => 1,
                  OutputChannels => Actual_Ch);
               Chain : aliased XAUDIO2_EFFECT_CHAIN :=
                 (EffectCount        => 1,
                  pEffectDescriptors => Desc'Address);
               HR2   : Win_HRESULT;
            begin
               --  IXAudio2Voice::SetEffectChain is vtable slot 2
               HR2 := To_SetChain (Get_VT (OutVoice.all, 2)) (OutVoice.all, Chain'Access);
               if HR2 >= 0 then
                  Log_Line ("XAudio2: Attached Master DSP XAPO ("
                            & Unsigned_32'Image (Actual_Ch) & " ch @"
                            & Unsigned_32'Image (Details.InputSampleRate) & " Hz)");
                  --  Protect SetEffectChain slot 2 after attaching our chain
                  if Orig_Master_SetChain = null
                    and then Hook_VTable_Slot
                      (OutVoice.all, 2, Hooked_Master_SetEffectChain'Address, Orig_SC)
                  then
                     Orig_Master_SetChain := To_SetChain (Orig_SC);
                  end if;
               else
                  Log_Line ("XAudio2: SetEffectChain skipped HR=" & Win_HRESULT'Image (HR2));
               end if;
            end;
         end;
      end if;

      return HR;
   end Hooked_CreateMasteringVoice;

   function Hooked_XAudio2Create
     (OutXA2    : access Address;
      Flags     : Unsigned_32;
      Processor : Unsigned_32) return Win_HRESULT
     with Convention => Stdcall;

   function Hooked_XAudio2Create
     (OutXA2    : access Address;
      Flags     : Unsigned_32;
      Processor : Unsigned_32) return Win_HRESULT
   is
      HR : constant Win_HRESULT := Orig_XAudio2Create (OutXA2, Flags, Processor);
   begin
      if HR >= 0 and then OutXA2 /= null and then OutXA2.all /= Null_Address then
         declare
            Orig_SV, Orig_SM, Orig_MV : Address;
         begin
            if Orig_CreateSource = null
              and then Hook_VTable_Slot
                (OutXA2.all, 5, Hooked_CreateSourceVoice'Address, Orig_SV)
            then
               Orig_CreateSource := To_CreateSV (Orig_SV);
               Log_Line ("XAudio2: Hooked IXAudio2::CreateSourceVoice (Spirit Radio)");
            end if;
            if Orig_CreateSubmix = null
              and then Hook_VTable_Slot
                (OutXA2.all, 6, Hooked_CreateSubmixVoice'Address, Orig_SM)
            then
               Orig_CreateSubmix := To_CreateSM (Orig_SM);
               Log_Line ("XAudio2: Hooked IXAudio2::CreateSubmixVoice");
            end if;
            if Orig_CreateMastering = null
              and then Hook_VTable_Slot
                (OutXA2.all, 7, Hooked_CreateMasteringVoice'Address, Orig_MV)
            then
               Orig_CreateMastering := To_CreateMV (Orig_MV);
               Log_Line ("XAudio2: Hooked IXAudio2::CreateMasteringVoice");
            end if;
         end;
      end if;
      return HR;
   end Hooked_XAudio2Create;

   procedure Install_XAudio_Hooks is
      Orig_XA : Address;
   begin
      if Hook_IAT_By_Ordinal ("XAudio2_8.dll", 1, Hooked_XAudio2Create'Address, Orig_XA) then
         Orig_XAudio2Create := To_XA2Create (Orig_XA);
         Log_Line ("XAudio2 IAT hook installed on XAudio2_8.dll!ord#1 (XAudio2Create)");
      else
         Log_Line ("WARNING: Failed to hook XAudio2_8.dll!ord#1");
      end if;
   end Install_XAudio_Hooks;

end Lunar_XAudio_Hook;
