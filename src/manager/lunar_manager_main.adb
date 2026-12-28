pragma SPARK_Mode (Off);

with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Strings.Unbounded;   use Ada.Strings.Unbounded;
with Interfaces;              use Interfaces;
with Interfaces.C;            use Interfaces.C;
with System;                  use System;
with System.Storage_Elements; use System.Storage_Elements;
with Lunar_Types;             use Lunar_Types;
with Lunar_Config;            use Lunar_Config;
with Lunar_Warp_Core;         use Lunar_Warp_Core;
with Lunar_File_IO;           use Lunar_File_IO;
with Lunar_Backup;            use Lunar_Backup;
with Lunar_Game_Detect;       use Lunar_Game_Detect;
with Lunar_KSLT_Tool;         use Lunar_KSLT_Tool;
with Lunar_GMPK_Tool;         use Lunar_GMPK_Tool;
with Lunar_Audio_Tool;        use Lunar_Audio_Tool;
with Lunar_KTSR_Core;         use Lunar_KTSR_Core;
with Lunar_Win32_GUI;         use Lunar_Win32_GUI;

procedure Lunar_Manager_Main is

   --  Control IDs
   ID_BTN_APPLY_PRESET  : constant := 1001;
   ID_BTN_SAVE_BUILD    : constant := 1002;
   ID_BTN_DEPLOY_DLL    : constant := 1003;
   ID_BTN_REMOVE_DLL    : constant := 1004;
   ID_BTN_EXTRACT_DDS   : constant := 1005;
   ID_BTN_LAUNCH_GAME   : constant := 1006;
   ID_BTN_AUTO_DETECT   : constant := 1007;
   ID_BTN_BACKUP_CREATE : constant := 1008;
   ID_BTN_BACKUP_REST   : constant := 1009;
   ID_BTN_BACKUP_DEL    : constant := 1010;
   ID_BTN_WORKSHOP      : constant := 1011;
   ID_BTN_AUDIO_WS      : constant := 1012;
   ID_BTN_BROWSE_LOGS   : constant := 1013;
   ID_BTN_OPEN_LOGS     : constant := 1014;
   ID_MAIN_TABS         : constant := 1020;

   --  Live Warp Tab Control & Timer IDs
   ID_TIMER_WARP        : constant WPARAM := 1;
   ID_WARP_AREA_CMB     : constant := 1030;
   ID_WARP_ROOM_CMB     : constant := 1031;
   ID_BTN_WARP_ROOM     : constant := 1032;
   ID_BTN_WARP_PREV     : constant := 1033;
   ID_BTN_WARP_DOORS    : constant := 1034;
   ID_BTN_WARP_COPY_POS : constant := 1035;
   ID_BTN_WARP_XYZ      : constant := 1036;
   ID_BTN_WARP_SAVE_BM  : constant := 1037;
   ID_WARP_BM_LST       : constant := 1038;
   ID_BTN_WARP_GO_BM    : constant := 1039;
   ID_BTN_WARP_BM_XYZ   : constant := 1040;
   ID_BTN_WARP_DEL_BM   : constant := 1041;

   --  Mesh & Texture Workshop Modal Control IDs
   ID_WS_MODEL_CMB      : constant := 2001;
   ID_WS_SUBMESH_LST    : constant := 2002;
   ID_WS_CLEAR_SEL      : constant := 2003;
   ID_WS_SAVE_RULES     : constant := 2004;
   ID_WS_BUILD_MODEL    : constant := 2005;
   ID_WS_EXTRACT_TEX    : constant := 2006;
   ID_WS_OPEN_CUSTOM    : constant := 2007;
   ID_WS_CLOSE          : constant := 2008;

   --  Audio Swap Workshop Modal Control IDs
   ID_AWS_BANK_CMB      : constant := 3001;
   ID_AWS_TRACK_LST     : constant := 3002;
   ID_AWS_PLAY          : constant := 3003;
   ID_AWS_STOP          : constant := 3004;
   ID_AWS_SAVE_LOOP     : constant := 3005;
   ID_AWS_DUMP_ONE      : constant := 3006;
   ID_AWS_DUMP_ALL      : constant := 3007;
   ID_AWS_OPEN_CUST     : constant := 3008;
   ID_AWS_SYNC          : constant := 3009;
   ID_AWS_CLOSE         : constant := 3010;

   --  C-ABI import for built-in Ogg Vorbis preview decoder (src/audio_preview/lunar_ogg_shim.c)
   function Lunar_Ogg_Decode_PCM16
     (Ogg_Data        : Address;
      Ogg_Len         : int;
      Max_Frames      : int;
      Out_Channels    : access int;
      Out_Sample_Rate : access int;
      Out_PCM_Buf     : Address) return int
     with Import, Convention => C, External_Name => "lunar_ogg_decode_pcm16";

   subtype Tab_Index is Natural range 0 .. 6;
   Tab_Graphics  : constant Tab_Index := 0;
   Tab_Audio     : constant Tab_Index := 1;
   Tab_Enemy_AI  : constant Tab_Index := 2;
   Tab_Extras    : constant Tab_Index := 3;
   Tab_Backups   : constant Tab_Index := 4;
   Tab_HDR_Dev   : constant Tab_Index := 5;
   Tab_Live_Warp : constant Tab_Index := 6;

   G_Inst      : HINST := 0;
   G_Font      : HFONT := 0;
   G_Main      : HWND  := Null_HWND;
   H_Tab_Ctrl  : HWND  := Null_HWND;
   G_Tab_Pages : array (Tab_Index) of HWND := [others => Null_HWND];

   --  Workshop Modal Window State
   G_Workshop        : HWND := Null_HWND;
   H_WS_ModelCombo   : HWND := Null_HWND;
   H_WS_InfoLabel    : HWND := Null_HWND;
   H_WS_SubmeshList  : HWND := Null_HWND;
   G_WS_Models       : String_Vectors.Vector;
   G_WS_Submeshes    : Submesh_Vectors.Vector;

   --  Audio Swap Workshop Modal Window & Live Preview State
   G_Audio_WS        : HWND := Null_HWND;
   H_AWS_BankCombo   : HWND := Null_HWND;
   H_AWS_InfoLabel   : HWND := Null_HWND;
   H_AWS_TrackList   : HWND := Null_HWND;
   H_AWS_LoopEdit    : HWND := Null_HWND;
   H_AWS_PlayStatus  : HWND := Null_HWND;
   G_AWS_Tracks      : Track_Vectors.Vector;
   G_Preview_WAV     : Byte_Array_Access := null;

   --  Persistent Top & Bottom Controls
   H_Game_Dir      : HWND := Null_HWND;
   H_Preset_Combo  : HWND := Null_HWND;
   H_Chk_VFS       : HWND := Null_HWND;
   H_Status_Label  : HWND := Null_HWND;

   --  Tab 0: Graphics (#2, #5, #6, #7, #14 + Hybrid Yield)
   H_Chk_Yield     : HWND := Null_HWND;
   H_Chk_FPS       : HWND := Null_HWND;
   H_Edt_FPS       : HWND := Null_HWND;
   H_Chk_Cloth     : HWND := Null_HWND;
   H_Chk_Light     : HWND := Null_HWND;
   H_Edt_Bias      : HWND := Null_HWND;
   H_Edt_Bloom     : HWND := Null_HWND;
   H_Edt_LocalLt   : HWND := Null_HWND;
   H_Chk_HDR       : HWND := Null_HWND;
   H_Edt_PeakNits  : HWND := Null_HWND;
   H_Edt_PaperWht  : HWND := Null_HWND;
   H_Chk_AF        : HWND := Null_HWND;
   H_Edt_AF        : HWND := Null_HWND;
   H_Cmb_AA        : HWND := Null_HWND;
   H_Edt_CAS       : HWND := Null_HWND;
   H_Chk_Log_Hash  : HWND := Null_HWND;
   H_Edt_FXAAHash  : HWND := Null_HWND;
   H_Chk_AO        : HWND := Null_HWND;
   H_Edt_AO        : HWND := Null_HWND;
   H_Chk_BlackFlr  : HWND := Null_HWND;
   H_Edt_BlackLift : HWND := Null_HWND;
   H_Edt_Contrast  : HWND := Null_HWND;

   --  Tab 1: Audio (#8, #9, #13, #17, #23 Reactive, #24 Rate/Exciter)
   H_Cmb_Spatial   : HWND := Null_HWND;
   H_Cmb_AudioRate : HWND := Null_HWND;
   H_Edt_Crossfeed : HWND := Null_HWND;
   H_Chk_Exciter   : HWND := Null_HWND;
   H_Edt_Exciter   : HWND := Null_HWND;
   H_Chk_Reverb    : HWND := Null_HWND;
   H_Edt_RevWet    : HWND := Null_HWND;
   H_Edt_RevDecay  : HWND := Null_HWND;
   H_Chk_SubBass   : HWND := Null_HWND;
   H_Edt_SubFreq   : HWND := Null_HWND;
   H_Edt_SubGain   : HWND := Null_HWND;
   H_Chk_ReactAud  : HWND := Null_HWND;
   H_Chk_RoomAcst  : HWND := Null_HWND;
   H_Chk_GhostAud  : HWND := Null_HWND;
   H_Edt_ReactPct  : HWND := Null_HWND;
   H_Cmb_Radio     : HWND := Null_HWND;
   H_Chk_AudioSwap : HWND := Null_HWND;

   --  Tab 2: Enemy AI (#10)
   H_Chk_AI        : HWND := Null_HWND;
   H_Edt_AIAgg     : HWND := Null_HWND;
   H_Edt_AISpd     : HWND := Null_HWND;
   H_Edt_AIWarp    : HWND := Null_HWND;
   H_Edt_AIHP      : HWND := Null_HWND;
   H_Edt_AIFF      : HWND := Null_HWND;
   H_Chk_AIMulti   : HWND := Null_HWND;
   H_Chk_AIEvade   : HWND := Null_HWND;

   --  Tab 3: Extras & Tools (#3, #4, #11, #12, #15, #16, #18)
   H_Chk_Intro     : HWND := Null_HWND;
   H_Chk_No_Flash  : HWND := Null_HWND;
   H_Chk_Prompts   : HWND := Null_HWND;
   H_Cmb_Prompts   : HWND := Null_HWND;
   H_Cmb_HUD       : HWND := Null_HWND;
   H_Chk_Costumes  : HWND := Null_HWND;
   H_Chk_Nightmare : HWND := Null_HWND;
   H_Chk_Gyro      : HWND := Null_HWND;
   H_Edt_GyroSens  : HWND := Null_HWND;
   H_Chk_GyroAim   : HWND := Null_HWND;
   H_Chk_GyroInvY  : HWND := Null_HWND;
   H_Chk_MeshOvr   : HWND := Null_HWND;

   --  Tab 4: Backups & Deploy
   H_Cmb_Backups   : HWND := Null_HWND;
   G_Backup_Names  : String_Vectors.Vector;

   --  Tab 5: HDR / Shadows & Dev (#19, #20, #21, #22)
   H_Chk_HDR_Hook   : HWND := Null_HWND;
   H_Chk_Fix_Adapt  : HWND := Null_HWND;
   H_Chk_Nat_FXAA   : HWND := Null_HWND;
   H_Chk_No_Grain   : HWND := Null_HWND;
   H_Chk_No_Vig     : HWND := Null_HWND;
   H_Chk_No_DOF     : HWND := Null_HWND;
   H_Chk_No_FSkip   : HWND := Null_HWND;
   H_Edt_ExpScale   : HWND := Null_HWND;
   H_Edt_BlmScale   : HWND := Null_HWND;
   H_Edt_DrkScale   : HWND := Null_HWND;
   H_Edt_AdpScale   : HWND := Null_HWND;
   H_Cmb_ShadowTier : HWND := Null_HWND;
   H_Cmb_RendScale  : HWND := Null_HWND;
   H_Chk_Log_Shadow : HWND := Null_HWND;
   H_Chk_Telemetry  : HWND := Null_HWND;
   H_Chk_DevKeys    : HWND := Null_HWND;
   H_Edt_SampleMs   : HWND := Null_HWND;
   H_Edt_TelDir     : HWND := Null_HWND;

   --  Tab 6: Live Warp Panel & Shared-Memory IPC State
   H_Lbl_Warp_Conn      : HWND := Null_HWND;
   H_Lbl_Warp_Pos       : HWND := Null_HWND;
   H_Lbl_Warp_Result    : HWND := Null_HWND;
   H_Cmb_Warp_Area      : HWND := Null_HWND;
   H_Cmb_Warp_Room      : HWND := Null_HWND;
   H_Edt_Warp_RoomID    : HWND := Null_HWND;
   H_Btn_Warp_Room      : HWND := Null_HWND;
   H_Btn_Warp_Prev      : HWND := Null_HWND;
   H_Btn_Warp_Doors     : HWND := Null_HWND;
   H_Edt_Warp_X         : HWND := Null_HWND;
   H_Edt_Warp_Y         : HWND := Null_HWND;
   H_Edt_Warp_Z         : HWND := Null_HWND;
   H_Btn_Warp_CopyPos   : HWND := Null_HWND;
   H_Btn_Warp_XYZ       : HWND := Null_HWND;
   H_Btn_Warp_SaveBM    : HWND := Null_HWND;
   H_Lst_Warp_Bookmarks : HWND := Null_HWND;
   H_Btn_Warp_GoBM      : HWND := Null_HWND;
   H_Btn_Warp_BMXYZ     : HWND := Null_HWND;

   type Warp_Bookmark is record
      Room_ID : Unsigned_32 := 0;
      X_MM    : Integer_32  := 0;
      Y_MM    : Integer_32  := 0;
      Z_MM    : Integer_32  := 0;
      Label   : Unbounded_String := Null_Unbounded_String;
   end record;

   package Bookmark_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Warp_Bookmark);

   package Room_ID_Vectors is new Ada.Containers.Vectors
     (Index_Type => Positive, Element_Type => Unsigned_32);

   G_Warp_Filtered_IDs : Room_ID_Vectors.Vector;
   G_Warp_Bookmarks    : Bookmark_Vectors.Vector;
   G_Warp_Map_Handle   : Unsigned_64 := 0;
   G_Warp_Map_View     : Address := Null_Address;
   G_Warp_Last_Ack     : Unsigned_32 := 0;
   G_Warp_Live_Now     : Boolean := False;
   G_Warp_Cur_Room     : Unsigned_32 := 0;
   G_Warp_Prev_Room    : Unsigned_32 := 0;
   G_Warp_Cur_X        : Integer_32 := 0;
   G_Warp_Cur_Y        : Integer_32 := 0;
   G_Warp_Cur_Z        : Integer_32 := 0;

   function Trim_Img (N : Natural) return String is
      S : constant String := Natural'Image (N);
   begin
      if S'Length > 0 and then S (S'First) = ' ' then
         return S (S'First + 1 .. S'Last);
      end if;
      return S;
   end Trim_Img;

   function Hex64_Str (V : Unsigned_64) return String is
      Hex : constant String (1 .. 16) := "0123456789ABCDEF";
      Res : String (1 .. 18) := "0x0000000000000000";
      Cur : Unsigned_64 := V;
   begin
      for I in reverse 3 .. 18 loop
         Res (I) := Hex (Integer (Cur and 16#F#) + 1);
         Cur := Shift_Right (Cur, 4);
      end loop;
      return Res;
   end Hex64_Str;

   function Parse_Clamp (S : String; Lo, Hi, Fallback : Natural) return Natural is
      V : Natural;
   begin
      V := Natural'Value (S);
      if V < Lo then
         return Lo;
      elsif V > Hi then
         return Hi;
      else
         return V;
      end if;
   exception
      when others =>
         return Fallback;
   end Parse_Clamp;

   procedure Set_Text (W : HWND; S : String) is
      Ign : constant BOOL := SetWindowTextW (W, To_Wide (S));
      pragma Unreferenced (Ign);
   begin
      null;
   end Set_Text;

   procedure Add_Combo_Item (W : HWND; S : String) is
      WS  : aliased wchar_array := To_Wide (S);
      Ign : constant LRESULT :=
        SendMessageW (W, CB_ADDSTRING, 0, LPARAM (To_Integer (WS (0)'Address)));
      pragma Unreferenced (Ign);
   begin
      null;
   end Add_Combo_Item;

   procedure Set_Combo_Sel (W : HWND; Idx : Natural) is
      Ign : constant LRESULT := SendMessageW (W, CB_SETCURSEL, WPARAM (Idx), 0);
      pragma Unreferenced (Ign);
   begin
      null;
   end Set_Combo_Sel;

   function Get_Combo_Sel (W : HWND) return Integer is
     (Integer (SendMessageW (W, CB_GETCURSEL, 0, 0)));

   procedure Add_Tab_Item (Tab_W : HWND; Idx : Tab_Index; Title : String) is
      WS   : aliased wchar_array := To_Wide (Title);
      Item : aliased TCITEMW;
      Ign  : LRESULT;
      pragma Unreferenced (Ign);
   begin
      Item.mask    := TCIF_TEXT;
      Item.pszText := WS (0)'Address;
      Ign := SendMessageW
        (Tab_W, TCM_INSERTITEMW, WPARAM (Idx), LPARAM (To_Integer (Item'Address)));
   end Add_Tab_Item;

   procedure Switch_Active_Tab (Active : Tab_Index) is
      Ign : BOOL;
      pragma Unreferenced (Ign);
   begin
      for I in Tab_Index loop
         if I /= Active and then G_Tab_Pages (I) /= Null_HWND then
            Ign := ShowWindow (G_Tab_Pages (I), SW_HIDE);
         end if;
      end loop;
      if G_Tab_Pages (Active) /= Null_HWND then
         Ign := ShowWindow (G_Tab_Pages (Active), SW_SHOW);
         Ign := InvalidateRect (G_Tab_Pages (Active), Null_Address, 1);
         Ign := UpdateWindow (G_Tab_Pages (Active));
      end if;
   end Switch_Active_Tab;

   procedure Add_List_Item (W : HWND; S : String) is
      WS  : aliased wchar_array := To_Wide (S);
      Ign : constant LRESULT :=
        SendMessageW (W, LB_ADDSTRING, 0, LPARAM (To_Integer (WS (0)'Address)));
      pragma Unreferenced (Ign);
   begin
      null;
   end Add_List_Item;

   procedure Set_List_Sel (W : HWND; Idx : Natural; Selected : Boolean) is
      Ign : constant LRESULT :=
        SendMessageW (W, LB_SETSEL, (if Selected then 1 else 0), LPARAM (Idx));
      pragma Unreferenced (Ign);
   begin
      null;
   end Set_List_Sel;

   function Is_List_Sel (W : HWND; Idx : Natural) return Boolean is
     (SendMessageW (W, LB_GETSEL, WPARAM (Idx), 0) > 0);

   function Vec_Has_Str (V : String_Vectors.Vector; Target : String) return Boolean is
   begin
      for S of V loop
         if S = Target then
            return True;
         end if;
      end loop;
      return False;
   end Vec_Has_Str;

   procedure Populate_Controls_From_Config (Cfg : Mod_Config) is
   begin
      Set_Check (H_Chk_VFS, Cfg.Enable_VFS);
      Set_Check (H_Chk_Yield, Cfg.Yield_To_External_Overlay);
      Set_Check (H_Chk_Log_Hash, Cfg.Log_Shader_Hashes);

      Set_Check (H_Chk_Light, Cfg.Enable_Lighting_Tweaks);
      Set_Text  (H_Edt_Bias, Trim_Img (Cfg.Shadow_Bias_Scale_Pct));
      Set_Text  (H_Edt_Bloom, Trim_Img (Cfg.Face_Bloom_Scale_Pct));
      Set_Text  (H_Edt_LocalLt, Trim_Img (Cfg.Local_Light_Scale_Pct));

      Set_Check (H_Chk_Intro, Cfg.Enable_Skip_Intro);
      Set_Check (H_Chk_No_Flash, Cfg.Disable_Menu_Flashes);

      Set_Check (H_Chk_Prompts, Cfg.Enable_Button_Prompts);
      Set_Combo_Sel (H_Cmb_Prompts, Prompt_Pack_Kind'Pos (Cfg.Prompt_Pack));

      Set_Check (H_Chk_HDR, Cfg.Enable_scRGB_HDR);
      Set_Text  (H_Edt_PeakNits, Trim_Img (Cfg.HDR_Peak_Nits));
      Set_Text  (H_Edt_PaperWht, Trim_Img (Cfg.HDR_Paper_White_Nits));

      Set_Check (H_Chk_AF, Cfg.Enable_Aniso_Override);
      Set_Text  (H_Edt_AF, Trim_Img (Cfg.Aniso_Level));
      Set_Combo_Sel (H_Cmb_AA, AA_Mode_Kind'Pos (Cfg.AA_Mode));
      Set_Text  (H_Edt_CAS, Trim_Img (Cfg.CAS_Sharpening_Pct));
      Set_Text  (H_Edt_FXAAHash, Hex64_Str (Cfg.FXAA_Shader_Hash));

      Set_Check (H_Chk_AO, Cfg.Enable_Depth_AO);
      Set_Text  (H_Edt_AO, Trim_Img (Cfg.AO_Strength_Pct));
      Set_Check (H_Chk_BlackFlr, Cfg.Enable_Black_Floor_Cal);
      Set_Text  (H_Edt_BlackLift, Trim_Img (Cfg.Black_Floor_Lift_Pct));
      Set_Text  (H_Edt_Contrast, Trim_Img (Cfg.Contrast_Pct));

      Set_Combo_Sel (H_Cmb_Spatial, Spatial_Mode_Kind'Pos (Cfg.Spatial_Mode));
      Set_Combo_Sel (H_Cmb_AudioRate, Audio_Rate_Mode_Kind'Pos (Cfg.Audio_Rate_Mode));
      Set_Text  (H_Edt_Crossfeed, Trim_Img (Cfg.Binaural_Crossfeed_Pct));
      Set_Check (H_Chk_Exciter, Cfg.Enable_Audio_Exciter);
      Set_Text  (H_Edt_Exciter, Trim_Img (Cfg.Audio_Exciter_Pct));

      Set_Check (H_Chk_Reverb, Cfg.Enable_Reverb_Tuning);
      Set_Text  (H_Edt_RevWet, Trim_Img (Cfg.Reverb_Wet_Scale_Pct));
      Set_Text  (H_Edt_RevDecay, Trim_Img (Cfg.Reverb_Decay_Scale_Pct));
      Set_Check (H_Chk_SubBass, Cfg.Enable_Sub_Bass_Boost);
      Set_Text  (H_Edt_SubFreq, Trim_Img (Cfg.Sub_Bass_Freq));
      Set_Text  (H_Edt_SubGain, Trim_Img (Cfg.Sub_Bass_Gain_Tenths));
      Set_Check (H_Chk_ReactAud, Cfg.Enable_Reactive_Audio);
      Set_Check (H_Chk_RoomAcst, Cfg.Enable_Room_Acoustics);
      Set_Check (H_Chk_GhostAud, Cfg.Enable_Ghost_Audio_Scale);
      Set_Text  (H_Edt_ReactPct, Trim_Img (Cfg.Reactive_Audio_Pct));

      Set_Check (H_Chk_AI, Cfg.Enable_AI_Enhancement);
      Set_Text  (H_Edt_AIAgg, Trim_Img (Cfg.AI_Aggression_Pct));
      Set_Text  (H_Edt_AISpd, Trim_Img (Cfg.AI_Speed_Pct));
      Set_Text  (H_Edt_AIWarp, Trim_Img (Cfg.AI_Warp_Pressure_Pct));
      Set_Text  (H_Edt_AIHP, Trim_Img (Cfg.AI_HP_Scale_Pct));
      Set_Text  (H_Edt_AIFF, Trim_Img (Cfg.AI_Fatal_Frame_Pct));
      Set_Check (H_Chk_AIMulti, Cfg.Enable_AI_Multi_Ghost);
      Set_Check (H_Chk_AIEvade, Cfg.Enable_AI_Relentless_Evade);

      Set_Check (H_Chk_Costumes, Cfg.Enable_Costume_Unlock);
      Set_Check (H_Chk_Nightmare, Cfg.Enable_Nightmare_Unlock);
      Set_Check (H_Chk_MeshOvr, Cfg.Enable_Mesh_Overrides);
      Set_Check (H_Chk_AudioSwap, Cfg.Enable_Audio_Swaps);

      Set_Check (H_Chk_FPS, Cfg.Enable_FPS_Unlock);
      Set_Text  (H_Edt_FPS, Trim_Img (Cfg.Target_FPS));
      Set_Check (H_Chk_Cloth, Cfg.Enable_Cloth_Stabilize);

      Set_Check (H_Chk_Gyro, Cfg.Enable_Gyro_Aiming);
      Set_Text  (H_Edt_GyroSens, Trim_Img (Cfg.Gyro_Sensitivity_Pct));
      Set_Check (H_Chk_GyroAim, Cfg.Gyro_Require_Aim);
      Set_Check (H_Chk_GyroInvY, Cfg.Gyro_Invert_Y);

      Set_Combo_Sel (H_Cmb_HUD, HUD_Mode_Kind'Pos (Cfg.HUD_Mode));
      Set_Combo_Sel (H_Cmb_Radio, Spirit_Radio_Mode_Kind'Pos (Cfg.Spirit_Radio_Mode));

      Set_Check (H_Chk_HDR_Hook, Cfg.Enable_HDR_PostFX_Hook);
      Set_Check (H_Chk_Fix_Adapt, Cfg.Fix_HDR_Adaptation_FPS);
      Set_Check (H_Chk_Nat_FXAA, Cfg.Native_FXAA_Off);
      Set_Check (H_Chk_No_Grain, Cfg.Disable_Film_Grain);
      Set_Check (H_Chk_No_Vig, Cfg.Disable_Vignette);
      Set_Check (H_Chk_No_DOF, Cfg.Disable_DOF);
      Set_Check (H_Chk_No_FSkip, Cfg.Disable_Frameskip_FX);
      Set_Text  (H_Edt_ExpScale, Trim_Img (Cfg.HDR_Exposure_Scale_Pct));
      Set_Text  (H_Edt_BlmScale, Trim_Img (Cfg.HDR_Bloom_Scale_Pct));
      Set_Text  (H_Edt_DrkScale, Trim_Img (Cfg.HDR_Darkness_Scale_Pct));
      Set_Text  (H_Edt_AdpScale, Trim_Img (Cfg.HDR_Adapt_Speed_Pct));
      Set_Combo_Sel (H_Cmb_ShadowTier, Shadow_Tier_Kind'Pos (Cfg.Shadow_Quality_Tier));
      declare
         RS_Idx : constant Natural :=
           (if Cfg.Render_Scale_Pct = 200 then 4
            elsif Cfg.Render_Scale_Pct >= 175 then 3
            elsif Cfg.Render_Scale_Pct >= 150 then 2
            elsif Cfg.Render_Scale_Pct >= 125 then 1
            else 0);
      begin
         Set_Combo_Sel (H_Cmb_RendScale, RS_Idx);
      end;
      Set_Check (H_Chk_Log_Shadow, Cfg.Log_Shadow_Allocs);
      Set_Check (H_Chk_Telemetry, Cfg.Enable_Telemetry);
      Set_Check (H_Chk_DevKeys, Cfg.Enable_Dev_Hotkeys);
      Set_Text  (H_Edt_SampleMs, Trim_Img (Cfg.Telemetry_Sample_Ms));
      Set_Text  (H_Edt_TelDir, To_String (Cfg.Telemetry_Dir));
   end Populate_Controls_From_Config;

   function Read_Config_From_Controls return Mod_Config is
      C       : Mod_Config := Make_Preset (Preset_Purist_Enhanced);
      Applied : Boolean;
   begin
      C.Enable_VFS                := Get_Check (H_Chk_VFS);
      C.Yield_To_External_Overlay := Get_Check (H_Chk_Yield);
      C.Log_Shader_Hashes         := Get_Check (H_Chk_Log_Hash);

      C.Enable_Lighting_Tweaks := Get_Check (H_Chk_Light);
      C.Shadow_Bias_Scale_Pct  := Parse_Clamp (Get_Edit_String (H_Edt_Bias), 0, 200, 75);
      C.Face_Bloom_Scale_Pct   := Parse_Clamp (Get_Edit_String (H_Edt_Bloom), 0, 200, 50);
      C.Local_Light_Scale_Pct  := Parse_Clamp (Get_Edit_String (H_Edt_LocalLt), 0, 200, 100);

      C.Enable_Skip_Intro    := Get_Check (H_Chk_Intro);
      C.Disable_Menu_Flashes := Get_Check (H_Chk_No_Flash);

      C.Enable_Button_Prompts := Get_Check (H_Chk_Prompts);
      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_Prompts);
      begin
         if Idx in 0 .. 2 then
            C.Prompt_Pack := Prompt_Pack_Kind'Val (Idx);
         end if;
      end;

      C.Enable_scRGB_HDR     := Get_Check (H_Chk_HDR);
      C.HDR_Peak_Nits        := Parse_Clamp (Get_Edit_String (H_Edt_PeakNits), 200, 4000, 800);
      C.HDR_Paper_White_Nits := Parse_Clamp (Get_Edit_String (H_Edt_PaperWht), 80, 500, 203);

      C.Enable_Aniso_Override := Get_Check (H_Chk_AF);
      C.Aniso_Level           := Parse_Clamp (Get_Edit_String (H_Edt_AF), 1, 16, 16);
      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_AA);
      begin
         if Idx in 0 .. 2 then
            C.AA_Mode := AA_Mode_Kind'Val (Idx);
         end if;
      end;
      C.CAS_Sharpening_Pct := Parse_Clamp (Get_Edit_String (H_Edt_CAS), 0, 100, 45);
      Apply_INI_Line (C, "FXAA_Shader_Hash=" & Get_Edit_String (H_Edt_FXAAHash), Applied);

      C.Enable_Depth_AO        := Get_Check (H_Chk_AO);
      C.AO_Strength_Pct        := Parse_Clamp (Get_Edit_String (H_Edt_AO), 0, 100, 55);
      C.Enable_Black_Floor_Cal := Get_Check (H_Chk_BlackFlr);
      C.Black_Floor_Lift_Pct   := Parse_Clamp (Get_Edit_String (H_Edt_BlackLift), 0, 100, 15);
      C.Contrast_Pct           := Parse_Clamp (Get_Edit_String (H_Edt_Contrast), 0, 200, 105);

      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_Spatial);
      begin
         if Idx in 0 .. 3 then
            C.Spatial_Mode := Spatial_Mode_Kind'Val (Idx);
         end if;
      end;
      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_AudioRate);
      begin
         if Idx in 0 .. 1 then
            C.Audio_Rate_Mode := Audio_Rate_Mode_Kind'Val (Idx);
         end if;
      end;
      C.Binaural_Crossfeed_Pct := Parse_Clamp (Get_Edit_String (H_Edt_Crossfeed), 0, 100, 35);
      C.Enable_Audio_Exciter   := Get_Check (H_Chk_Exciter);
      C.Audio_Exciter_Pct      := Parse_Clamp (Get_Edit_String (H_Edt_Exciter), 0, 100, 35);

      C.Enable_Reverb_Tuning   := Get_Check (H_Chk_Reverb);
      C.Reverb_Wet_Scale_Pct   := Parse_Clamp (Get_Edit_String (H_Edt_RevWet), 0, 200, 130);
      C.Reverb_Decay_Scale_Pct := Parse_Clamp (Get_Edit_String (H_Edt_RevDecay), 0, 200, 125);
      C.Enable_Sub_Bass_Boost  := Get_Check (H_Chk_SubBass);
      C.Sub_Bass_Freq          := Parse_Clamp (Get_Edit_String (H_Edt_SubFreq), 30, 120, 65);
      C.Sub_Bass_Gain_Tenths   := Parse_Clamp (Get_Edit_String (H_Edt_SubGain), 0, 120, 45);
      C.Enable_Reactive_Audio    := Get_Check (H_Chk_ReactAud);
      C.Enable_Room_Acoustics    := Get_Check (H_Chk_RoomAcst);
      C.Enable_Ghost_Audio_Scale := Get_Check (H_Chk_GhostAud);
      C.Reactive_Audio_Pct       := Parse_Clamp (Get_Edit_String (H_Edt_ReactPct), 0, 200, 100);

      C.Enable_AI_Enhancement      := Get_Check (H_Chk_AI);
      C.AI_Aggression_Pct          := Parse_Clamp (Get_Edit_String (H_Edt_AIAgg), 100, 300, 165);
      C.AI_Speed_Pct               := Parse_Clamp (Get_Edit_String (H_Edt_AISpd), 100, 200, 125);
      C.AI_Warp_Pressure_Pct       := Parse_Clamp (Get_Edit_String (H_Edt_AIWarp), 100, 250, 150);
      C.AI_HP_Scale_Pct            := Parse_Clamp (Get_Edit_String (H_Edt_AIHP), 50, 250, 100);
      C.AI_Fatal_Frame_Pct         := Parse_Clamp (Get_Edit_String (H_Edt_AIFF), 50, 150, 100);
      C.Enable_AI_Multi_Ghost      := Get_Check (H_Chk_AIMulti);
      C.Enable_AI_Relentless_Evade := Get_Check (H_Chk_AIEvade);

      C.Enable_Costume_Unlock   := Get_Check (H_Chk_Costumes);
      C.Enable_Nightmare_Unlock := Get_Check (H_Chk_Nightmare);
      C.Enable_Mesh_Overrides   := Get_Check (H_Chk_MeshOvr);
      C.Enable_Audio_Swaps      := Get_Check (H_Chk_AudioSwap);

      C.Enable_FPS_Unlock       := Get_Check (H_Chk_FPS);
      C.Target_FPS              := Parse_Clamp (Get_Edit_String (H_Edt_FPS), 60, 240, 120);
      C.Enable_Cloth_Stabilize  := Get_Check (H_Chk_Cloth);

      C.Enable_Gyro_Aiming      := Get_Check (H_Chk_Gyro);
      C.Gyro_Sensitivity_Pct    := Parse_Clamp (Get_Edit_String (H_Edt_GyroSens), 25, 300, 100);
      C.Gyro_Require_Aim        := Get_Check (H_Chk_GyroAim);
      C.Gyro_Invert_Y           := Get_Check (H_Chk_GyroInvY);

      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_HUD);
      begin
         if Idx in 0 .. 2 then
            C.HUD_Mode := HUD_Mode_Kind'Val (Idx);
         end if;
      end;

      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_Radio);
      begin
         if Idx in 0 .. 2 then
            C.Spirit_Radio_Mode := Spirit_Radio_Mode_Kind'Val (Idx);
         end if;
      end;

      C.Enable_HDR_PostFX_Hook := Get_Check (H_Chk_HDR_Hook);
      C.Fix_HDR_Adaptation_FPS := Get_Check (H_Chk_Fix_Adapt);
      C.Native_FXAA_Off        := Get_Check (H_Chk_Nat_FXAA);
      C.Disable_Film_Grain     := Get_Check (H_Chk_No_Grain);
      C.Disable_Vignette       := Get_Check (H_Chk_No_Vig);
      C.Disable_DOF            := Get_Check (H_Chk_No_DOF);
      C.Disable_Frameskip_FX   := Get_Check (H_Chk_No_FSkip);
      C.HDR_Exposure_Scale_Pct := Parse_Clamp (Get_Edit_String (H_Edt_ExpScale), 50, 200, 100);
      C.HDR_Bloom_Scale_Pct    := Parse_Clamp (Get_Edit_String (H_Edt_BlmScale), 0, 200, 100);
      C.HDR_Darkness_Scale_Pct := Parse_Clamp (Get_Edit_String (H_Edt_DrkScale), 0, 200, 100);
      C.HDR_Adapt_Speed_Pct    := Parse_Clamp (Get_Edit_String (H_Edt_AdpScale), 25, 200, 100);
      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_ShadowTier);
      begin
         if Idx in 0 .. 2 then
            C.Shadow_Quality_Tier := Shadow_Tier_Kind'Val (Idx);
         end if;
      end;
      declare
         Idx : constant Integer := Get_Combo_Sel (H_Cmb_RendScale);
      begin
         case Idx is
            when 1      => C.Render_Scale_Pct := 125;
            when 2      => C.Render_Scale_Pct := 150;
            when 3      => C.Render_Scale_Pct := 175;
            when 4      => C.Render_Scale_Pct := 200;
            when others => C.Render_Scale_Pct := 100;
         end case;
      end;
      C.Log_Shadow_Allocs   := Get_Check (H_Chk_Log_Shadow);
      C.Enable_Telemetry    := Get_Check (H_Chk_Telemetry);
      C.Enable_Dev_Hotkeys  := Get_Check (H_Chk_DevKeys);
      C.Telemetry_Sample_Ms := Parse_Clamp (Get_Edit_String (H_Edt_SampleMs), 50, 5000, 250);
      declare
         Raw_S : constant String := Get_Edit_String (H_Edt_TelDir);
         F_I   : Positive := Raw_S'First;
         L_I   : Natural  := Raw_S'Last;
      begin
         while F_I <= L_I and then (Raw_S (F_I) = '"' or else Raw_S (F_I) = ''' or else Raw_S (F_I) = ' ') loop
            F_I := F_I + 1;
         end loop;
         while L_I >= F_I and then (Raw_S (L_I) = '"' or else Raw_S (L_I) = ''' or else Raw_S (L_I) = ' ') loop
            L_I := L_I - 1;
         end loop;
         if F_I > L_I then
            C.Telemetry_Dir := (Data => [others => ' '], Len => 0);
         elsif L_I - F_I + 1 <= Max_Path_Length then
            C.Telemetry_Dir := Make_Bounded_Path (Raw_S (F_I .. L_I));
         end if;
      end;

      return C;
   end Read_Config_From_Controls;

   procedure Refresh_Backup_List is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      Ign  : constant LRESULT := SendMessageW (H_Cmb_Backups, CB_RESETCONTENT, 0, 0);
      pragma Unreferenced (Ign);
   begin
      G_Backup_Names := List_Backups (GDir);
      if G_Backup_Names.Is_Empty then
         Add_Combo_Item (H_Cmb_Backups, "(No backups yet)");
         Set_Combo_Sel (H_Cmb_Backups, 0);
      else
         for S of G_Backup_Names loop
            Add_Combo_Item (H_Cmb_Backups, S);
         end loop;
         Set_Combo_Sel (H_Cmb_Backups, 0);
      end if;
   end Refresh_Backup_List;

   function Find_Bundled_DLL return String is
      Exe_Dir : constant String := Get_Executable_Dir;
      Cur_Dir : constant String := Ada.Directories.Current_Directory;
   begin
      if Exe_Dir'Length > 0 and then Ada.Directories.Exists (Exe_Dir & "\dinput8.dll") then
         return Exe_Dir & "\dinput8.dll";
      elsif Exe_Dir'Length > 0 and then Ada.Directories.Exists (Exe_Dir & "\bin\dinput8.dll") then
         return Exe_Dir & "\bin\dinput8.dll";
      elsif Ada.Directories.Exists (Cur_Dir & "\dinput8.dll") then
         return Cur_Dir & "\dinput8.dll";
      elsif Ada.Directories.Exists (Cur_Dir & "\bin\dinput8.dll") then
         return Cur_Dir & "\bin\dinput8.dll";
      else
         return "";
      end if;
   end Find_Bundled_DLL;

   procedure Update_Status_Banner is
      use type Ada.Directories.File_Size;
      GDir    : constant String := Get_Edit_String (H_Game_Dir);
      DLL     : constant String := GDir & "\dinput8.dll";
      Src_DLL : constant String := Find_Bundled_DLL;
      Ini     : constant String := GDir & "\lunar_mods.ini";
   begin
      if not Is_Valid_Game_Dir (GDir) then
         Set_Text (H_Status_Label,
                   "Status: Game not found - click Auto-Detect or enter folder");
      elsif Ada.Directories.Exists (DLL) then
         if Src_DLL'Length > 0
           and then Ada.Directories.Size (Src_DLL) /= Ada.Directories.Size (DLL)
         then
            Set_Text (H_Status_Label,
                      "Status: dinput8.dll OUTDATED (will auto-update on Deploy / Launch)");
         else
            Set_Text (H_Status_Label,
                      "Status: dinput8.dll DEPLOYED (Up to date)  |  Config: "
                      & (if Ada.Directories.Exists (Ini) then "Saved" else "Not Saved Yet"));
         end if;
      else
         Set_Text (H_Status_Label,
                   "Status: Retail Install Clean (dinput8.dll NOT deployed)");
      end if;
   end Update_Status_Banner;

   function Make_Child
     (Parent     : HWND;
      Class_Name : String;
      Title      : String;
      Style      : DWORD;
      ExStyle    : DWORD;
      X, Y, W, H : Integer_32;
      ID         : HMENU := 0) return HWND
   is
      Ctrl : constant HWND :=
        CreateWindowExW
          (ExStyle, To_Wide (Class_Name), To_Wide (Title),
           WS_CHILD or WS_VISIBLE or Style,
           X, Y, W, H, Parent, ID, G_Inst, Null_Address);
   begin
      Set_Font (Ctrl, G_Font);
      return Ctrl;
   end Make_Child;

   procedure Add_Label (P : HWND; Text : String; X, Y, W, H : Integer_32) is
      Ign : constant HWND := Make_Child (P, "STATIC", Text, 0, 0, X, Y, W, H);
      pragma Unreferenced (Ign);
   begin
      null;
   end Add_Label;

   procedure Add_Group (P : HWND; Title : String; X, Y, W, H : Integer_32) is
      Ign : constant HWND := Make_Child (P, "BUTTON", Title, BS_GROUPBOX, 0, X, Y, W, H);
      pragma Unreferenced (Ign);
   begin
      null;
   end Add_Group;

   function Add_Edit
     (P : HWND; X, Y, W, H : Integer_32; Numeric : Boolean := True) return HWND is
     (Make_Child
        (P, "EDIT", "",
         WS_TABSTOP or ES_AUTOHSCROLL or (if Numeric then ES_NUMBER else 0),
         WS_EX_CLIENTEDGE, X, Y, W, H));

   function Add_Check (P : HWND; Title : String; X, Y, W, H : Integer_32) return HWND is
     (Make_Child (P, "BUTTON", Title, WS_TABSTOP or BS_AUTOCHECKBOX, 0, X, Y, W, H));

   function Add_Combo (P : HWND; X, Y, W, H : Integer_32) return HWND is
     (Make_Child (P, "COMBOBOX", "", WS_TABSTOP or CBS_DROPDOWNLIST or WS_VSCROLL, 0, X, Y, W, H));

   function Add_Button
     (P : HWND; Title : String; X, Y, W, H : Integer_32; ID : HMENU) return HWND is
     (Make_Child (P, "BUTTON", Title, WS_TABSTOP or BS_PUSHBUTTON, 0, X, Y, W, H, ID));

   procedure Build_UI is
      Ign : HWND;
      P0, P1, P2, P3, P4, P5, P6 : HWND;
      pragma Unreferenced (Ign);
   begin
      --  Persistent Top Bar: Game Folder + Auto-Detect + Presets + VFS Master Toggle
      Add_Label (G_Main, "Game Folder:", 14, 15, 82, 20);
      H_Game_Dir := Add_Edit (G_Main, 98, 12, 504, 23, Numeric => False);
      Ign := Add_Button (G_Main, "Auto-Detect", 610, 11, 96, 25, ID_BTN_AUTO_DETECT);

      Add_Label (G_Main, "Preset:", 14, 47, 82, 20);
      H_Preset_Combo := Add_Combo (G_Main, 98, 44, 178, 110);
      Add_Combo_Item (H_Preset_Combo, "Vanilla");
      Add_Combo_Item (H_Preset_Combo, "Purist Enhanced");
      Add_Combo_Item (H_Preset_Combo, "HDR Cinema");
      Set_Combo_Sel (H_Preset_Combo, 1);
      Ign := Add_Button (G_Main, "Apply Preset", 284, 43, 102, 25, ID_BTN_APPLY_PRESET);

      H_Chk_VFS := Add_Check
        (G_Main, "Non-Destructive VFS (retail files untouched)", 400, 46, 306, 20);

      --  Native SysTabControl32 (5 clean category tabs)
      H_Tab_Ctrl := CreateWindowExW
        (0, To_Wide ("SysTabControl32"), To_Wide (""),
         WS_CHILD or WS_VISIBLE or WS_CLIPSIBLINGS or WS_CLIPCHILDREN or WS_TABSTOP,
         14, 78, 692, 400, G_Main, ID_MAIN_TABS, G_Inst, Null_Address);
      Set_Font (H_Tab_Ctrl, G_Font);

      Add_Tab_Item (H_Tab_Ctrl, Tab_Graphics, "Graphics");
      Add_Tab_Item (H_Tab_Ctrl, Tab_Audio,    "Audio");
      Add_Tab_Item (H_Tab_Ctrl, Tab_Enemy_AI, "Enemy AI");
      Add_Tab_Item (H_Tab_Ctrl, Tab_Extras,   "Extras && Tools");
      Add_Tab_Item (H_Tab_Ctrl, Tab_Backups,   "Backups && Deploy");
      Add_Tab_Item (H_Tab_Ctrl, Tab_HDR_Dev,   "HDR / Shadows && Dev");
      Add_Tab_Item (H_Tab_Ctrl, Tab_Live_Warp, "Live Warp");

      --  Create 7 dedicated tab page container windows as children of H_Tab_Ctrl
      --  so they always stay above the tab background in Z-order.
      --  Note: Do NOT set WS_CLIPCHILDREN here, because BS_GROUPBOX interiors are
      --  transparent and require the page's WM_ERASEBKGND to clear previous tab pixels.
      for I in Tab_Index loop
         G_Tab_Pages (I) := CreateWindowExW
           (0, To_Wide ("LunarTabPageWnd"), To_Wide (""),
            WS_CHILD or WS_CLIPSIBLINGS
            or (if I = Tab_Graphics then WS_VISIBLE else 0),
            6, 28, 678, 366, H_Tab_Ctrl, 0, G_Inst, Null_Address);
      end loop;

      P0 := G_Tab_Pages (Tab_Graphics);
      P1 := G_Tab_Pages (Tab_Audio);
      P2 := G_Tab_Pages (Tab_Enemy_AI);
      P3 := G_Tab_Pages (Tab_Extras);
      P4 := G_Tab_Pages (Tab_Backups);
      P5 := G_Tab_Pages (Tab_HDR_Dev);
      P6 := G_Tab_Pages (Tab_Live_Warp);

      --  ======================================================================
      --  TAB 0: GRAPHICS (#2, #5, #6, #7, #14 + Hybrid Yield)
      --  ======================================================================
      H_Chk_Yield := Add_Check
        (P0, "Option C Hybrid: Yield HDR && PostFX to External Overlay (ReShade / Special K)",
         12, 6, 640, 20);

      H_Chk_FPS := Add_Check (P0, "#14 Unlock FPS (60-240):", 12, 32, 184, 20);
      H_Edt_FPS := Add_Edit (P0, 200, 30, 48, 22);
      H_Chk_Cloth := Add_Check
        (P0, "Stabilize Cloth && Physics Timestep (Recommended > 60 FPS)",
         260, 32, 396, 20);

      Add_Group (P0, "Lighting, Shadow && Bloom (#2)", 10, 60, 318, 124);
      H_Chk_Light := Add_Check (P0, "Enable XML Lighting && Bloom Tweaks", 22, 78, 294, 20);
      Add_Label (P0, "Shadow Bias %:", 24, 105, 96, 18);
      H_Edt_Bias := Add_Edit (P0, 122, 102, 48, 22);
      Add_Label (P0, "Face Bloom %:", 24, 131, 96, 18);
      H_Edt_Bloom := Add_Edit (P0, 122, 128, 48, 22);
      Add_Label (P0, "Local Light %:", 24, 157, 96, 18);
      H_Edt_LocalLt := Add_Edit (P0, 122, 154, 48, 22);
      Add_Label (P0, "100 = Vanilla", 178, 105, 142, 18);
      Add_Label (P0, "75 = Crisper shadows", 178, 131, 142, 18);
      Add_Label (P0, "50 = Subtle bloom", 178, 157, 142, 18);

      Add_Group (P0, "Native 16-Bit scRGB HDR (#5)", 338, 60, 320, 124);
      H_Chk_HDR := Add_Check (P0, "Enable 16-Bit scRGB HDR Swapchain", 350, 78, 296, 20);
      Add_Label (P0, "Peak Brightness (Nits):", 354, 106, 146, 18);
      H_Edt_PeakNits := Add_Edit (P0, 504, 103, 64, 22);
      Add_Label (P0, "Paper White (Nits):", 354, 133, 146, 18);
      H_Edt_PaperWht := Add_Edit (P0, 504, 130, 64, 22);
      Add_Label (P0, "Range: Peak 200-4000 | Paper White 80-500", 354, 159, 292, 18);

      Add_Group (P0, "Anti-Aliasing && Anisotropic Filtering (#6)", 10, 192, 318, 168);
      H_Chk_AF := Add_Check (P0, "Force Anisotropic Filtering (1-16x)", 22, 211, 226, 20);
      H_Edt_AF := Add_Edit (P0, 256, 209, 52, 22);
      Add_Label (P0, "AA Mode:", 22, 240, 66, 18);
      H_Cmb_AA := Add_Combo (P0, 92, 237, 222, 100);
      Add_Combo_Item (H_Cmb_AA, "Vanilla FXAA");
      Add_Combo_Item (H_Cmb_AA, "Disable FXAA");
      Add_Combo_Item (H_Cmb_AA, "Replace FXAA -> SMAA + CAS");
      Add_Label (P0, "CAS Sharp %:", 22, 269, 86, 18);
      H_Edt_CAS := Add_Edit (P0, 110, 266, 52, 22);
      H_Chk_Log_Hash := Add_Check (P0, "Log Shader Hashes", 174, 268, 142, 20);
      Add_Label (P0, "FXAA Hash:", 22, 297, 76, 18);
      H_Edt_FXAAHash := Add_Edit (P0, 102, 294, 212, 22, Numeric => False);
      Add_Label
        (P0, "0x0...0 = auto-detect, or paste logged PS hash.",
         22, 326, 294, 22);

      Add_Group (P0, "Depth AO && Black-Floor Calibration (#7)", 338, 192, 320, 168);
      H_Chk_AO := Add_Check (P0, "Enable Depth-Aware Reversed-Depth AO", 350, 212, 294, 20);
      Add_Label (P0, "AO Strength % (0-100):", 354, 239, 152, 18);
      H_Edt_AO := Add_Edit (P0, 510, 236, 58, 22);
      H_Chk_BlackFlr := Add_Check
        (P0, "Enable Black-Floor && Contrast Calibration", 350, 268, 294, 20);
      Add_Label (P0, "Black Crush % (0-100):", 354, 296, 152, 18);
      H_Edt_BlackLift := Add_Edit (P0, 510, 293, 58, 22);
      Add_Label (P0, "Contrast % (0-200):", 354, 324, 152, 18);
      H_Edt_Contrast := Add_Edit (P0, 510, 321, 58, 22);

      --  ======================================================================
      --  TAB 1: AUDIO (#8, #9, #13 Audio Swaps, #17 Spirit Radio, #23 Reactive)
      --  ======================================================================
      Add_Group (P1, "3D Spatial (#8), Mastering Rate && Hi-Fi Clarity (#24)", 10, 4, 648, 66);
      Add_Label (P1, "Spatial Mode:", 22, 22, 88, 18);
      H_Cmb_Spatial := Add_Combo (P1, 114, 19, 314, 120);
      Add_Combo_Item (H_Cmb_Spatial, "Vanilla (Stereo / System Default)");
      Add_Combo_Item (H_Cmb_Spatial, "Force 5.1 Surround (Atmos / DTS / Sonic)");
      Add_Combo_Item (H_Cmb_Spatial, "Force 7.1 Surround (Atmos / DTS / Sonic)");
      Add_Combo_Item (H_Cmb_Spatial, "Built-In Binaural Crossfeed (Headphones)");
      Add_Label (P1, "Master Hz:", 438, 22, 70, 18);
      H_Cmb_AudioRate := Add_Combo (P1, 510, 19, 136, 90);
      Add_Combo_Item (H_Cmb_AudioRate, "Native (48 kHz)");
      Add_Combo_Item (H_Cmb_AudioRate, "Hi-Res (96 kHz)");
      Add_Label (P1, "Crossfeed %:", 22, 46, 86, 18);
      H_Edt_Crossfeed := Add_Edit (P1, 114, 43, 46, 21);
      H_Chk_Exciter := Add_Check
        (P1, "Hi-Fi Clarity Exciter % (0-100):", 174, 45, 206, 19);
      H_Edt_Exciter := Add_Edit (P1, 384, 43, 46, 21);
      Add_Label (P1, "Restores air on 10-17kHz Wii SFX.", 438, 46, 208, 18);

      Add_Group (P1, "Room Acoustics && Sub-Bass Presence (#9)", 10, 74, 648, 98);
      H_Chk_Reverb := Add_Check
        (P1, "Enable Corridor && Room Acoustics Reverb Tuning (XAudio2FX)", 24, 90, 460, 19);
      Add_Label (P1, "Wet/Dry % (0-200):", 24, 112, 124, 18);
      H_Edt_RevWet := Add_Edit (P1, 152, 109, 54, 21);
      Add_Label (P1, "Decay % (0-200):", 220, 112, 112, 18);
      H_Edt_RevDecay := Add_Edit (P1, 336, 109, 54, 21);
      Add_Label (P1, "(100 = Vanilla)", 402, 112, 124, 18);
      H_Chk_SubBass := Add_Check
        (P1, "Enable Low-Shelf Sub-Bass Presence Boost with Soft Limiter", 24, 132, 460, 19);
      Add_Label (P1, "Cutoff Hz (30-120):", 24, 152, 124, 18);
      H_Edt_SubFreq := Add_Edit (P1, 152, 149, 54, 21);
      Add_Label (P1, "Gain (0.1 dB, 0-120):", 220, 152, 134, 18);
      H_Edt_SubGain := Add_Edit (P1, 358, 149, 54, 21);
      Add_Label (P1, "(45 = +4.5 dB)", 424, 152, 130, 18);

      Add_Group (P1, "Reactive Horror Audio (#23 - Synergizes #8, #9, #17)", 10, 176, 648, 64);
      H_Chk_ReactAud := Add_Check
        (P1, "Enable Reactive Horror Audio", 22, 193, 206, 19);
      H_Chk_RoomAcst := Add_Check
        (P1, "Room-Adaptive Reverb", 234, 193, 166, 19);
      H_Chk_GhostAud := Add_Check
        (P1, "Ghost Proximity && Blossoming", 406, 193, 240, 19);
      Add_Label (P1, "Intensity % (0-200):", 24, 216, 124, 18);
      H_Edt_ReactPct := Add_Edit (P1, 152, 213, 54, 21);
      Add_Label
        (P1, "Adapts reverb per room && surges sub-bass/radio near ghosts.",
         216, 216, 434, 18);

      Add_Group (P1, "Wii-Style Spirit Radio / Telephone Audio Filter (#17)", 10, 244, 648, 54);
      Add_Label (P1, "Spirit Radio Mode:", 24, 265, 132, 18);
      H_Cmb_Radio := Add_Combo (P1, 160, 262, 480, 110);
      Add_Combo_Item (H_Cmb_Radio, "Off (Clean Vanilla Audio)");
      Add_Combo_Item (H_Cmb_Radio, "Voices && Radio (Wii Remote Band-Pass 380-2800 Hz)");
      Add_Combo_Item (H_Cmb_Radio, "Full Mix Telephone (Global Lo-Fi Radio Filter)");

      Add_Group (P1, "Remastered BGM, Original Wii SFX && Voice Swaps (#13)", 10, 302, 648, 60);
      H_Chk_AudioSwap := Add_Check
        (P1, "Enable Custom Audio Swaps (Virtual-Append + MS-ADPCM SFX)",
         24, 318, 436, 19);
      Ign := Add_Button
        (P1, "Audio Workshop...", 468, 319, 176, 32, ID_BTN_AUDIO_WS);
      Add_Label
        (P1, "Preview any track before dumping; swap .ogg/.wav in custom_audio\.",
         24, 339, 436, 18);

      --  ======================================================================
      --  TAB 2: ENEMY AI (#10)
      --  ======================================================================
      Add_Group (P2, "Combat Ghost AI Overhaul (#10)", 10, 12, 648, 68);
      H_Chk_AI := Add_Check
        (P2, "Enable Combat Ghost AI Enhancements across all 26 ghost && boss classes (Live-Toggleable)",
         24, 33, 618, 20);
      Add_Label
        (P2, "Scripted cutscene && passive apparition ghosts are automatically excluded.",
         42, 55, 594, 18);

      Add_Group (P2, "Aggression && Movement Pace", 10, 90, 318, 152);
      Add_Label (P2, "Aggression % (100-300):", 24, 118, 194, 18);
      H_Edt_AIAgg := Add_Edit (P2, 226, 115, 64, 22);
      Add_Label (P2, "Chase Speed % (100-200):", 24, 150, 194, 18);
      H_Edt_AISpd := Add_Edit (P2, 226, 147, 64, 22);
      Add_Label (P2, "Warp Pressure % (100-250):", 24, 182, 194, 18);
      H_Edt_AIWarp := Add_Edit (P2, 226, 179, 64, 22);
      Add_Label (P2, "100% = Vanilla cadence && movement speed.", 24, 212, 290, 18);

      Add_Group (P2, "Difficulty Decoupling", 338, 90, 320, 152);
      Add_Label (P2, "Ghost HP Scale % (50-250):", 352, 118, 190, 18);
      H_Edt_AIHP := Add_Edit (P2, 550, 115, 64, 22);
      Add_Label (P2, "Fatal Frame % (50-150):", 352, 150, 190, 18);
      H_Edt_AIFF := Add_Edit (P2, 550, 147, 64, 22);
      Add_Label
        (P2, "Tune Ghost HP or Fatal Frame timing independently of aggression (100% = Vanilla).",
         352, 182, 294, 52);

      Add_Group (P2, "Tactical Behavior Flags", 10, 252, 648, 102);
      H_Chk_AIMulti := Add_Check
        (P2, "Multi-Ghost Coordinated Pressure (secondary ghosts flank instead of idling)",
         24, 276, 616, 20);
      H_Chk_AIEvade := Add_Check
        (P2, "Relentless Camera Counter-Evasion (enables phase-2 sidestep && evasion patterns)",
         24, 304, 616, 20);
      Add_Label
        (P2, "Multi-ghost pressure automatically pauses whenever the player is grabbed or in a cutscene.",
         24, 330, 616, 18);

      --  ======================================================================
      --  TAB 3: EXTRAS & TOOLS (#3, #4, #11, #12, #15, #16, #18)
      --  ======================================================================
      Add_Group (P3, "Intro Skip, Menu Flashes, Horror HUD && Button Prompts (#3, #4, #16)", 10, 6, 648, 134);
      H_Chk_Intro := Add_Check
        (P3, "#3 Skip Intro / Company Logos (All Languages)", 24, 25, 318, 20);
      H_Chk_No_Flash := Add_Check
        (P3, "Disable Start && Load Menu Flashes", 348, 25, 300, 20);
      H_Chk_Prompts := Add_Check
        (P3, "#4 Enable Button Prompt Overrides (btn_tex.kslt BC3)", 24, 51, 420, 20);
      Add_Label (P3, "Prompt Pack:", 42, 78, 84, 18);
      H_Cmb_Prompts := Add_Combo (P3, 130, 75, 250, 100);
      Add_Combo_Item (H_Cmb_Prompts, "Vanilla");
      Add_Combo_Item (H_Cmb_Prompts, "PlayStation (Built-In BC3)");
      Add_Combo_Item (H_Cmb_Prompts, "Custom DDS (custom_glyphs\)");
      Ign := Add_Button (P3, "Extract Button DDS...", 394, 74, 166, 25, ID_BTN_EXTRACT_DDS);

      Add_Label (P3, "#16 Horror HUD:", 24, 109, 136, 18);
      H_Cmb_HUD := Add_Combo (P3, 164, 106, 260, 110);
      Add_Combo_Item (H_Cmb_HUD, "Vanilla HUD");
      Add_Combo_Item (H_Cmb_HUD, "Minimalist Horror (Hide Life/Hints)");
      Add_Combo_Item (H_Cmb_HUD, "Immersive Zero HUD (Hide All Gauges)");
      Add_Label (P3, "VFS .kscl (menus && lens kept)", 434, 109, 214, 18);

      Add_Group (P3, "Memory-Only Progression Unlocks (#11, #18)", 10, 146, 648, 82);
      H_Chk_Costumes := Add_Check
        (P3, "#11 Unlock In-Game Costumes, Accessories && Clear Bonuses (Memory-Only)",
         24, 163, 614, 20);
      H_Chk_Nightmare := Add_Check
        (P3, "#18 Unlock Nightmare Difficulty (New Game && Chapter Select, Memory-Only)",
         24, 184, 614, 20);
      Add_Label
        (P3, "Leaves SAVEDATA untouched (unchecking restores vanilla). Paid DLC checks are never touched.",
         42, 205, 604, 18);

      Add_Group (P3, "Console Gyro Aiming (#15)", 10, 234, 318, 126);
      H_Chk_Gyro := Add_Check
        (P3, "Enable HID Gyro (DualSense/DS4/Switch)", 22, 253, 294, 20);
      Add_Label (P3, "Sensitivity % (25-300):", 24, 280, 148, 18);
      H_Edt_GyroSens := Add_Edit (P3, 176, 277, 56, 22);
      H_Chk_GyroAim := Add_Check
        (P3, "Only While Aiming (L2 / ZL / RMB)", 22, 305, 294, 20);
      H_Chk_GyroInvY := Add_Check
        (P3, "Invert Gyro Vertical (Y) Axis", 22, 330, 294, 20);

      Add_Group (P3, "Mesh && Texture Workshop (#12)", 338, 234, 320, 126);
      H_Chk_MeshOvr := Add_Check
        (P3, "Enable .gmpk Mesh/Texture VFS Overrides", 350, 253, 296, 20);
      Ign := Add_Button
        (P3, "Open Mesh && Texture Workshop...", 350, 279, 294, 30, ID_BTN_WORKSHOP);
      Add_Label
        (P3, "Hide sub-meshes, extract G1T .dds, and repack 1:1 or 4K textures across 241 .gmpk models.",
         350, 314, 294, 40);

      --  ======================================================================
      --  TAB 4: BACKUPS & DEPLOY
      --  ======================================================================
      Add_Group (P4, "Multiple Timestamped Backups (Config + Retail Assets + SAVEDATA)", 10, 12, 648, 158);
      Add_Label (P4, "Saved Backup Snapshots:", 24, 38, 180, 18);
      H_Cmb_Backups := Add_Combo (P4, 24, 60, 618, 180);
      Ign := Add_Button (P4, "Create Backup",    24, 96, 196, 30, ID_BTN_BACKUP_CREATE);
      Ign := Add_Button (P4, "Restore Selected", 234, 96, 196, 30, ID_BTN_BACKUP_REST);
      Ign := Add_Button (P4, "Delete Backup",    444, 96, 198, 30, ID_BTN_BACKUP_DEL);
      Add_Label
        (P4, "Automatic safety snapshots are also created before every Deploy and Restore.",
         24, 138, 618, 18);

      Add_Group (P4, "Clean Uninstall && VFS Maintenance", 10, 182, 648, 172);
      Add_Label
        (P4, "All asset overrides live non-destructively inside lunar_mods\vfs\. Original retail files under binary\ are never overwritten.",
         24, 208, 618, 36);
      Ign := Add_Button
        (P4, "Uninstall Mod (Remove dinput8.dll from Game Folder)",
         24, 256, 356, 32, ID_BTN_REMOVE_DLL);
      Add_Label
        (P4, "Uninstalling restores a 100% vanilla launch immediately while preserving your saved settings and backups.",
         24, 302, 618, 34);

      --  ======================================================================
      --  TAB 5: HDR / SHADOWS & DEV (#19, #20, #21, #22)
      --  ======================================================================
      Add_Group (P5, "Live HDR && Post-FX Master Hook (#19)", 10, 4, 648, 134);
      H_Chk_HDR_Hook := Add_Check
        (P5, "Enable Live HDR / Post-FX Master Hook", 22, 22, 274, 20);
      H_Chk_Fix_Adapt := Add_Check
        (P5, "Fix High-FPS Eye Adaptation Bug (1/30s -> 1/FPS)", 304, 22, 344, 20);
      H_Chk_Nat_FXAA := Add_Check
        (P5, "Native Engine FXAA Off", 22, 46, 168, 20);
      H_Chk_No_Grain := Add_Check
        (P5, "Disable Film Grain", 196, 46, 140, 20);
      H_Chk_No_Vig := Add_Check
        (P5, "Disable Vignette", 342, 46, 134, 20);
      H_Chk_No_DOF := Add_Check
        (P5, "Disable Depth of Field", 482, 46, 168, 20);
      H_Chk_No_FSkip := Add_Check
        (P5, "Disable Vintage 20fps Frameskip Stutter Effect", 22, 70, 320, 20);
      Add_Label
        (P5, "Live sliders apply via Save or in-game F9 reload.", 350, 72, 298, 18);
      Add_Label (P5, "Exposure %:", 24, 100, 74, 18);
      H_Edt_ExpScale := Add_Edit (P5, 100, 97, 46, 22);
      Add_Label (P5, "Bloom %:", 158, 100, 58, 18);
      H_Edt_BlmScale := Add_Edit (P5, 218, 97, 46, 22);
      Add_Label (P5, "Darkness %:", 276, 100, 74, 18);
      H_Edt_DrkScale := Add_Edit (P5, 352, 97, 46, 22);
      Add_Label (P5, "Adapt %:", 410, 100, 58, 18);
      H_Edt_AdpScale := Add_Edit (P5, 472, 97, 46, 22);
      Add_Label (P5, "(100 = Vanilla)", 530, 100, 114, 18);

      Add_Group (P5, "Shadow Resolution (#20) && Custom Internal Supersampling", 10, 144, 648, 74);
      Add_Label (P5, "Shadow Tier:", 22, 165, 82, 18);
      H_Cmb_ShadowTier := Add_Combo (P5, 106, 162, 248, 110);
      Add_Combo_Item (H_Cmb_ShadowTier, "Vanilla (2048 / 1536 Spot)");
      Add_Combo_Item (H_Cmb_ShadowTier, "Enhanced (4096 / 2048 Spot)");
      Add_Combo_Item (H_Cmb_ShadowTier, "Ultra (4096-8192 / 4096 Spot)");
      Add_Label (P5, "Render Scale:", 364, 165, 84, 18);
      H_Cmb_RendScale := Add_Combo (P5, 450, 162, 198, 150);
      Add_Combo_Item (H_Cmb_RendScale, "100% (Native Resolution)");
      Add_Combo_Item (H_Cmb_RendScale, "125% (Supersampled)");
      Add_Combo_Item (H_Cmb_RendScale, "150% (Supersampled)");
      Add_Combo_Item (H_Cmb_RendScale, "175% (Ultra SSAA)");
      Add_Combo_Item (H_Cmb_RendScale, "200% (4x Pixels, Heavy)");
      H_Chk_Log_Shadow := Add_Check
        (P5, "Log Shadow / RT Allocs", 22, 192, 174, 19);
      Add_Label
        (P5, "Scales 3D internal RTs && depth (16px aligned); SwapChain stays native.",
         202, 193, 446, 18);

      Add_Group (P5, "AI / Google Colab Telemetry && Live A/B Dev Tools (#21-#22)", 10, 222, 648, 138);
      H_Chk_Telemetry := Add_Check
        (P5, "Enable JSONL && CSV Telemetry", 22, 241, 226, 20);
      H_Chk_DevKeys := Add_Check
        (P5, "Enable Dev Hotkeys (F8-F11)", 256, 241, 206, 20);
      Add_Label (P5, "Sample (ms):", 470, 243, 86, 18);
      H_Edt_SampleMs := Add_Edit (P5, 560, 240, 56, 22);
      Add_Label
        (P5, "Log / Telemetry Folder (blank = <Game>\lunar_mods\logs):", 24, 267, 420, 18);
      H_Edt_TelDir := Add_Edit (P5, 24, 287, 444, 23, Numeric => False);
      Ign := Add_Button (P5, "Browse...", 476, 286, 82, 25, ID_BTN_BROWSE_LOGS);
      Ign := Add_Button (P5, "Open Logs", 564, 286, 84, 25, ID_BTN_OPEN_LOGS);
      Add_Label
        (P5, "Hotkeys: F8 = A/B Vanilla Bypass | F9 = Instant INI Reload | F10 = Cycle Post-FX | F11 = Bookmark"
         & ASCII.LF & "Outputs: telemetry_events.jsonl (pandas.read_json(..., lines=True)) + frametimes.csv (pandas.read_csv).",
         24, 318, 624, 36);

      --  ======================================================================
      --  TAB 6: LIVE WARP (Engine-Native Room Teleporter & Bookmarks)
      --  ======================================================================
      Add_Group (P6, "Live Game Connection && Current Location", 10, 4, 648, 66);
      H_Lbl_Warp_Conn := Make_Child
        (P6, "STATIC", "Waiting for FATAL_FRAME_MOL.exe (load into gameplay)...",
         0, 0, 22, 23, 624, 18);
      H_Lbl_Warp_Pos := Make_Child
        (P6, "STATIC", "Pos (mm): --  |  Prev Room: --",
         0, 0, 22, 44, 368, 18);
      H_Lbl_Warp_Result := Make_Child
        (P6, "STATIC", "Status: Idle",
         0, 0, 398, 44, 248, 18);

      Add_Group (P6, "Room Teleporter (Engine-Native Room Loader)", 10, 76, 648, 112);
      Add_Label (P6, "Area:", 22, 99, 40, 18);
      H_Cmb_Warp_Area := Make_Child
        (P6, "COMBOBOX", "", WS_TABSTOP or CBS_DROPDOWNLIST or WS_VSCROLL,
         0, 64, 96, 214, 180, ID_WARP_AREA_CMB);
      Add_Combo_Item (H_Cmb_Warp_Area, "All Playable Rooms (79)");
      Add_Combo_Item (H_Cmb_Warp_Area, "Haibara Infirmary (23)");
      Add_Combo_Item (H_Cmb_Warp_Area, "Rogetsu Hall (35)");
      Add_Combo_Item (H_Cmb_Warp_Area, "Yomotsuki && Lunar Temple (16)");
      Add_Combo_Item (H_Cmb_Warp_Area, "Lighthouse && Lunar Shrine (5)");
      Add_Combo_Item (H_Cmb_Warp_Area, "Special / Cutscene Stages (5)");
      Set_Combo_Sel (H_Cmb_Warp_Area, 0);

      Add_Label (P6, "Room:", 288, 99, 44, 18);
      H_Cmb_Warp_Room := Make_Child
        (P6, "COMBOBOX", "", WS_TABSTOP or CBS_DROPDOWNLIST or WS_VSCROLL,
         0, 334, 96, 312, 240, ID_WARP_ROOM_CMB);

      Add_Label (P6, "Room ID:", 22, 131, 60, 18);
      H_Edt_Warp_RoomID := Add_Edit (P6, 86, 128, 62, 22, Numeric => True);
      H_Btn_Warp_Room := Add_Button (P6, "Warp to Room", 158, 126, 132, 26, ID_BTN_WARP_ROOM);
      H_Btn_Warp_Prev := Add_Button (P6, "Return to Prev", 298, 126, 126, 26, ID_BTN_WARP_PREV);
      H_Btn_Warp_Doors := Add_Button (P6, "Unlock Room Doors", 432, 126, 152, 26, ID_BTN_WARP_DOORS);

      Add_Label
        (P6, "Uses native RoomChange transition (safe indoor spawn). Back up your save before skipping chapters.",
         22, 161, 624, 18);

      Add_Group (P6, "In-Room Coordinates && Saved Spot Bookmarks", 10, 194, 648, 166);
      Add_Label (P6, "X (mm):", 22, 217, 50, 18);
      H_Edt_Warp_X := Add_Edit (P6, 74, 214, 68, 22, Numeric => False);
      Add_Label (P6, "Y:", 150, 217, 16, 18);
      H_Edt_Warp_Y := Add_Edit (P6, 168, 214, 64, 22, Numeric => False);
      Add_Label (P6, "Z:", 240, 217, 16, 18);
      H_Edt_Warp_Z := Add_Edit (P6, 258, 214, 68, 22, Numeric => False);
      H_Btn_Warp_CopyPos := Add_Button (P6, "Copy Live", 336, 212, 84, 25, ID_BTN_WARP_COPY_POS);
      H_Btn_Warp_XYZ := Add_Button (P6, "Teleport XYZ", 426, 212, 100, 25, ID_BTN_WARP_XYZ);
      H_Btn_Warp_SaveBM := Add_Button (P6, "Save Bookmark", 532, 212, 114, 25, ID_BTN_WARP_SAVE_BM);

      H_Lst_Warp_Bookmarks := Make_Child
        (P6, "LISTBOX", "",
         WS_BORDER or WS_VSCROLL or WS_TABSTOP or LBS_NOTIFY or LBS_NOINTEGRALHEIGHT,
         WS_EX_CLIENTEDGE, 22, 244, 490, 106, ID_WARP_BM_LST);
      H_Btn_Warp_GoBM := Add_Button (P6, "Warp Bookmark", 520, 244, 126, 28, ID_BTN_WARP_GO_BM);
      H_Btn_Warp_BMXYZ := Add_Button (P6, "Teleport BM XYZ", 520, 278, 126, 28, ID_BTN_WARP_BM_XYZ);
      Ign := Add_Button (P6, "Delete Selected", 520, 312, 126, 28, ID_BTN_WARP_DEL_BM);

      --  Persistent Bottom Action Bar (Always accessible from every tab)
      H_Status_Label := Make_Child
        (G_Main, "STATIC", "Status: Checking...", 0, 0, 16, 488, 688, 20);
      Ign := Add_Button
        (G_Main, "1. Save Config && Build VFS Packs", 14, 514, 240, 34, ID_BTN_SAVE_BUILD);
      Ign := Add_Button
        (G_Main, "2. Deploy dinput8.dll", 262, 514, 204, 34, ID_BTN_DEPLOY_DLL);
      Ign := Add_Button
        (G_Main, "Launch Fatal Frame: MOL", 474, 514, 232, 34, ID_BTN_LAUNCH_GAME);
   end Build_UI;

   procedure Workshop_Load_Selected_Model is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      Idx  : constant Integer := Get_Combo_Sel (H_WS_ModelCombo);
      Ign  : constant LRESULT := SendMessageW (H_WS_SubmeshList, LB_RESETCONTENT, 0, 0);
      pragma Unreferenced (Ign);
   begin
      G_WS_Submeshes.Clear;
      if G_WS_Models.Is_Empty or else Idx < 0
        or else Idx + 1 > Natural (G_WS_Models.Length)
      then
         Set_Text (H_WS_InfoLabel, "No character .gmpk models found in binary\character\.");
         return;
      end if;

      declare
         Rel      : constant String := G_WS_Models (Idx + 1);
         Model_ID : constant String := Model_ID_From_Rel (Rel);
         Src_Path : constant String := GDir & "\binary\character\" & Rel;
         Rules_P  : constant String := GDir & "\lunar_mods\mesh_rules.ini";
         Hidden   : constant String_Vectors.Vector :=
           Load_Hidden_Submeshes (Rules_P, Model_ID);
         Tex_Cnt  : constant Natural := Count_GMPK_Textures (Src_Path);
      begin
         G_WS_Submeshes := Inspect_GMPK_Submeshes (Src_Path);
         Set_Text
           (H_WS_InfoLabel,
            "Model: " & Model_ID
            & " | G1T Textures: " & Trim_Img (Tex_Cnt)
            & " | Sub-Meshes: " & Trim_Img (Natural (G_WS_Submeshes.Length))
            & " | Folder: custom_textures\" & Model_ID & "\");

         for I in 1 .. Natural (G_WS_Submeshes.Length) loop
            declare
               S    : constant Submesh_Desc := G_WS_Submeshes (I);
               KeyS : constant String := To_String (S.Key);
               Line : constant String :=
                 "[" & KeyS & "]  "
                 & To_String (S.Part_Name)
                 & "   (" & Trim_Img (S.Tri_Count) & " tris | mat "
                 & Trim_Img (S.Material_Idx) & ")";
            begin
               Add_List_Item (H_WS_SubmeshList, Line);
               if Vec_Has_Str (Hidden, KeyS) then
                  Set_List_Sel (H_WS_SubmeshList, I - 1, True);
               end if;
            end;
         end loop;
      end;
   end Workshop_Load_Selected_Model;

   function Workshop_Collect_Hidden return String_Vectors.Vector is
      Res : String_Vectors.Vector;
   begin
      for I in 1 .. Natural (G_WS_Submeshes.Length) loop
         if Is_List_Sel (H_WS_SubmeshList, I - 1) then
            Res.Append (To_String (G_WS_Submeshes (I).Key));
         end if;
      end loop;
      return Res;
   end Workshop_Collect_Hidden;

   procedure Close_Workshop is
      Ign_B : BOOL;
      pragma Unreferenced (Ign_B);
   begin
      if G_Workshop /= Null_HWND then
         Ign_B := EnableWindow (G_Main, 1);
         Ign_B := DestroyWindow (G_Workshop);
         G_Workshop := Null_HWND;
         Ign_B := SetForegroundWindow (G_Main);
      end if;
   end Close_Workshop;

   procedure Handle_Workshop_Command (Cmd_ID : Natural; Notify_Code : Natural) is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      Idx  : constant Integer := Get_Combo_Sel (H_WS_ModelCombo);
      Ign  : Integer_32;
      pragma Unreferenced (Ign);
   begin
      if Cmd_ID = ID_WS_MODEL_CMB then
         if Notify_Code = CBN_SELCHANGE then
            Workshop_Load_Selected_Model;
         end if;
         return;
      elsif Cmd_ID = ID_WS_CLOSE then
         Close_Workshop;
         return;
      elsif Cmd_ID = ID_WS_CLEAR_SEL then
         for I in 1 .. Natural (G_WS_Submeshes.Length) loop
            Set_List_Sel (H_WS_SubmeshList, I - 1, False);
         end loop;
         return;
      end if;

      if G_WS_Models.Is_Empty or else Idx < 0
        or else Idx + 1 > Natural (G_WS_Models.Length)
      then
         return;
      end if;

      declare
         Rel        : constant String := G_WS_Models (Idx + 1);
         Model_ID   : constant String := Model_ID_From_Rel (Rel);
         Src_Path   : constant String := GDir & "\binary\character\" & Rel;
         Dst_Path   : constant String := GDir & "\lunar_mods\vfs\binary\character\" & Rel;
         Rules_Path : constant String := GDir & "\lunar_mods\mesh_rules.ini";
         Cust_Dir   : constant String := GDir & "\lunar_mods\custom_textures\" & Model_ID;
         Ext_Dir    : constant String := GDir & "\lunar_mods\extracted_textures\" & Model_ID;
      begin
         case Cmd_ID is
            when ID_WS_SAVE_RULES =>
               declare
                  Hidden : constant String_Vectors.Vector := Workshop_Collect_Hidden;
               begin
                  Save_Hidden_Submeshes (Rules_Path, Model_ID, Hidden);
                  Ign := MessageBoxW
                    (G_Workshop,
                     To_Wide ("Saved " & Trim_Img (Natural (Hidden.Length))
                              & " hidden sub-mesh rule(s) for " & Model_ID & "."
                              & ASCII.LF & "Click 'Build Model VFS Override' or '1. Save Config & Build VFS Packs' to apply."),
                     To_Wide ("Mesh Rules Saved"), MB_OK or MB_ICONINFORMATION);
               end;

            when ID_WS_BUILD_MODEL =>
               declare
                  Hidden : constant String_Vectors.Vector := Workshop_Collect_Hidden;
                  H_Cnt  : Natural := 0;
                  T_Cnt  : Natural := 0;
               begin
                  Save_Hidden_Submeshes (Rules_Path, Model_ID, Hidden);
                  Build_Patched_GMPK
                    (Src_Path, Dst_Path, Hidden, Cust_Dir, H_Cnt, T_Cnt);
                  if H_Cnt = 0 and then T_Cnt = 0 then
                     Delete_If_Exists (Dst_Path);
                     Ign := MessageBoxW
                       (G_Workshop,
                        To_Wide ("No sub-meshes hidden and no custom tex_NNN.dds found for " & Model_ID & "."
                                 & ASCII.LF & "Cleared VFS override (model restored to vanilla)."),
                        To_Wide ("Model VFS Cleared"), MB_OK or MB_ICONINFORMATION);
                  else
                     Ign := MessageBoxW
                       (G_Workshop,
                        To_Wide ("Built VFS override for " & Model_ID & ":"
                                 & ASCII.LF & "  Sub-meshes hidden:  " & Trim_Img (H_Cnt)
                                 & ASCII.LF & "  Textures repacked:  " & Trim_Img (T_Cnt)
                                 & ASCII.LF & "Output: " & Dst_Path),
                        To_Wide ("Model VFS Built"), MB_OK or MB_ICONINFORMATION);
                  end if;
               end;

            when ID_WS_EXTRACT_TEX =>
               declare
                  Cnt : Natural := 0;
                  H   : HINST;
                  pragma Unreferenced (H);
               begin
                  Extract_GMPK_Textures (Src_Path, Ext_Dir, Cnt);
                  Ensure_Directory (Cust_Dir);
                  Ign := MessageBoxW
                    (G_Workshop,
                     To_Wide ("Extracted " & Trim_Img (Cnt) & " G1T texture(s) to:"
                              & ASCII.LF & Ext_Dir
                              & ASCII.LF & ASCII.LF & "Edit or upscale any tex_NNN.dds (BC1/BC3/BC7/RGBA8 up to 4096x4096) "
                              & "and copy it into:" & ASCII.LF & Cust_Dir),
                     To_Wide ("G1T Extraction Complete"), MB_OK or MB_ICONINFORMATION);
                  if Cnt > 0 then
                     H := ShellExecuteW
                       (G_Workshop, To_Wide ("open"), To_Wide (Ext_Dir),
                        Null_Address, Null_Address, SW_SHOW);
                  end if;
               end;

            when ID_WS_OPEN_CUSTOM =>
               declare
                  H : HINST;
                  pragma Unreferenced (H);
               begin
                  Ensure_Directory (Cust_Dir);
                  H := ShellExecuteW
                    (G_Workshop, To_Wide ("open"), To_Wide (Cust_Dir),
                     Null_Address, Null_Address, SW_SHOW);
               end;

            when others =>
               null;
         end case;
      end;
   exception
      when others =>
         Ign := MessageBoxW
           (G_Workshop,
            To_Wide ("Workshop operation failed. Verify game directory and file permissions."),
            To_Wide ("Workshop Error"), MB_OK or MB_ICONWARNING);
   end Handle_Workshop_Command;

   function Workshop_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
     with Convention => Stdcall;

   function Workshop_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
   is
   begin
      case M is
         when WM_COMMAND =>
            Handle_Workshop_Command
              (Natural (WP and 16#FFFF#),
               Natural (Shift_Right (Unsigned_64 (WP), 16) and 16#FFFF#));
            return 0;
         when WM_CLOSE =>
            Close_Workshop;
            return 0;
         when others =>
            return DefWindowProcW (W, M, WP, LP);
      end case;
   end Workshop_WndProc;

   procedure Open_Workshop_Window is
      GDir  : constant String := Get_Edit_String (H_Game_Dir);
      Ign   : Integer_32;
      Ign_H : HWND;
      Ign_B : BOOL;
      pragma Unreferenced (Ign, Ign_H, Ign_B);
   begin
      if not Is_Valid_Game_Dir (GDir) then
         Ign := MessageBoxW
           (G_Main, To_Wide ("Select a valid game folder first."),
            To_Wide ("Mesh & Texture Workshop"), MB_OK or MB_ICONWARNING);
         return;
      end if;

      if G_Workshop /= Null_HWND then
         Ign_B := SetForegroundWindow (G_Workshop);
         return;
      end if;

      G_WS_Models := List_Character_GMPKs (GDir);
      if G_WS_Models.Is_Empty then
         Ign := MessageBoxW
           (G_Main, To_Wide ("No .gmpk character/ghost files found under binary\character\."),
            To_Wide ("Mesh & Texture Workshop"), MB_OK or MB_ICONWARNING);
         return;
      end if;

      G_Workshop := CreateWindowExW
        (0, To_Wide ("LunarGmpkWorkshopWnd"),
         To_Wide ("Character & Ghost Mesh / Texture Workshop (.gmpk)"),
         WS_CAPTION or WS_SYSMENU,
         180, 90, 680, 548,
         G_Main, 0, G_Inst, Null_Address);

      if G_Workshop = Null_HWND then
         return;
      end if;

      Add_Label (G_Workshop, "Model (.gmpk):", 14, 15, 92, 20);
      H_WS_ModelCombo := Make_Child
        (G_Workshop, "COMBOBOX", "", WS_TABSTOP or CBS_DROPDOWNLIST or WS_VSCROLL,
         0, 110, 12, 540, 260, ID_WS_MODEL_CMB);

      H_WS_InfoLabel := Make_Child (G_Workshop, "STATIC", "Loading...", 0, 0, 14, 42, 636, 20);
      Add_Label
        (G_Workshop,
         "Click sub-meshes below to HIDE them in-game (highlighted = hidden; click again to unhide):",
         14, 66, 636, 18);

      H_WS_SubmeshList := Make_Child
        (G_Workshop, "LISTBOX", "",
         WS_BORDER or WS_VSCROLL or WS_TABSTOP or LBS_MULTIPLESEL or LBS_NOINTEGRALHEIGHT,
         WS_EX_CLIENTEDGE, 14, 88, 636, 306, ID_WS_SUBMESH_LST);

      Ign_H := Add_Button (G_Workshop, "Clear All (Show All)",    14, 404, 150, 28, ID_WS_CLEAR_SEL);
      Ign_H := Add_Button (G_Workshop, "Save Mesh Rules",        174, 404, 150, 28, ID_WS_SAVE_RULES);
      Ign_H := Add_Button (G_Workshop, "Build Model VFS Override", 334, 404, 316, 28, ID_WS_BUILD_MODEL);

      Ign_H := Add_Button (G_Workshop, "Extract G1T Textures (.dds)",  14, 440, 210, 28, ID_WS_EXTRACT_TEX);
      Ign_H := Add_Button (G_Workshop, "Open Custom Textures Folder", 234, 440, 216, 28, ID_WS_OPEN_CUSTOM);
      Ign_H := Add_Button (G_Workshop, "Close",                       460, 440, 190, 28, ID_WS_CLOSE);

      Add_Label
        (G_Workshop,
         "Custom Textures: place tex_NNN.dds (BC1/BC3/BC7/RGBA8, up to 4096x4096) in custom_textures\<Model>\.",
         14, 478, 636, 20);

      for Rel of G_WS_Models loop
         Add_Combo_Item (H_WS_ModelCombo, Model_ID_From_Rel (Rel) & "  (" & Rel & ")");
      end loop;
      Set_Combo_Sel (H_WS_ModelCombo, 0);
      Workshop_Load_Selected_Model;

      Ign_B := EnableWindow (G_Main, 0);
      Ign_B := ShowWindow (G_Workshop, SW_SHOW);
      Ign_B := UpdateWindow (G_Workshop);
   end Open_Workshop_Window;

   --  =========================================================================
   --  Audio Swap Workshop Modal (#13: Preview, Dump & Swap BGM / Voices / SFX)
   --  =========================================================================

   procedure Stop_Audio_Preview is
      Ign_B : BOOL;
      pragma Unreferenced (Ign_B);
   begin
      Ign_B := PlaySoundW (Null_Address, 0, 0);
      Free_Bytes (G_Preview_WAV);
      if H_AWS_PlayStatus /= Null_HWND then
         Set_Text (H_AWS_PlayStatus, "Preview: Stopped");
      end if;
   end Stop_Audio_Preview;

   function Get_AWS_Cur_Track return Integer is
     (Integer (SendMessageW (H_AWS_TrackList, LB_GETCURSEL, 0, 0)));

   procedure AWS_Sync_Loop_Box is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      Idx  : constant Integer := Get_AWS_Cur_Track;
   begin
      if G_AWS_Tracks.Is_Empty or else Idx < 0
        or else Idx + 1 > Natural (G_AWS_Tracks.Length)
      then
         Set_Text (H_AWS_LoopEdit, "-1");
         return;
      end if;
      declare
         T  : constant Audio_Track_Desc := G_AWS_Tracks (Idx + 1);
         LP : constant Integer_32 :=
           Load_Custom_Loop (GDir & "\lunar_mods\audio_loops.ini", T.UID, T.Loop_Start);
         S  : constant String := Integer_32'Image (LP);
      begin
         if S'Length > 0 and then S (S'First) = ' ' then
            Set_Text (H_AWS_LoopEdit, S (S'First + 1 .. S'Last));
         else
            Set_Text (H_AWS_LoopEdit, S);
         end if;
      end;
   end AWS_Sync_Loop_Box;

   procedure AWS_Load_Selected_Bank is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      BIdx : constant Integer := Get_Combo_Sel (H_AWS_BankCombo);
      Ign  : constant LRESULT := SendMessageW (H_AWS_TrackList, LB_RESETCONTENT, 0, 0);
      pragma Unreferenced (Ign);
   begin
      Stop_Audio_Preview;
      G_AWS_Tracks.Clear;
      if BIdx < 0 or else BIdx > Audio_Bank_Kind'Pos (Audio_Bank_Kind'Last) then
         return;
      end if;

      declare
         Bank : constant Audio_Bank_Kind := Audio_Bank_Kind'Val (BIdx);
         Ext  : constant String := (if Bank_Is_Stream (Bank) then ".ogg" else ".wav");
      begin
         G_AWS_Tracks := List_Bank_Tracks (GDir, Bank);
         Set_Text
           (H_AWS_InfoLabel,
            "Bank: " & Bank_Stem (Bank)
            & " | Tracks: " & Trim_Img (Natural (G_AWS_Tracks.Length))
            & " | Format: " & Ext
            & " | Custom Folder: custom_audio\" & Bank_Stem (Bank) & "\");

         for T of G_AWS_Tracks loop
            declare
               Pad : constant String := Trim_Img (T.Index);
               Num : constant String :=
                 (if Pad'Length = 1 then "000" & Pad
                  elsif Pad'Length = 2 then "00" & Pad
                  elsif Pad'Length = 3 then "0" & Pad
                  else Pad);
               Dur_S : constant String :=
                 Trim_Img (T.Duration_Tenths / 10) & "."
                 & Trim_Img (T.Duration_Tenths mod 10) & "s";
               Loop_S : constant String :=
                 (if T.Loop_Start >= 0 then " | Loop" else "");
               Cust_S : constant String :=
                 (if T.Has_Custom then "  [CUSTOM]" else "");
               Line : constant String :=
                 "[" & Num & "]  0x" & Hex32_Str (T.UID)
                 & "  |  " & Dur_S
                 & "  |  " & Trim_Img (T.Sample_Rate) & " Hz "
                 & Trim_Img (T.Channels) & "ch"
                 & Loop_S & Cust_S;
            begin
               Add_List_Item (H_AWS_TrackList, Line);
            end;
         end loop;

         if not G_AWS_Tracks.Is_Empty then
            declare
               Ign2 : constant LRESULT := SendMessageW (H_AWS_TrackList, LB_SETCURSEL, 0, 0);
               pragma Unreferenced (Ign2);
            begin
               AWS_Sync_Loop_Box;
            end;
         end if;
      end;
   end AWS_Load_Selected_Bank;

   procedure AWS_Play_Selected_Preview is
      GDir   : constant String := Get_Edit_String (H_Game_Dir);
      BIdx   : constant Integer := Get_Combo_Sel (H_AWS_BankCombo);
      TIdx   : constant Integer := Get_AWS_Cur_Track;
      Is_Ogg : Boolean;
      Raw    : Byte_Array_Access := null;
      Ign_B  : BOOL;
      pragma Unreferenced (Ign_B);
   begin
      Stop_Audio_Preview;
      if BIdx < 0 or else BIdx > Audio_Bank_Kind'Pos (Audio_Bank_Kind'Last)
        or else TIdx < 0 or else TIdx + 1 > Natural (G_AWS_Tracks.Length)
      then
         return;
      end if;

      declare
         Bank : constant Audio_Bank_Kind := Audio_Bank_Kind'Val (BIdx);
         T    : constant Audio_Track_Desc := G_AWS_Tracks (TIdx + 1);
      begin
         Set_Text (H_AWS_PlayStatus, "Preview: Decoding 0x" & Hex32_Str (T.UID) & "...");
         Read_Track_Preview_Bytes (GDir, Bank, T.Index, Is_Ogg, Raw);
         if Raw = null then
            Set_Text (H_AWS_PlayStatus, "Preview: Unable to decode selected track.");
            return;
         end if;

         if not Is_Ogg then
            --  Already a complete in-memory PCM16 WAV buffer!
            G_Preview_WAV := Raw;
            Raw := null;
         else
            --  Decode up to 30 seconds of Ogg Vorbis into PCM16 WAV via built-in stb_vorbis shim
            declare
               Max_Frames : constant int := 48_000 * 30;
               Ch         : aliased int := 0;
               SR         : aliased int := 0;
               PCM_Cap    : constant Natural := Natural (Max_Frames) * 2 * 2;
               WAV_Buf    : Byte_Array_Access := new Byte_Array (0 .. 44 + PCM_Cap - 1);
               Got_Frames : int;
            begin
               Got_Frames := Lunar_Ogg_Decode_PCM16
                 (Raw (Raw'First)'Address, int (Raw'Length), Max_Frames,
                  Ch'Access, SR'Access, WAV_Buf (44)'Address);
               Free_Bytes (Raw);

               if Got_Frames > 0 and then Ch in 1 .. 2 and then SR in 8_000 .. 192_000 then
                  declare
                     PCM_Bytes : constant Unsigned_32 :=
                       Unsigned_32 (Got_Frames) * Unsigned_32 (Ch) * 2;
                     WHdr      : WAV_Header_Buffer;
                  begin
                     Build_WAV_PCM16_Header (Positive (Ch), Positive (SR), PCM_Bytes, WHdr);
                     WAV_Buf (0 .. 43) := WHdr;
                     G_Preview_WAV := WAV_Buf;
                  end;
               else
                  Free_Bytes (WAV_Buf);
                  Set_Text (H_AWS_PlayStatus, "Preview: Ogg Vorbis decode failed.");
                  return;
               end if;
            exception
               when others =>
                  Free_Bytes (Raw);
                  Set_Text (H_AWS_PlayStatus, "Preview: Ogg decode error.");
                  return;
            end;
         end if;

         if G_Preview_WAV /= null then
            Ign_B := PlaySoundW
              (G_Preview_WAV (G_Preview_WAV'First)'Address, 0,
               SND_MEMORY or SND_ASYNC or SND_NODEFAULT);
            Set_Text
              (H_AWS_PlayStatus,
               "Playing: [" & Trim_Img (T.Index) & "] 0x" & Hex32_Str (T.UID)
               & (if T.Has_Custom then " (Custom)" else " (Retail)")
               & (if Is_Ogg then " [up to 30s preview]" else ""));
         end if;
      end;
   end AWS_Play_Selected_Preview;

   procedure Close_Audio_Workshop is
      Ign_B : BOOL;
      pragma Unreferenced (Ign_B);
   begin
      Stop_Audio_Preview;
      if G_Audio_WS /= Null_HWND then
         Ign_B := EnableWindow (G_Main, 1);
         Ign_B := DestroyWindow (G_Audio_WS);
         G_Audio_WS := Null_HWND;
         H_AWS_PlayStatus := Null_HWND;
         Ign_B := SetForegroundWindow (G_Main);
      end if;
   end Close_Audio_Workshop;

   procedure Handle_Audio_Workshop_Command (Cmd_ID : Natural; Notify_Code : Natural) is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      BIdx : constant Integer := Get_Combo_Sel (H_AWS_BankCombo);
      Ign  : Integer_32;
      pragma Unreferenced (Ign);
   begin
      if Cmd_ID = ID_AWS_BANK_CMB then
         if Notify_Code = CBN_SELCHANGE then
            AWS_Load_Selected_Bank;
         end if;
         return;
      elsif Cmd_ID = ID_AWS_TRACK_LST then
         if Notify_Code = LBN_SELCHANGE then
            AWS_Sync_Loop_Box;
         elsif Notify_Code = LBN_DBLCLK then
            AWS_Play_Selected_Preview;
         end if;
         return;
      elsif Cmd_ID = ID_AWS_PLAY then
         AWS_Play_Selected_Preview;
         return;
      elsif Cmd_ID = ID_AWS_STOP then
         Stop_Audio_Preview;
         return;
      elsif Cmd_ID = ID_AWS_CLOSE then
         Close_Audio_Workshop;
         return;
      end if;

      if BIdx < 0 or else BIdx > Audio_Bank_Kind'Pos (Audio_Bank_Kind'Last) then
         return;
      end if;

      declare
         Bank     : constant Audio_Bank_Kind := Audio_Bank_Kind'Val (BIdx);
         Ext_Dir  : constant String := GDir & "\lunar_mods\extracted_audio\" & Bank_Stem (Bank);
         Cust_Dir : constant String := GDir & "\lunar_mods\custom_audio\" & Bank_Stem (Bank);
         Loops_P  : constant String := GDir & "\lunar_mods\audio_loops.ini";
         TIdx     : constant Integer := Get_AWS_Cur_Track;
      begin
         case Cmd_ID is
            when ID_AWS_SAVE_LOOP =>
               if TIdx >= 0 and then TIdx + 1 <= Natural (G_AWS_Tracks.Length) then
                  declare
                     T   : constant Audio_Track_Desc := G_AWS_Tracks (TIdx + 1);
                     Val : Integer_32 := -1;
                  begin
                     begin
                        Val := Integer_32'Value (Get_Edit_String (H_AWS_LoopEdit));
                     exception
                        when others =>
                           Val := -1;
                     end;
                     Save_Custom_Loop (Loops_P, T.UID, Val);
                     Ign := MessageBoxW
                       (G_Audio_WS,
                        To_Wide ("Saved loop start " & Integer_32'Image (Val)
                                 & " samples for 0x" & Hex32_Str (T.UID) & "."),
                        To_Wide ("Loop Point Saved"), MB_OK or MB_ICONINFORMATION);
                  end;
               end if;

            when ID_AWS_DUMP_ONE =>
               if TIdx >= 0 and then TIdx + 1 <= Natural (G_AWS_Tracks.Length) then
                  declare
                     T    : constant Audio_Track_Desc := G_AWS_Tracks (TIdx + 1);
                     OutP : Unbounded_String;
                     Ok   : Boolean;
                     H    : HINST;
                     pragma Unreferenced (H);
                  begin
                     Extract_Single_Track (GDir, Bank, T.Index, Ext_Dir, OutP, Ok);
                     Ensure_Directory (Cust_Dir);
                     if Ok then
                        Ign := MessageBoxW
                          (G_Audio_WS,
                           To_Wide ("Dumped track to:" & ASCII.LF & To_String (OutP)
                                    & ASCII.LF & ASCII.LF
                                    & "To swap this track, place your edited file (same filename) in:"
                                    & ASCII.LF & Cust_Dir),
                           To_Wide ("Track Extracted"), MB_OK or MB_ICONINFORMATION);
                        H := ShellExecuteW
                          (G_Audio_WS, To_Wide ("open"), To_Wide (Ext_Dir),
                           Null_Address, Null_Address, SW_SHOW);
                     end if;
                  end;
               end if;

            when ID_AWS_DUMP_ALL =>
               declare
                  Ans : constant Integer_32 :=
                    MessageBoxW
                      (G_Audio_WS,
                       To_Wide ("Extract ALL " & Trim_Img (Natural (G_AWS_Tracks.Length))
                                & " tracks from " & Bank_Stem (Bank) & " to:"
                                & ASCII.LF & Ext_Dir & "?"),
                       To_Wide ("Extract Whole Bank"), MB_YESNO or MB_ICONQUESTION);
                  Cnt : Natural := 0;
                  H   : HINST;
                  pragma Unreferenced (H);
               begin
                  if Ans = IDYES then
                     Extract_Whole_Bank (GDir, Bank, Ext_Dir, Cnt);
                     Ensure_Directory (Cust_Dir);
                     Ign := MessageBoxW
                       (G_Audio_WS,
                        To_Wide ("Extracted " & Trim_Img (Cnt) & " audio file(s) to:"
                                 & ASCII.LF & Ext_Dir),
                        To_Wide ("Bank Extraction Complete"), MB_OK or MB_ICONINFORMATION);
                     if Cnt > 0 then
                        H := ShellExecuteW
                          (G_Audio_WS, To_Wide ("open"), To_Wide (Ext_Dir),
                           Null_Address, Null_Address, SW_SHOW);
                     end if;
                  end if;
               end;

            when ID_AWS_OPEN_CUST =>
               declare
                  H : HINST;
                  pragma Unreferenced (H);
               begin
                  Ensure_Directory (Cust_Dir);
                  H := ShellExecuteW
                    (G_Audio_WS, To_Wide ("open"), To_Wide (Cust_Dir),
                     Null_Address, Null_Address, SW_SHOW);
               end;

            when ID_AWS_SYNC =>
               declare
                  Cfg       : constant Mod_Config := Read_Config_From_Controls;
                  AB, AT_C  : Natural;
               begin
                  Sync_All_Audio_Overrides (GDir, GDir & "\lunar_mods\vfs", Cfg, AB, AT_C);
                  AWS_Load_Selected_Bank;
                  Ign := MessageBoxW
                    (G_Audio_WS,
                     To_Wide ("Synced custom audio overrides to VFS:"
                              & ASCII.LF & "  Banks patched:  " & Trim_Img (AB)
                              & ASCII.LF & "  Tracks swapped: " & Trim_Img (AT_C)
                              & ASCII.LF & "(BGM/Voices use 0 MB Virtual-Append; SFX repacked as MS-ADPCM)"),
                     To_Wide ("Audio VFS Sync Complete"), MB_OK or MB_ICONINFORMATION);
               end;

            when others =>
               null;
         end case;
      end;
   exception
      when others =>
         Ign := MessageBoxW
           (G_Audio_WS,
            To_Wide ("Audio Workshop operation failed. Verify game directory and file permissions."),
            To_Wide ("Audio Workshop Error"), MB_OK or MB_ICONWARNING);
   end Handle_Audio_Workshop_Command;

   function Audio_Workshop_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
     with Convention => Stdcall;

   function Audio_Workshop_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
   is
   begin
      case M is
         when WM_COMMAND =>
            Handle_Audio_Workshop_Command
              (Natural (WP and 16#FFFF#),
               Natural (Shift_Right (Unsigned_64 (WP), 16) and 16#FFFF#));
            return 0;
         when WM_CLOSE =>
            Close_Audio_Workshop;
            return 0;
         when others =>
            return DefWindowProcW (W, M, WP, LP);
      end case;
   end Audio_Workshop_WndProc;

   procedure Open_Audio_Workshop_Window is
      GDir  : constant String := Get_Edit_String (H_Game_Dir);
      Ign   : Integer_32;
      Ign_H : HWND;
      Ign_B : BOOL;
      pragma Unreferenced (Ign, Ign_H, Ign_B);
   begin
      if not Is_Valid_Game_Dir (GDir) then
         Ign := MessageBoxW
           (G_Main, To_Wide ("Select a valid game folder first."),
            To_Wide ("Audio Swap Workshop"), MB_OK or MB_ICONWARNING);
         return;
      end if;

      if G_Audio_WS /= Null_HWND then
         Ign_B := SetForegroundWindow (G_Audio_WS);
         return;
      end if;

      G_Audio_WS := CreateWindowExW
        (0, To_Wide ("LunarAudioWorkshopWnd"),
         To_Wide ("Audio Swap Workshop - Preview, Dump & Replace (BGM / Voices / SFX)"),
         WS_CAPTION or WS_SYSMENU,
         160, 80, 710, 586,
         G_Main, 0, G_Inst, Null_Address);

      if G_Audio_WS = Null_HWND then
         return;
      end if;

      Add_Label (G_Audio_WS, "Sound Bank:", 14, 15, 84, 20);
      H_AWS_BankCombo := Make_Child
        (G_Audio_WS, "COMBOBOX", "", WS_TABSTOP or CBS_DROPDOWNLIST or WS_VSCROLL,
         0, 102, 12, 578, 220, ID_AWS_BANK_CMB);

      H_AWS_InfoLabel := Make_Child (G_Audio_WS, "STATIC", "Loading...", 0, 0, 14, 42, 666, 20);
      Add_Label
        (G_Audio_WS,
         "Select a track and click Play Preview (or double-click) to listen before dumping:",
         14, 65, 666, 18);

      H_AWS_TrackList := Make_Child
        (G_Audio_WS, "LISTBOX", "",
         WS_BORDER or WS_VSCROLL or WS_TABSTOP or LBS_NOTIFY or LBS_NOINTEGRALHEIGHT,
         WS_EX_CLIENTEDGE, 14, 86, 666, 300, ID_AWS_TRACK_LST);

      --  Preview & Loop Point Controls
      Ign_H := Add_Button (G_Audio_WS, "Play Preview", 14, 396, 124, 28, ID_AWS_PLAY);
      Ign_H := Add_Button (G_Audio_WS, "Stop",         146, 396, 78, 28, ID_AWS_STOP);
      Add_Label (G_Audio_WS, "Loop Start (smp):", 242, 401, 112, 18);
      H_AWS_LoopEdit := Add_Edit (G_Audio_WS, 358, 398, 108, 22, Numeric => False);
      Ign_H := Add_Button (G_Audio_WS, "Save Loop", 474, 396, 98, 28, ID_AWS_SAVE_LOOP);
      Ign_H := Add_Button (G_Audio_WS, "Sync Audio VFS", 578, 396, 102, 28, ID_AWS_SYNC);

      H_AWS_PlayStatus := Make_Child
        (G_Audio_WS, "STATIC", "Preview: Stopped", 0, 0, 14, 430, 666, 20);

      --  Dump & Folder Controls
      Ign_H := Add_Button (G_Audio_WS, "Dump Selected Track",        14, 456, 168, 28, ID_AWS_DUMP_ONE);
      Ign_H := Add_Button (G_Audio_WS, "Dump Whole Bank...",        190, 456, 152, 28, ID_AWS_DUMP_ALL);
      Ign_H := Add_Button (G_Audio_WS, "Open Custom Audio Folder",  350, 456, 198, 28, ID_AWS_OPEN_CUST);
      Ign_H := Add_Button (G_Audio_WS, "Close",                     556, 456, 124, 28, ID_AWS_CLOSE);

      Add_Label
        (G_Audio_WS,
         "Drop replacement .ogg (BGM/Voices) or 16-bit PCM .wav (SFX) using dumped filenames into custom_audio\<Bank>\.",
         14, 492, 666, 40);

      for B in Audio_Bank_Kind loop
         Add_Combo_Item (H_AWS_BankCombo, Bank_Display_Name (B));
      end loop;
      Set_Combo_Sel (H_AWS_BankCombo, 0);
      AWS_Load_Selected_Bank;

      Ign_B := EnableWindow (G_Main, 0);
      Ign_B := ShowWindow (G_Audio_WS, SW_SHOW);
      Ign_B := UpdateWindow (G_Audio_WS);
   end Open_Audio_Workshop_Window;

   --  =========================================================================
   --  LIVE WARP PANEL: Shared-Memory IPC Client, Room Catalog & Bookmarks
   --  =========================================================================

   function Trim_I32 (V : Integer_32) return String is
      S : constant String := Integer_32'Image (V);
   begin
      if S'Length > 0 and then S (S'First) = ' ' then
         return S (S'First + 1 .. S'Last);
      end if;
      return S;
   end Trim_I32;

   function Trim_U32 (V : Unsigned_32) return String is
      S : constant String := Unsigned_32'Image (V);
   begin
      if S'Length > 0 and then S (S'First) = ' ' then
         return S (S'First + 1 .. S'Last);
      end if;
      return S;
   end Trim_U32;

   function Parse_I32_Edit (W : HWND; Valid : out Boolean) return Integer_32 is
      Raw : constant String := Get_Edit_String (W);
      F   : Positive := Raw'First;
      L   : Natural  := Raw'Last;
   begin
      Valid := False;
      while F <= L and then Raw (F) = ' ' loop
         F := F + 1;
      end loop;
      while L >= F and then Raw (L) = ' ' loop
         L := L - 1;
      end loop;
      if F > L then
         return 0;
      end if;
      declare
         V : constant Integer := Integer'Value (Raw (F .. L));
      begin
         if V >= Integer (-Max_Coord_Abs_MM) and then V <= Integer (Max_Coord_Abs_MM) then
            Valid := True;
            return Integer_32 (V);
         end if;
         return 0;
      end;
   exception
      when others =>
         Valid := False;
         return 0;
   end Parse_I32_Edit;

   function Room_Display_Name (ID : Unsigned_32) return String is
      Idx : constant Natural := Find_Room_Index (ID);
   begin
      if Idx in Room_Catalog_Index then
         declare
            E : constant Room_Catalog_Entry := Get_Room_Entry (Idx);
         begin
            return E.Label (1 .. E.Len);
         end;
      else
         return "R" & Trim_U32 (ID);
      end if;
   end Room_Display_Name;

   procedure Sync_Warp_Room_Edit_From_Combo is
      Sel : constant Integer := Get_Combo_Sel (H_Cmb_Warp_Room);
   begin
      if Sel >= 0 and then Sel + 1 <= Natural (G_Warp_Filtered_IDs.Length) then
         Set_Text (H_Edt_Warp_RoomID, Trim_U32 (G_Warp_Filtered_IDs (Sel + 1)));
      end if;
   end Sync_Warp_Room_Edit_From_Combo;

   procedure Populate_Warp_Rooms_For_Area is
      Sel    : constant Integer := Get_Combo_Sel (H_Cmb_Warp_Area);
      Filter : constant Area_Filter_Kind :=
        (if Sel in 0 .. Area_Filter_Kind'Pos (Area_Filter_Kind'Last)
         then Area_Filter_Kind'Val (Sel)
         else Area_All_Playable);
      Ign    : constant LRESULT := SendMessageW (H_Cmb_Warp_Room, CB_RESETCONTENT, 0, 0);
      pragma Unreferenced (Ign);
   begin
      G_Warp_Filtered_IDs.Clear;
      for I in Room_Catalog_Index loop
         declare
            E : constant Room_Catalog_Entry := Get_Room_Entry (I);
         begin
            if Room_Matches_Filter (E.Area, Filter) then
               G_Warp_Filtered_IDs.Append (E.Room_ID);
               Add_Combo_Item (H_Cmb_Warp_Room, E.Label (1 .. E.Len));
            end if;
         end;
      end loop;
      if not G_Warp_Filtered_IDs.Is_Empty then
         Set_Combo_Sel (H_Cmb_Warp_Room, 0);
         Sync_Warp_Room_Edit_From_Combo;
      end if;
   end Populate_Warp_Rooms_For_Area;

   procedure Close_Warp_Bridge is
      Ign : BOOL;
      pragma Unreferenced (Ign);
   begin
      if G_Warp_Map_View /= Null_Address then
         Ign := UnmapViewOfFile (G_Warp_Map_View);
         G_Warp_Map_View := Null_Address;
      end if;
      if G_Warp_Map_Handle /= 0 then
         Ign := CloseHandle_GUI (G_Warp_Map_Handle);
         G_Warp_Map_Handle := 0;
      end if;
   end Close_Warp_Bridge;

   function Ensure_Warp_Bridge_Open return Boolean is
   begin
      if G_Warp_Map_View /= Null_Address then
         return True;
      end if;
      G_Warp_Map_Handle := OpenFileMappingW
        (FILE_MAP_ALL_ACCESS, 0, To_Wide ("Local\LunarWarpBridge_v1"));
      if G_Warp_Map_Handle = 0 then
         return False;
      end if;
      G_Warp_Map_View := MapViewOfFile
        (G_Warp_Map_Handle, FILE_MAP_ALL_ACCESS, 0, 0, 256);
      if G_Warp_Map_View = Null_Address then
         Close_Warp_Bridge;
         return False;
      end if;
      return True;
   end Ensure_Warp_Bridge_Open;

   procedure Set_Warp_Buttons_Enabled (Live : Boolean) is
      En   : constant BOOL := (if Live then 1 else 0);
      En_P : constant BOOL := (if Live and then Is_Valid_Room_ID (G_Warp_Prev_Room) then 1 else 0);
      Ign  : BOOL;
      pragma Unreferenced (Ign);
   begin
      Ign := EnableWindow (H_Btn_Warp_Room,    En);
      Ign := EnableWindow (H_Btn_Warp_Prev,    En_P);
      Ign := EnableWindow (H_Btn_Warp_Doors,   En);
      Ign := EnableWindow (H_Btn_Warp_CopyPos, En);
      Ign := EnableWindow (H_Btn_Warp_XYZ,     En);
      Ign := EnableWindow (H_Btn_Warp_SaveBM,  En);
      Ign := EnableWindow (H_Btn_Warp_GoBM,    En);
      Ign := EnableWindow (H_Btn_Warp_BMXYZ,   En);
   end Set_Warp_Buttons_Enabled;

   function Result_Code_Text (Code : Unsigned_32; Val : Unsigned_32) return String is
   begin
      if Code = Warp_Res_OK then
         return "OK (val=" & Trim_U32 (Val) & ")";
      elsif Code = Warp_Res_Busy then
         return "Busy (loading/transition)";
      elsif Code = Warp_Res_Same_Room then
         return "Already in that room";
      elsif Code = Warp_Res_Invalid_Room then
         return "Room rejected by engine";
      elsif Code = Warp_Res_Not_In_Game then
         return "Not in active gameplay";
      elsif Code = Warp_Res_Invalid_Pos then
         return "Coordinates out of bounds";
      else
         return "Idle";
      end if;
   end Result_Code_Text;

   procedure Poll_Warp_Bridge is
      Now_Ms : constant Unsigned_64 := GetTickCount64;
   begin
      if not Ensure_Warp_Bridge_Open then
         if G_Warp_Live_Now then
            G_Warp_Live_Now := False;
            Set_Warp_Buttons_Enabled (False);
         end if;
         Set_Text (H_Lbl_Warp_Conn, "Waiting for FATAL_FRAME_MOL.exe (deploy dinput8.dll and load a save)...");
         Set_Text (H_Lbl_Warp_Pos,  "Pos (mm): --  |  Prev Room: --");
         return;
      end if;

      declare
         Bridge : Warp_Bridge_Block
           with Address => G_Warp_Map_View, Import, Volatile;
         Magic  : constant Unsigned_32 := Bridge.Magic;
         Ver    : constant Unsigned_32 := Bridge.Version;
         InG    : constant Unsigned_32 := Bridge.In_Game;
         HB     : constant Unsigned_64 := Bridge.Heartbeat_Ms;
         Live   : constant Boolean := Is_Bridge_Live (Magic, Ver, InG, HB, Now_Ms);
      begin
         if not Live then
            G_Warp_Live_Now := False;
            G_Warp_Cur_Room := 0;
            G_Warp_Prev_Room := 0;
            Set_Warp_Buttons_Enabled (False);
            if Magic = Warp_Bridge_Magic and then Bridge.Hook_Ready /= 0 then
               Set_Text (H_Lbl_Warp_Conn, "Game running (Title / Menu) - load into gameplay to warp.");
            else
               Close_Warp_Bridge;
               Set_Text (H_Lbl_Warp_Conn, "Waiting for FATAL_FRAME_MOL.exe (load into gameplay)...");
            end if;
            Set_Text (H_Lbl_Warp_Pos, "Pos (mm): --  |  Prev Room: --");
            return;
         end if;

         G_Warp_Live_Now  := True;
         G_Warp_Cur_Room  := Bridge.Current_Room_ID;
         G_Warp_Prev_Room := Bridge.Previous_Room_ID;
         G_Warp_Cur_X     := Bridge.Pos_X_MM;
         G_Warp_Cur_Y     := Bridge.Pos_Y_MM;
         G_Warp_Cur_Z     := Bridge.Pos_Z_MM;
         Set_Warp_Buttons_Enabled (True);

         declare
            Busy_Str : constant String :=
              (if Bridge.Transition_Busy /= 0 then " [LOADING]" else "");
            Prev_Str : constant String :=
              (if Is_Valid_Room_ID (G_Warp_Prev_Room)
               then "R" & Trim_U32 (G_Warp_Prev_Room) else "--");
         begin
            Set_Text
              (H_Lbl_Warp_Conn,
               "LIVE: " & Room_Display_Name (G_Warp_Cur_Room)
               & "  |  Doors: " & Trim_U32 (Bridge.Door_Count) & Busy_Str);
            Set_Text
              (H_Lbl_Warp_Pos,
               "Pos (mm): X=" & Trim_I32 (G_Warp_Cur_X)
               & ", Y=" & Trim_I32 (G_Warp_Cur_Y)
               & ", Z=" & Trim_I32 (G_Warp_Cur_Z)
               & "  |  Prev: " & Prev_Str);
         end;

         declare
            Ack : constant Unsigned_32 := Bridge.Ack_Seq;
         begin
            if Ack /= G_Warp_Last_Ack then
               G_Warp_Last_Ack := Ack;
               Set_Text
                 (H_Lbl_Warp_Result,
                  "Last: " & Result_Code_Text
                    (Bridge.Last_Result_Code, Bridge.Last_Result_Value));
            end if;
         end;
      end;
   exception
      when others =>
         Close_Warp_Bridge;
         G_Warp_Live_Now := False;
         Set_Warp_Buttons_Enabled (False);
   end Poll_Warp_Bridge;

   procedure Send_Warp_Command
     (Cmd_Type  : Unsigned_32;
      Room_ID   : Unsigned_32 := 0;
      X_MM      : Integer_32 := 0;
      Y_MM      : Integer_32 := 0;
      Z_MM      : Integer_32 := 0;
      Status_Lb : String := "Sending...")
   is
   begin
      if not G_Warp_Live_Now or else G_Warp_Map_View = Null_Address then
         Set_Text (H_Lbl_Warp_Result, "Last: Not connected");
         return;
      end if;
      declare
         Bridge   : Warp_Bridge_Block
           with Address => G_Warp_Map_View, Import, Volatile;
         Next_Seq : constant Unsigned_32 := Bridge.Cmd_Seq + 1;
      begin
         Bridge.Cmd_Type       := Cmd_Type;
         Bridge.Target_Room_ID := Room_ID;
         Bridge.Target_X_MM    := X_MM;
         Bridge.Target_Y_MM    := Y_MM;
         Bridge.Target_Z_MM    := Z_MM;
         Bridge.Cmd_Seq        := Next_Seq;
         Set_Text (H_Lbl_Warp_Result, Status_Lb);
      end;
   end Send_Warp_Command;

   procedure Refresh_Bookmarks_UI is
      Ign : constant LRESULT := SendMessageW (H_Lst_Warp_Bookmarks, LB_RESETCONTENT, 0, 0);
      pragma Unreferenced (Ign);
   begin
      for B of G_Warp_Bookmarks loop
         Add_List_Item
           (H_Lst_Warp_Bookmarks,
            To_String (B.Label) & "  ("
            & Trim_I32 (B.X_MM) & ", " & Trim_I32 (B.Y_MM) & ", " & Trim_I32 (B.Z_MM) & ")");
      end loop;
   end Refresh_Bookmarks_UI;

   procedure Save_Warp_Bookmarks is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      Path : constant String := GDir & "\lunar_mods\warp_bookmarks.txt";
      Acc  : Unbounded_String := Null_Unbounded_String;
   begin
      if not Is_Valid_Game_Dir (GDir) then
         return;
      end if;
      Ensure_Directory (GDir & "\lunar_mods");
      for B of G_Warp_Bookmarks loop
         Append (Acc,
                 Trim_U32 (B.Room_ID) & "|"
                 & Trim_I32 (B.X_MM) & "|"
                 & Trim_I32 (B.Y_MM) & "|"
                 & Trim_I32 (B.Z_MM) & "|"
                 & To_String (B.Label) & ASCII.LF);
      end loop;
      declare
         Text : constant String := To_String (Acc);
         Buf  : Byte_Array (0 .. (if Text'Length > 0 then Text'Length - 1 else 0)) := [others => 0];
      begin
         if Text'Length = 0 then
            Delete_If_Exists (Path);
         else
            for I in 0 .. Text'Length - 1 loop
               Buf (I) := Unsigned_8 (Character'Pos (Text (Text'First + I)));
            end loop;
            Write_All_Bytes (Path, Buf);
         end if;
      end;
   exception
      when others =>
         null;
   end Save_Warp_Bookmarks;

   procedure Load_Warp_Bookmarks is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      Path : constant String := GDir & "\lunar_mods\warp_bookmarks.txt";
      Raw  : Byte_Array_Access := null;
   begin
      G_Warp_Bookmarks.Clear;
      if Is_Valid_Game_Dir (GDir) and then Ada.Directories.Exists (Path) then
         Raw := Read_All_Bytes (Path);
      end if;
      if Raw /= null and then Raw'Length > 0 then
         declare
            S   : String (1 .. Raw'Length);
            Pos : Positive := 1;
         begin
            for I in 0 .. Raw'Length - 1 loop
               S (I + 1) := Character'Val (Raw (I));
            end loop;
            while Pos <= S'Last loop
               declare
                  Eol : Natural := Pos;
               begin
                  while Eol <= S'Last and then S (Eol) /= ASCII.LF and then S (Eol) /= ASCII.CR loop
                     Eol := Eol + 1;
                  end loop;
                  if Eol > Pos then
                     declare
                        Line : constant String := S (Pos .. Eol - 1);
                        P1, P2, P3, P4 : Natural := 0;
                     begin
                        for K in Line'Range loop
                           if Line (K) = '|' then
                              if P1 = 0 then P1 := K;
                              elsif P2 = 0 then P2 := K;
                              elsif P3 = 0 then P3 := K;
                              elsif P4 = 0 then P4 := K; exit;
                              end if;
                           end if;
                        end loop;
                        if P1 > Line'First and then P2 > P1 + 1 and then P3 > P2 + 1 and then P4 > P3 + 1 then
                           declare
                              RID : constant Unsigned_32 := Unsigned_32'Value (Line (Line'First .. P1 - 1));
                              BX  : constant Integer_32  := Integer_32'Value (Line (P1 + 1 .. P2 - 1));
                              BY  : constant Integer_32  := Integer_32'Value (Line (P2 + 1 .. P3 - 1));
                              BZ  : constant Integer_32  := Integer_32'Value (Line (P3 + 1 .. P4 - 1));
                              Lbl : constant String :=
                                (if P4 < Line'Last then Line (P4 + 1 .. Line'Last)
                                 else Room_Display_Name (RID));
                           begin
                              if Is_Valid_Room_ID (RID) and then Is_Valid_Position_MM (BX, BY, BZ) then
                                 G_Warp_Bookmarks.Append
                                   (Warp_Bookmark'
                                      (Room_ID => RID,
                                       X_MM    => BX,
                                       Y_MM    => BY,
                                       Z_MM    => BZ,
                                       Label   => To_Unbounded_String (Lbl)));
                              end if;
                           exception
                              when others => null;
                           end;
                        end if;
                     end;
                  end if;
                  Pos := Eol + 1;
                  while Pos <= S'Last and then (S (Pos) = ASCII.LF or else S (Pos) = ASCII.CR) loop
                     Pos := Pos + 1;
                  end loop;
               end;
            end loop;
         end;
         Free_Bytes (Raw);
      end if;
      Refresh_Bookmarks_UI;
   exception
      when others =>
         Free_Bytes (Raw);
         Refresh_Bookmarks_UI;
   end Load_Warp_Bookmarks;

   procedure Handle_Command (Cmd_ID : Natural; Notify_Code : Natural := 0) is
      GDir : constant String := Get_Edit_String (H_Game_Dir);
      Ini  : constant String := GDir & "\lunar_mods.ini";
      VFS  : constant String := GDir & "\lunar_mods\vfs";
      Cust : constant String := GDir & "\lunar_mods\custom_glyphs";
      Ign  : Integer_32;
      pragma Unreferenced (Ign);
   begin
      case Cmd_ID is
         when ID_BTN_AUTO_DETECT =>
            declare
               Found : constant String := Auto_Detect_Game_Dir;
            begin
               if Found'Length > 0 then
                  Set_Text (H_Game_Dir, Found);
                  Populate_Controls_From_Config (Load_Config (Found & "\lunar_mods.ini"));
                  Refresh_Backup_List;
                  Load_Warp_Bookmarks;
                  Update_Status_Banner;
                  Ign := MessageBoxW
                    (G_Main,
                     To_Wide ("Detected game installation:" & ASCII.LF & Found),
                     To_Wide ("Auto-Detect Complete"),
                     MB_OK or MB_ICONINFORMATION);
               else
                  Update_Status_Banner;
                  Ign := MessageBoxW
                    (G_Main,
                     To_Wide ("Could not auto-detect FATAL_FRAME_MOL.exe in Steam libraries or mounted drives."
                              & ASCII.LF & "Please enter your game install folder manually."),
                     To_Wide ("Auto-Detect"),
                     MB_OK or MB_ICONWARNING);
               end if;
            end;

         when ID_BTN_WORKSHOP =>
            Open_Workshop_Window;

         when ID_BTN_AUDIO_WS =>
            Open_Audio_Workshop_Window;

         when ID_BTN_APPLY_PRESET =>
            declare
               Idx : constant Integer := Get_Combo_Sel (H_Preset_Combo);
            begin
               if Idx in 0 .. 2 then
                  declare
                     Prev_Cfg   : constant Mod_Config := Read_Config_From_Controls;
                     Preset_Cfg : Mod_Config := Make_Preset (Preset_Kind'Val (Idx));
                     XC, IC, PC, HC, MC, SC, TC, AB, AT_C : Natural;
                  begin
                     --  Preserve log/telemetry directory and dev settings across preset switches
                     Preset_Cfg.Telemetry_Dir       := Prev_Cfg.Telemetry_Dir;
                     Preset_Cfg.Enable_Telemetry    := Prev_Cfg.Enable_Telemetry;
                     Preset_Cfg.Telemetry_Sample_Ms := Prev_Cfg.Telemetry_Sample_Ms;
                     Preset_Cfg.Enable_Dev_Hotkeys  := Prev_Cfg.Enable_Dev_Hotkeys;
                     Preset_Cfg.Log_Shadow_Allocs   := Prev_Cfg.Log_Shadow_Allocs;
                     Populate_Controls_From_Config (Preset_Cfg);
                     if Is_Valid_Game_Dir (GDir) then
                        Save_Config (Ini, Preset_Cfg);
                        Sync_All_VFS_Packs
                          (GDir, VFS, Cust, Preset_Cfg, XC, IC, PC, HC, MC, SC, TC, AB, AT_C);
                     end if;
                     Update_Status_Banner;
                  end;
               end if;
            end;

         when ID_BTN_BACKUP_CREATE =>
            if not Is_Valid_Game_Dir (GDir) then
               Ign := MessageBoxW
                 (G_Main, To_Wide ("Select a valid game folder first."),
                  To_Wide ("Backup"), MB_OK or MB_ICONWARNING);
            else
               declare
                  B_Name : Unbounded_String;
                  Copied : Natural;
               begin
                  Save_Config (Ini, Read_Config_From_Controls);
                  Create_Backup (GDir, "manual", B_Name, Copied);
                  Refresh_Backup_List;
                  Ign := MessageBoxW
                    (G_Main,
                     To_Wide ("Created backup: " & To_String (B_Name)
                              & ASCII.LF & "Files backed up: " & Trim_Img (Copied)
                              & " (config, touched retail assets, and SAVEDATA)"),
                     To_Wide ("Backup Created"), MB_OK or MB_ICONINFORMATION);
               end;
            end if;

         when ID_BTN_BACKUP_REST =>
            declare
               Idx : constant Integer := Get_Combo_Sel (H_Cmb_Backups);
            begin
               if G_Backup_Names.Is_Empty or else Idx < 0
                 or else Idx + 1 > Natural (G_Backup_Names.Length)
               then
                  Ign := MessageBoxW
                    (G_Main, To_Wide ("No backup selected."),
                     To_Wide ("Restore Backup"), MB_OK or MB_ICONWARNING);
               else
                  declare
                     Name       : constant String := G_Backup_Names (Idx + 1);
                     Ans        : constant Integer_32 :=
                       MessageBoxW
                         (G_Main,
                          To_Wide ("Also restore SAVEDATA from '" & Name & "'?"
                                   & ASCII.LF & "Yes = Restore Config + SAVEDATA"
                                   & ASCII.LF & "No  = Restore Mod Config Only"
                                   & ASCII.LF & "(A safety 'pre_restore' backup will be created first.)"),
                          To_Wide ("Restore Backup"),
                          MB_YESNO or MB_ICONQUESTION);
                     Rest_Saves : constant Boolean := (Ans = IDYES);
                     Restored   : Natural;
                     Cfg        : Mod_Config;
                     XC, IC, PC, HC, MC, SC, TC, AB, AT_C : Natural;
                  begin
                     Restore_Backup (GDir, Name, Rest_Saves, Restored);
                     Cfg := Load_Config (Ini);
                     Populate_Controls_From_Config (Cfg);
                     Sync_All_VFS_Packs
                       (GDir, VFS, Cust, Cfg, XC, IC, PC, HC, MC, SC, TC, AB, AT_C);
                     Refresh_Backup_List;
                     Update_Status_Banner;
                     Ign := MessageBoxW
                       (G_Main,
                        To_Wide ("Restored " & Trim_Img (Restored) & " file(s) from " & Name & "."),
                        To_Wide ("Restore Complete"), MB_OK or MB_ICONINFORMATION);
                  end;
               end if;
            end;

         when ID_BTN_BACKUP_DEL =>
            declare
               Idx : constant Integer := Get_Combo_Sel (H_Cmb_Backups);
            begin
               if not G_Backup_Names.Is_Empty and then Idx >= 0
                 and then Idx + 1 <= Natural (G_Backup_Names.Length)
               then
                  declare
                     Name : constant String := G_Backup_Names (Idx + 1);
                  begin
                     if Delete_Backup (GDir, Name) then
                        Refresh_Backup_List;
                     end if;
                  end;
               end if;
            end;

         when ID_BTN_SAVE_BUILD =>
            declare
               Cfg : constant Mod_Config := Read_Config_From_Controls;
               XC, IC, PC, HC, MC, SC, TC, AB, AT_C : Natural;
            begin
               Save_Config (Ini, Cfg);
               Sync_All_VFS_Packs
                 (GDir, VFS, Cust, Cfg, XC, IC, PC, HC, MC, SC, TC, AB, AT_C);
               Update_Status_Banner;
               Ign := MessageBoxW
                 (G_Main,
                  To_Wide ("Saved lunar_mods.ini and synced VFS packs:"
                           & ASCII.LF & "  Lighting/Bloom XMLs: " & Trim_Img (XC)
                           & ASCII.LF & "  Intro Skip Layouts:  " & Trim_Img (IC)
                           & ASCII.LF & "  Horror HUD Layouts:  " & Trim_Img (HC)
                           & ASCII.LF & "  Button Prompt Slots: " & Trim_Img (PC)
                           & ASCII.LF & "  Character GMPK Mods: " & Trim_Img (MC)
                           & " (" & Trim_Img (SC) & " sub-meshes hidden, "
                           & Trim_Img (TC) & " textures repacked)"
                           & ASCII.LF & "  Custom Audio Swaps:  " & Trim_Img (AT_C)
                           & " track(s) across " & Trim_Img (AB) & " bank(s)"),
                  To_Wide ("Lunar Mod Manager"),
                  MB_OK or MB_ICONINFORMATION);
            end;

         when ID_BTN_DEPLOY_DLL =>
            declare
               Src_DLL    : constant String := Find_Bundled_DLL;
               Dst_DLL    : constant String := GDir & "\dinput8.dll";
               Cfg        : constant Mod_Config := Read_Config_From_Controls;
               XC, IC, PC, HC, MC, SC, TC, AB, AT_C : Natural;
               B_Name     : Unbounded_String;
               B_Cnt      : Natural;
            begin
               if Src_DLL'Length = 0 then
                  Ign := MessageBoxW
                    (G_Main,
                     To_Wide ("Could not find dinput8.dll next to lunar_manager.exe or in bin\."),
                     To_Wide ("Deploy Error"), MB_OK or MB_ICONWARNING);
               elsif Copy_File_Overwrite (Src_DLL, Dst_DLL) then
                  Save_Config (Ini, Cfg);
                  Sync_All_VFS_Packs
                    (GDir, VFS, Cust, Cfg, XC, IC, PC, HC, MC, SC, TC, AB, AT_C);
                  Create_Backup (GDir, "deploy", B_Name, B_Cnt);
                  Refresh_Backup_List;
                  Update_Status_Banner;
                  Ign := MessageBoxW
                    (G_Main,
                     To_Wide ("Deployed dinput8.dll + lunar_mods.ini cleanly."
                              & ASCII.LF & "Created automatic backup: " & To_String (B_Name)
                              & " (" & Trim_Img (B_Cnt) & " files)"),
                     To_Wide ("Deploy Complete"), MB_OK or MB_ICONINFORMATION);
               else
                  Ign := MessageBoxW
                    (G_Main,
                     To_Wide ("Failed to copy dinput8.dll (check folder permissions or close running game)."),
                     To_Wide ("Deploy Error"), MB_OK or MB_ICONWARNING);
               end if;
            end;

         when ID_BTN_REMOVE_DLL =>
            Delete_If_Exists (GDir & "\dinput8.dll");
            Update_Status_Banner;
            Ign := MessageBoxW
              (G_Main,
               To_Wide ("Removed dinput8.dll. The retail game installation is now 100% vanilla."),
               To_Wide ("Mod Uninstalled"), MB_OK or MB_ICONINFORMATION);

         when ID_BTN_EXTRACT_DDS =>
            declare
               Src_K : constant String := GDir & "\binary\layout\btn_texture\btn_tex.kslt";
               Out_D : constant String := GDir & "\lunar_mods\extracted_btn_dds";
               Cnt   : Natural;
            begin
               Extract_KSLT_To_DDS (Src_K, Out_D, Cnt);
               Ign := MessageBoxW
                 (G_Main,
                  To_Wide ("Extracted " & Trim_Img (Cnt) & " DXT5 .dds button glyphs to:"
                           & ASCII.LF & Out_D
                           & ASCII.LF & "Place edited .dds files into lunar_mods\custom_glyphs\ to use Custom DDS mode."),
                  To_Wide ("KSLT Extraction Complete"), MB_OK or MB_ICONINFORMATION);
            end;

         when ID_BTN_BROWSE_LOGS =>
            declare
               Picked : constant String :=
                 Browse_For_Folder (G_Main, "Select Log and Telemetry Output Folder");
            begin
               if Picked'Length > 0 then
                  Set_Text (H_Edt_TelDir, Picked);
               end if;
            end;

         when ID_BTN_OPEN_LOGS =>
            declare
               Raw_C  : constant String := Get_Edit_String (H_Edt_TelDir);
               F_I    : Positive := Raw_C'First;
               L_I    : Natural  := Raw_C'Last;
               H      : HINST;
               pragma Unreferenced (H);
            begin
               while F_I <= L_I and then (Raw_C (F_I) = '"' or else Raw_C (F_I) = ''' or else Raw_C (F_I) = ' ') loop
                  F_I := F_I + 1;
               end loop;
               while L_I >= F_I and then (Raw_C (L_I) = '"' or else Raw_C (L_I) = ''' or else Raw_C (L_I) = ' ') loop
                  L_I := L_I - 1;
               end loop;
               declare
                  Custom : constant String := (if F_I <= L_I then Raw_C (F_I .. L_I) else "");
                  Target : constant String :=
                    (if Custom'Length > 0 then Custom else GDir & "\lunar_mods\logs");
               begin
                  if Target'Length > 0 then
                     Ensure_Directory (Target);
                     H := ShellExecuteW
                       (G_Main, To_Wide ("open"), To_Wide (Target),
                        Null_Address, Null_Address, SW_SHOW);
                  end if;
               end;
            end;

         when ID_BTN_LAUNCH_GAME =>
            declare
               use type Ada.Directories.File_Size;
               Cfg        : constant Mod_Config := Read_Config_From_Controls;
               Src_DLL    : constant String := Find_Bundled_DLL;
               Dst_DLL    : constant String := GDir & "\dinput8.dll";
               XC, IC, PC, HC, MC, SC, TC, AB, AT_C : Natural;
               H          : HINST;
               Ign_C      : Boolean;
               pragma Unreferenced (H, Ign_C);
            begin
               if Is_Valid_Game_Dir (GDir) then
                  if Ada.Directories.Exists (Dst_DLL)
                    and then Src_DLL'Length > 0
                    and then Ada.Directories.Size (Src_DLL) /= Ada.Directories.Size (Dst_DLL)
                  then
                     Ign_C := Copy_File_Overwrite (Src_DLL, Dst_DLL);
                  end if;
                  Save_Config (Ini, Cfg);
                  Sync_All_VFS_Packs
                    (GDir, VFS, Cust, Cfg, XC, IC, PC, HC, MC, SC, TC, AB, AT_C);
                  Update_Status_Banner;
               end if;
               H := ShellExecuteW
                 (G_Main, To_Wide ("open"),
                  To_Wide (GDir & "\FATAL_FRAME_MOL.exe"),
                  Null_Address, Null_Address, SW_SHOW);
            end;

         when ID_WARP_AREA_CMB =>
            if Notify_Code = CBN_SELCHANGE then
               Populate_Warp_Rooms_For_Area;
            end if;

         when ID_WARP_ROOM_CMB =>
            if Notify_Code = CBN_SELCHANGE then
               Sync_Warp_Room_Edit_From_Combo;
            end if;

         when ID_BTN_WARP_ROOM =>
            declare
               Valid_R : Boolean;
               RID_I   : constant Integer_32 := Parse_I32_Edit (H_Edt_Warp_RoomID, Valid_R);
            begin
               if Valid_R and then RID_I >= 1 and then RID_I <= Integer_32 (Max_Room_ID) then
                  Send_Warp_Command
                    (Cmd_Type  => Warp_Cmd_Room,
                     Room_ID   => Unsigned_32 (RID_I),
                     Status_Lb => "Warping to R" & Trim_I32 (RID_I) & "...");
               else
                  Set_Text (H_Lbl_Warp_Result, "Last: Enter Room ID 1-9999");
               end if;
            end;

         when ID_BTN_WARP_PREV =>
            if Is_Valid_Room_ID (G_Warp_Prev_Room) then
               Send_Warp_Command
                 (Cmd_Type  => Warp_Cmd_Room,
                  Room_ID   => G_Warp_Prev_Room,
                  Status_Lb => "Returning to R" & Trim_U32 (G_Warp_Prev_Room) & "...");
            end if;

         when ID_BTN_WARP_DOORS =>
            Send_Warp_Command
              (Cmd_Type  => Warp_Cmd_Unlock_Doors,
               Status_Lb => "Unlocking room doors...");

         when ID_BTN_WARP_COPY_POS =>
            if G_Warp_Live_Now then
               Set_Text (H_Edt_Warp_X, Trim_I32 (G_Warp_Cur_X));
               Set_Text (H_Edt_Warp_Y, Trim_I32 (G_Warp_Cur_Y));
               Set_Text (H_Edt_Warp_Z, Trim_I32 (G_Warp_Cur_Z));
               Set_Text (H_Lbl_Warp_Result, "Copied live coordinates");
            end if;

         when ID_BTN_WARP_XYZ =>
            declare
               VX, VY, VZ : Boolean;
               X : constant Integer_32 := Parse_I32_Edit (H_Edt_Warp_X, VX);
               Y : constant Integer_32 := Parse_I32_Edit (H_Edt_Warp_Y, VY);
               Z : constant Integer_32 := Parse_I32_Edit (H_Edt_Warp_Z, VZ);
            begin
               if VX and then VY and then VZ then
                  Send_Warp_Command
                    (Cmd_Type  => Warp_Cmd_Set_Pos,
                     X_MM      => X,
                     Y_MM      => Y,
                     Z_MM      => Z,
                     Status_Lb => "Teleporting XYZ...");
               else
                  Set_Text (H_Lbl_Warp_Result, "Last: Invalid X/Y/Z mm");
               end if;
            end;

         when ID_BTN_WARP_SAVE_BM =>
            if G_Warp_Live_Now and then Is_Valid_Room_ID (G_Warp_Cur_Room) then
               G_Warp_Bookmarks.Append
                 (Warp_Bookmark'
                    (Room_ID => G_Warp_Cur_Room,
                     X_MM    => G_Warp_Cur_X,
                     Y_MM    => G_Warp_Cur_Y,
                     Z_MM    => G_Warp_Cur_Z,
                     Label   => To_Unbounded_String (Room_Display_Name (G_Warp_Cur_Room))));
               Save_Warp_Bookmarks;
               Refresh_Bookmarks_UI;
               Set_Text (H_Lbl_Warp_Result, "Saved bookmark R" & Trim_U32 (G_Warp_Cur_Room));
            end if;

         when ID_WARP_BM_LST =>
            if Notify_Code = LBN_DBLCLK then
               declare
                  Idx : constant Integer :=
                    Integer (SendMessageW (H_Lst_Warp_Bookmarks, LB_GETCURSEL, 0, 0));
               begin
                  if Idx >= 0 and then Idx + 1 <= Natural (G_Warp_Bookmarks.Length) then
                     declare
                        B : constant Warp_Bookmark := G_Warp_Bookmarks (Idx + 1);
                     begin
                        Set_Text (H_Edt_Warp_RoomID, Trim_U32 (B.Room_ID));
                        Set_Text (H_Edt_Warp_X, Trim_I32 (B.X_MM));
                        Set_Text (H_Edt_Warp_Y, Trim_I32 (B.Y_MM));
                        Set_Text (H_Edt_Warp_Z, Trim_I32 (B.Z_MM));
                        if G_Warp_Live_Now then
                           if B.Room_ID = G_Warp_Cur_Room then
                              Send_Warp_Command
                                (Cmd_Type  => Warp_Cmd_Set_Pos,
                                 X_MM      => B.X_MM,
                                 Y_MM      => B.Y_MM,
                                 Z_MM      => B.Z_MM,
                                 Status_Lb => "Teleporting to bookmark...");
                           else
                              Send_Warp_Command
                                (Cmd_Type  => Warp_Cmd_Room,
                                 Room_ID   => B.Room_ID,
                                 Status_Lb => "Warping to R" & Trim_U32 (B.Room_ID) & "...");
                           end if;
                        end if;
                     end;
                  end if;
               end;
            end if;

         when ID_BTN_WARP_GO_BM =>
            declare
               Idx : constant Integer :=
                 Integer (SendMessageW (H_Lst_Warp_Bookmarks, LB_GETCURSEL, 0, 0));
            begin
               if Idx >= 0 and then Idx + 1 <= Natural (G_Warp_Bookmarks.Length) then
                  declare
                     B : constant Warp_Bookmark := G_Warp_Bookmarks (Idx + 1);
                  begin
                     Set_Text (H_Edt_Warp_RoomID, Trim_U32 (B.Room_ID));
                     Set_Text (H_Edt_Warp_X, Trim_I32 (B.X_MM));
                     Set_Text (H_Edt_Warp_Y, Trim_I32 (B.Y_MM));
                     Set_Text (H_Edt_Warp_Z, Trim_I32 (B.Z_MM));
                     if B.Room_ID = G_Warp_Cur_Room then
                        Send_Warp_Command
                          (Cmd_Type  => Warp_Cmd_Set_Pos,
                           X_MM      => B.X_MM,
                           Y_MM      => B.Y_MM,
                           Z_MM      => B.Z_MM,
                           Status_Lb => "Teleporting to bookmark...");
                     else
                        Send_Warp_Command
                          (Cmd_Type  => Warp_Cmd_Room,
                           Room_ID   => B.Room_ID,
                           Status_Lb => "Warping to R" & Trim_U32 (B.Room_ID) & "...");
                     end if;
                  end;
               end if;
            end;

         when ID_BTN_WARP_BM_XYZ =>
            declare
               Idx : constant Integer :=
                 Integer (SendMessageW (H_Lst_Warp_Bookmarks, LB_GETCURSEL, 0, 0));
            begin
               if Idx >= 0 and then Idx + 1 <= Natural (G_Warp_Bookmarks.Length) then
                  declare
                     B : constant Warp_Bookmark := G_Warp_Bookmarks (Idx + 1);
                  begin
                     Set_Text (H_Edt_Warp_X, Trim_I32 (B.X_MM));
                     Set_Text (H_Edt_Warp_Y, Trim_I32 (B.Y_MM));
                     Set_Text (H_Edt_Warp_Z, Trim_I32 (B.Z_MM));
                     Send_Warp_Command
                       (Cmd_Type  => Warp_Cmd_Set_Pos,
                        X_MM      => B.X_MM,
                        Y_MM      => B.Y_MM,
                        Z_MM      => B.Z_MM,
                        Status_Lb => "Teleporting BM XYZ...");
                  end;
               end if;
            end;

         when ID_BTN_WARP_DEL_BM =>
            declare
               Idx : constant Integer :=
                 Integer (SendMessageW (H_Lst_Warp_Bookmarks, LB_GETCURSEL, 0, 0));
            begin
               if Idx >= 0 and then Idx + 1 <= Natural (G_Warp_Bookmarks.Length) then
                  G_Warp_Bookmarks.Delete (Idx + 1);
                  Save_Warp_Bookmarks;
                  Refresh_Bookmarks_UI;
                  Set_Text (H_Lbl_Warp_Result, "Deleted bookmark");
               end if;
            end;

         when others =>
            null;
      end case;
   exception
      when others =>
         Ign := MessageBoxW
           (G_Main,
            To_Wide ("Operation failed. Verify the Game Directory path and write permissions."),
            To_Wide ("Error"), MB_OK or MB_ICONWARNING);
   end Handle_Command;

   function TabPage_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
     with Convention => Stdcall;

   function TabPage_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
   is
   begin
      if M = WM_COMMAND then
         Handle_Command
           (Natural (WP and 16#FFFF#),
            Natural (Shift_Right (Unsigned_64 (WP), 16) and 16#FFFF#));
         return 0;
      end if;
      return DefWindowProcW (W, M, WP, LP);
   end TabPage_WndProc;

   function Main_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
     with Convention => Stdcall;

   function Main_WndProc
     (W : HWND; M : UINT; WP : WPARAM; LP : LPARAM) return LRESULT
   is
      Ign_B : BOOL;
      pragma Unreferenced (Ign_B);
   begin
      case M is
         when WM_COMMAND =>
            Handle_Command
              (Natural (WP and 16#FFFF#),
               Natural (Shift_Right (Unsigned_64 (WP), 16) and 16#FFFF#));
            return 0;
         when WM_TIMER =>
            if WP = ID_TIMER_WARP then
               Poll_Warp_Bridge;
            end if;
            return 0;
         when WM_NOTIFY =>
            if LP /= 0 then
               declare
                  Hdr : NMHDR
                    with Address => To_Address (Integer_Address (LP)), Import;
               begin
                  if Hdr.hwndFrom = H_Tab_Ctrl and then Hdr.code = TCN_SELCHANGE then
                     declare
                        Sel : constant Integer :=
                          Integer (SendMessageW (H_Tab_Ctrl, TCM_GETCURSEL, 0, 0));
                     begin
                        if Sel in Tab_Index then
                           Switch_Active_Tab (Tab_Index (Sel));
                        end if;
                     end;
                  end if;
               end;
            end if;
            return 0;
         when WM_DESTROY =>
            Ign_B := KillTimer (W, ID_TIMER_WARP);
            Close_Warp_Bridge;
            Stop_Audio_Preview;
            PostQuitMessage (0);
            return 0;
         when others =>
            return DefWindowProcW (W, M, WP, LP);
      end case;
   end Main_WndProc;

   Cls_Name  : aliased wchar_array := To_Wide ("LunarModManagerWnd");
   Page_Name : aliased wchar_array := To_Wide ("LunarTabPageWnd");
   WS_Name   : aliased wchar_array := To_Wide ("LunarGmpkWorkshopWnd");
   AWS_Name  : aliased wchar_array := To_Wide ("LunarAudioWorkshopWnd");
   ICC       : aliased ICC_Struct;
   WC        : aliased WNDCLASSEXW;
   WC_Page   : aliased WNDCLASSEXW;
   WC_WS     : aliased WNDCLASSEXW;
   WC_AWS    : aliased WNDCLASSEXW;
   M         : aliased MSG;
   Ign_B     : BOOL;
   Ign_A     : ATOM;
   Ign_L     : LRESULT;
   Ign_C     : Integer_32;
   pragma Unreferenced (Ign_B, Ign_A, Ign_L, Ign_C);

begin
   Ign_C := CoInitializeEx (Null_Address, COINIT_APARTMENT);
   Ign_B := SetProcessDPIAware;
   Ign_B := InitCommonControlsEx (ICC'Access);
   G_Inst := GetModuleHandleW (Null_Address);

   G_Font := CreateFontW
     (Height => -14, Width => 0, Esc => 0, Orient => 0, Weight => 400,
      Italic => 0, Underline => 0, Strike => 0, Charset => 1,
      OutPrec => 0, ClipPrec => 0, Qual => 5, Pitch => 0,
      FaceName => To_Wide ("Segoe UI"));

   WC.lpfnWndProc   := Main_WndProc'Unrestricted_Access;
   WC.Inst          := G_Inst;
   WC.Cursor        := LoadCursorW (0, IDC_ARROW);
   WC.lpszClassName := Cls_Name (0)'Address;
   Ign_A := RegisterClassExW (WC'Access);

   WC_Page.lpfnWndProc   := TabPage_WndProc'Unrestricted_Access;
   WC_Page.Inst          := G_Inst;
   WC_Page.Cursor        := LoadCursorW (0, IDC_ARROW);
   WC_Page.lpszClassName := Page_Name (0)'Address;
   Ign_A := RegisterClassExW (WC_Page'Access);

   WC_WS.lpfnWndProc   := Workshop_WndProc'Unrestricted_Access;
   WC_WS.Inst          := G_Inst;
   WC_WS.Cursor        := LoadCursorW (0, IDC_ARROW);
   WC_WS.lpszClassName := WS_Name (0)'Address;
   Ign_A := RegisterClassExW (WC_WS'Access);

   WC_AWS.lpfnWndProc   := Audio_Workshop_WndProc'Unrestricted_Access;
   WC_AWS.Inst          := G_Inst;
   WC_AWS.Cursor        := LoadCursorW (0, IDC_ARROW);
   WC_AWS.lpszClassName := AWS_Name (0)'Address;
   Ign_A := RegisterClassExW (WC_AWS'Access);

   G_Main := CreateWindowExW
     (0, Cls_Name,
      To_Wide ("Fatal Frame: Mask of the Lunar Eclipse - Mod Manager"),
      WS_CAPTION or WS_SYSMENU or WS_MINIMIZEBOX or WS_CLIPCHILDREN,
      140, 70, 736, 606,
      Null_HWND, 0, G_Inst, Null_Address);

   if G_Main /= Null_HWND then
      Build_UI;
      declare
         Detected : constant String := Auto_Detect_Game_Dir;
      begin
         if Detected'Length > 0 then
            Set_Text (H_Game_Dir, Detected);
            Populate_Controls_From_Config (Load_Config (Detected & "\lunar_mods.ini"));
         else
            Populate_Controls_From_Config (Make_Preset (Preset_Purist_Enhanced));
         end if;
      end;
      Refresh_Backup_List;
      Populate_Warp_Rooms_For_Area;
      Load_Warp_Bookmarks;
      Set_Warp_Buttons_Enabled (False);
      Update_Status_Banner;
      Switch_Active_Tab (Tab_Graphics);
      declare
         Ign_T : constant WPARAM := SetTimer (G_Main, ID_TIMER_WARP, 250, Null_Address);
         pragma Unreferenced (Ign_T);
      begin
         null;
      end;
      Ign_B := ShowWindow (G_Main, SW_SHOW);
      Ign_B := UpdateWindow (G_Main);

      while GetMessageW (M'Access, Null_HWND, 0, 0) > 0 loop
         Ign_B := TranslateMessage (M'Access);
         Ign_L := DispatchMessageW (M'Access);
      end loop;
   end if;

   if G_Font /= 0 then
      Ign_B := DeleteObject (G_Font);
   end if;
   CoUninitialize;
end Lunar_Manager_Main;
