pragma SPARK_Mode (On);

with Lunar_HDR_Core; use Lunar_HDR_Core;

package body Lunar_Telemetry_Core is

   procedure Append_Str
     (Buf : in out Telemetry_Line_Buffer;
      Len : in out Telemetry_Line_Length;
      S   : String)
     with Global  => null,
          Depends => (Buf =>+ (Len, S), Len =>+ S)
   is
   begin
      if S'Length = 0 or else Len = Max_Telemetry_Line then
         return;
      end if;
      for I in S'Range loop
         pragma Loop_Invariant (Len <= Max_Telemetry_Line);
         if Len < Max_Telemetry_Line then
            Len := Len + 1;
            Buf (Len) := S (I);
         end if;
      end loop;
   end Append_Str;

   procedure Append_JSON_String
     (Buf : in out Telemetry_Line_Buffer;
      Len : in out Telemetry_Line_Length;
      S   : String)
     with Global  => null,
          Depends => (Buf =>+ (Len, S), Len =>+ S)
   is
   begin
      Append_Str (Buf, Len, """");
      for I in S'Range loop
         pragma Loop_Invariant (Len <= Max_Telemetry_Line);
         declare
            Ch : constant Character := S (I);
         begin
            if Ch = '"' then
               Append_Str (Buf, Len, "\""");
            elsif Ch = '\' then
               Append_Str (Buf, Len, "\\");
            elsif Character'Pos (Ch) >= 32 and then Character'Pos (Ch) <= 126 then
               if Len < Max_Telemetry_Line then
                  Len := Len + 1;
                  Buf (Len) := Ch;
               end if;
            else
               Append_Str (Buf, Len, " ");
            end if;
         end;
      end loop;
      Append_Str (Buf, Len, """");
   end Append_JSON_String;

   procedure Append_U64
     (Buf : in out Telemetry_Line_Buffer;
      Len : in out Telemetry_Line_Length;
      V   : Unsigned_64)
     with Global  => null,
          Depends => (Buf =>+ (Len, V), Len =>+ V),
          Always_Terminates
   is
      Tmp : String (1 .. 20) := [others => '0'];
      Pos : Positive := 20;
      Cur : Unsigned_64 := V;
   begin
      if Cur = 0 then
         Append_Str (Buf, Len, "0");
         return;
      end if;
      while Cur > 0 and then Pos > 1 loop
         pragma Loop_Invariant (Pos in 1 .. 20);
         pragma Loop_Variant (Decreases => Cur);
         Tmp (Pos) := Character'Val (Character'Pos ('0') + Integer (Cur mod 10));
         Cur := Cur / 10;
         if Cur > 0 then
            Pos := Pos - 1;
         end if;
      end loop;
      Append_Str (Buf, Len, Tmp (Pos .. 20));
   end Append_U64;

   procedure Append_Hex32
     (Buf : in out Telemetry_Line_Buffer;
      Len : in out Telemetry_Line_Length;
      V   : Unsigned_32)
     with Global  => null,
          Depends => (Buf =>+ (Len, V), Len =>+ V)
   is
      Hex : constant String (1 .. 16) := "0123456789ABCDEF";
      Out_S : String (1 .. 8);
      Cur   : Unsigned_32 := V;
   begin
      Append_Str (Buf, Len, "0x");
      for I in reverse 1 .. 8 loop
         pragma Loop_Invariant (I in 1 .. 8);
         Out_S (I) := Hex (Integer (Cur and 16#F#) + 1);
         Cur := Shift_Right (Cur, 4);
      end loop;
      Append_Str (Buf, Len, Out_S);
   end Append_Hex32;

   procedure Append_Milli
     (Buf : in out Telemetry_Line_Buffer;
      Len : in out Telemetry_Line_Length;
      V   : Integer_32)
     with Global  => null,
          Depends => (Buf =>+ (Len, V), Len =>+ V)
   is
      Mag   : Unsigned_64;
      Whole : Unsigned_64;
      Frac  : Unsigned_64;
      D1, D2, D3 : Character;
   begin
      if V < 0 then
         Append_Str (Buf, Len, "-");
         if V = Integer_32'First then
            Mag := 2_147_483_648;
         else
            Mag := Unsigned_64 (-V);
         end if;
      else
         Mag := Unsigned_64 (V);
      end if;

      Whole := Mag / 1000;
      Frac  := Mag mod 1000;
      D1 := Character'Val (Character'Pos ('0') + Integer (Frac / 100));
      D2 := Character'Val (Character'Pos ('0') + Integer ((Frac / 10) mod 10));
      D3 := Character'Val (Character'Pos ('0') + Integer (Frac mod 10));
      Append_U64 (Buf, Len, Whole);
      Append_Str (Buf, Len, "." & D1 & D2 & D3);
   end Append_Milli;

   procedure Append_Tenth
     (Buf : in out Telemetry_Line_Buffer;
      Len : in out Telemetry_Line_Length;
      V   : Natural)
     with Global  => null,
          Depends => (Buf =>+ (Len, V), Len =>+ V)
   is
      Whole : constant Unsigned_64 := Unsigned_64 (V) / 10;
      Digit : constant Character :=
        Character'Val (Character'Pos ('0') + (V mod 10));
   begin
      Append_U64 (Buf, Len, Whole);
      Append_Str (Buf, Len, "." & Digit);
   end Append_Tenth;

   procedure Append_Bool_JSON
     (Buf : in out Telemetry_Line_Buffer;
      Len : in out Telemetry_Line_Length;
      V   : Boolean)
     with Global  => null,
          Depends => (Buf =>+ (Len, V), Len =>+ V)
   is
   begin
      Append_Str (Buf, Len, (if V then "true" else "false"));
   end Append_Bool_JSON;

   function Frametimes_CSV_Header return String is
     ("frame_idx,timestamp_ms,dt_ms,fps,ab_bypass,ab_postfx_mode,hdr_active,"
      & "hdr_exposure,hdr_bloom_w,hdr_darkness,hdr_dof,hdr_grain,hdr_vignette,"
      & "hdr_adapt_dt_ms,shadow_tier");

   procedure Format_Frametime_CSV
     (Frame_Idx    : Unsigned_64;
      Timestamp_Ms : Unsigned_64;
      Dt_Ms_Milli  : Natural;
      FPS_Tenth    : Natural;
      AB_Bypass    : Boolean;
      AB_Mode      : AB_PostFX_Mode_Kind;
      HDR_Active   : Boolean;
      Shadow_Tier  : Shadow_Tier_Kind;
      HDR_Snap     : HDR_Telemetry_Sample;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
   is
      Dt_I32 : constant Integer_32 := Integer_32 (Dt_Ms_Milli);
   begin
      Buf := [others => ' '];
      Len := 0;
      Append_U64   (Buf, Len, Frame_Idx);
      Append_Str   (Buf, Len, ",");
      Append_U64   (Buf, Len, Timestamp_Ms);
      Append_Str   (Buf, Len, ",");
      Append_Milli (Buf, Len, Dt_I32);
      Append_Str   (Buf, Len, ",");
      Append_Tenth (Buf, Len, FPS_Tenth);
      Append_Str   (Buf, Len, ",");
      Append_Str   (Buf, Len, (if AB_Bypass then "1," else "0,"));
      Append_Str   (Buf, Len, AB_Mode_Name (AB_Mode));
      Append_Str   (Buf, Len, (if HDR_Active then ",1," else ",0,"));
      Append_Milli (Buf, Len, HDR_Snap.Exposure_Milli);
      Append_Str   (Buf, Len, ",");
      Append_Milli (Buf, Len, HDR_Snap.Bloom_W_Milli);
      Append_Str   (Buf, Len, ",");
      Append_Milli (Buf, Len, HDR_Snap.Darkness_Milli);
      Append_Str   (Buf, Len, ",");
      Append_Milli (Buf, Len, HDR_Snap.Dof_Milli);
      Append_Str   (Buf, Len, (if HDR_Snap.Grain_On then ",1," else ",0,"));
      Append_Milli (Buf, Len, HDR_Snap.Vignette_Milli);
      Append_Str   (Buf, Len, ",");
      Append_Milli (Buf, Len, HDR_Snap.Adapt_Dt_Ms_Milli);
      Append_Str   (Buf, Len, ",");
      Append_Str   (Buf, Len, Shadow_Tier_Name (Shadow_Tier));
   end Format_Frametime_CSV;

   procedure Format_Tex_Alloc_JSONL
     (Timestamp_Ms : Unsigned_64;
      Frame_Idx    : Unsigned_64;
      Width        : Unsigned_32;
      Height       : Unsigned_32;
      Format       : Unsigned_32;
      Bind_Flags   : Unsigned_32;
      Mip_Levels   : Unsigned_32;
      Sample_Count : Unsigned_32;
      Shadow_Tier  : Shadow_Tier_Kind;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
   is
   begin
      Buf := [others => ' '];
      Len := 0;
      Append_Str (Buf, Len, "{""event"":""dx11_tex2d"",""ts_ms"":");
      Append_U64 (Buf, Len, Timestamp_Ms);
      Append_Str (Buf, Len, ",""frame"":");
      Append_U64 (Buf, Len, Frame_Idx);
      Append_Str (Buf, Len, ",""category"":");
      Append_JSON_String (Buf, Len, Classify_Texture_Alloc (Width, Height, Format, Bind_Flags));
      Append_Str (Buf, Len, ",""width"":");
      Append_U64 (Buf, Len, Unsigned_64 (Width));
      Append_Str (Buf, Len, ",""height"":");
      Append_U64 (Buf, Len, Unsigned_64 (Height));
      Append_Str (Buf, Len, ",""dxgi_fmt_id"":");
      Append_U64 (Buf, Len, Unsigned_64 (Format));
      Append_Str (Buf, Len, ",""dxgi_fmt"":");
      Append_JSON_String (Buf, Len, DXGI_Format_Name (Format));
      Append_Str (Buf, Len, ",""bind_flags"":""");
      Append_Hex32 (Buf, Len, Bind_Flags);
      Append_Str (Buf, Len, """,""mips"":");
      Append_U64 (Buf, Len, Unsigned_64 (Mip_Levels));
      Append_Str (Buf, Len, ",""samples"":");
      Append_U64 (Buf, Len, Unsigned_64 (Sample_Count));
      Append_Str (Buf, Len, ",""shadow_tier"":");
      Append_JSON_String (Buf, Len, Shadow_Tier_Name (Shadow_Tier));
      Append_Str (Buf, Len, "}");
   end Format_Tex_Alloc_JSONL;

   procedure Format_Patch_JSONL
     (Timestamp_Ms : Unsigned_64;
      Subsystem    : String;
      Target_Name  : String;
      RVA          : Unsigned_32;
      Status       : String;
      Detail       : String;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
   is
   begin
      Buf := [others => ' '];
      Len := 0;
      Append_Str (Buf, Len, "{""event"":""patch"",""ts_ms"":");
      Append_U64 (Buf, Len, Timestamp_Ms);
      Append_Str (Buf, Len, ",""subsystem"":");
      Append_JSON_String (Buf, Len, Subsystem);
      Append_Str (Buf, Len, ",""target"":");
      Append_JSON_String (Buf, Len, Target_Name);
      Append_Str (Buf, Len, ",""rva"":""");
      Append_Hex32 (Buf, Len, RVA);
      Append_Str (Buf, Len, """,""status"":");
      Append_JSON_String (Buf, Len, Status);
      Append_Str (Buf, Len, ",""detail"":");
      Append_JSON_String (Buf, Len, Detail);
      Append_Str (Buf, Len, "}");
   end Format_Patch_JSONL;

   procedure Format_AB_Snapshot_JSONL
     (Timestamp_Ms : Unsigned_64;
      Frame_Idx    : Unsigned_64;
      Event_Name   : String;
      AB_Bypass    : Boolean;
      AB_Mode      : AB_PostFX_Mode_Kind;
      FPS_Tenth    : Natural;
      Shadow_Tier  : Shadow_Tier_Kind;
      HDR_Snap     : HDR_Telemetry_Sample;
      Note         : String;
      Buf          : out Telemetry_Line_Buffer;
      Len          : out Telemetry_Line_Length)
   is
   begin
      Buf := [others => ' '];
      Len := 0;
      Append_Str (Buf, Len, "{""event"":");
      Append_JSON_String (Buf, Len, Event_Name);
      Append_Str (Buf, Len, ",""ts_ms"":");
      Append_U64 (Buf, Len, Timestamp_Ms);
      Append_Str (Buf, Len, ",""frame"":");
      Append_U64 (Buf, Len, Frame_Idx);
      Append_Str (Buf, Len, ",""ab_bypass"":");
      Append_Bool_JSON (Buf, Len, AB_Bypass);
      Append_Str (Buf, Len, ",""ab_mode"":");
      Append_JSON_String (Buf, Len, AB_Mode_Name (AB_Mode));
      Append_Str (Buf, Len, ",""fps"":");
      Append_Tenth (Buf, Len, FPS_Tenth);
      Append_Str (Buf, Len, ",""shadow_tier"":");
      Append_JSON_String (Buf, Len, Shadow_Tier_Name (Shadow_Tier));
      Append_Str (Buf, Len, ",""hdr_valid"":");
      Append_Bool_JSON (Buf, Len, HDR_Snap.Valid);
      Append_Str (Buf, Len, ",""hdr_exposure"":");
      Append_Milli (Buf, Len, HDR_Snap.Exposure_Milli);
      Append_Str (Buf, Len, ",""hdr_range_min"":");
      Append_Milli (Buf, Len, HDR_Snap.Range_Min_Milli);
      Append_Str (Buf, Len, ",""hdr_range_max"":");
      Append_Milli (Buf, Len, HDR_Snap.Range_Max_Milli);
      Append_Str (Buf, Len, ",""hdr_adapt_rate"":");
      Append_Milli (Buf, Len, HDR_Snap.Adapt_Rate_Milli);
      Append_Str (Buf, Len, ",""hdr_adapt_dt_ms"":");
      Append_Milli (Buf, Len, HDR_Snap.Adapt_Dt_Ms_Milli);
      Append_Str (Buf, Len, ",""hdr_bloom_w"":");
      Append_Milli (Buf, Len, HDR_Snap.Bloom_W_Milli);
      Append_Str (Buf, Len, ",""hdr_darkness"":");
      Append_Milli (Buf, Len, HDR_Snap.Darkness_Milli);
      Append_Str (Buf, Len, ",""hdr_dof"":");
      Append_Milli (Buf, Len, HDR_Snap.Dof_Milli);
      Append_Str (Buf, Len, ",""hdr_vignette"":");
      Append_Milli (Buf, Len, HDR_Snap.Vignette_Milli);
      Append_Str (Buf, Len, ",""hdr_grain"":");
      Append_Bool_JSON (Buf, Len, HDR_Snap.Grain_On);
      Append_Str (Buf, Len, ",""hdr_fxaa_off"":");
      Append_Bool_JSON (Buf, Len, HDR_Snap.Fxaa_Disabled);
      Append_Str (Buf, Len, ",""hdr_frameskip"":");
      Append_Bool_JSON (Buf, Len, HDR_Snap.Frameskip_On);
      Append_Str (Buf, Len, ",""note"":");
      Append_JSON_String (Buf, Len, Note);
      Append_Str (Buf, Len, "}");
   end Format_AB_Snapshot_JSONL;

end Lunar_Telemetry_Core;
