pragma SPARK_Mode (Off);

with Ada.Directories;
with Interfaces;        use Interfaces;
with Lunar_Types;       use Lunar_Types;
with Lunar_KSLT_Core;   use Lunar_KSLT_Core;
with Lunar_File_IO;     use Lunar_File_IO;
with Lunar_XML_Patcher; use Lunar_XML_Patcher;
with Lunar_GMPK_Tool;   use Lunar_GMPK_Tool;
with Lunar_Audio_Tool;  use Lunar_Audio_Tool;

package body Lunar_KSLT_Tool is

   --  Read the N-th null-terminated ASCII entry name from the TLSK4100 string table.
   function Read_Entry_Name
     (Buf   : Byte_Array;
      Hdr   : KSLT_Header;
      Index : Natural) return String
   is
      Pos   : Natural := Hdr.Strings_Offset;
      Limit : constant Natural := Hdr.Data_Start;
      Cur   : Natural := 0;
   begin
      while Pos < Limit and then Cur < Index loop
         while Pos < Limit and then Buf (Pos) /= 0 loop
            Pos := Pos + 1;
         end loop;
         Pos := Pos + 1;
         Cur := Cur + 1;
      end loop;

      declare
         Start_P : constant Natural := Pos;
      begin
         while Pos < Limit and then Buf (Pos) /= 0 loop
            Pos := Pos + 1;
         end loop;
         if Pos <= Start_P then
            return "";
         end if;
         declare
            Name : String (1 .. Pos - Start_P);
         begin
            for K in 0 .. Name'Length - 1 loop
               Name (K + 1) := Character'Val (Buf (Start_P + K));
            end loop;
            return Name;
         end;
      end;
   end Read_Entry_Name;

   function Make_DDS_DXT5_Header
     (Width, Height : Unsigned_16;
      Linear_Size   : Unsigned_32) return Byte_Array
   is
      Hdr : Byte_Array (0 .. 127) := [others => 0];
   begin
      --  "DDS "
      Hdr (0) := Character'Pos ('D');
      Hdr (1) := Character'Pos ('D');
      Hdr (2) := Character'Pos ('S');
      Hdr (3) := Character'Pos (' ');
      Write_U32_LE (Hdr, 4, 124);                      --  dwSize
      Write_U32_LE (Hdr, 8, 16#0008_1007#);            --  CAPS|HEIGHT|WIDTH|PIXELFORMAT|LINEARSIZE
      Write_U32_LE (Hdr, 12, Unsigned_32 (Height));
      Write_U32_LE (Hdr, 16, Unsigned_32 (Width));
      Write_U32_LE (Hdr, 20, Linear_Size);
      Write_U32_LE (Hdr, 28, 1);                       --  dwMipMapCount
      Write_U32_LE (Hdr, 76, 32);                      --  ddspf.dwSize
      Write_U32_LE (Hdr, 80, 16#0000_0004#);           --  DDPF_FOURCC
      Hdr (84) := Character'Pos ('D');                 --  "DXT5"
      Hdr (85) := Character'Pos ('X');
      Hdr (86) := Character'Pos ('T');
      Hdr (87) := Character'Pos ('5');
      Write_U32_LE (Hdr, 108, 16#0000_1000#);          --  DDSCAPS_TEXTURE
      return Hdr;
   end Make_DDS_DXT5_Header;

   procedure Extract_KSLT_To_DDS
     (KSLT_Path : String;
      Out_Dir   : String;
      Extracted : out Natural)
   is
      Buf   : Byte_Array_Access := Read_All_Bytes (KSLT_Path);
      Hdr   : KSLT_Header;
      Valid : Boolean;
   begin
      Extracted := 0;
      if Buf = null then
         return;
      end if;

      Parse_Header (Buf.all, Hdr, Valid);
      if not Valid then
         Free_Bytes (Buf);
         return;
      end if;

      Ensure_Directory (Out_Dir);
      for I in 0 .. Hdr.Entry_Count - 1 loop
         declare
            Info : KSLT_Tex_Info;
            Ok   : Boolean;
         begin
            Get_Entry_Tex_Info (Buf.all, Hdr, I, Info, Ok);
            if Ok and then Info.Pixel_Format = 3 and then Info.Data_Size > 0 then
               declare
                  Name : constant String := Read_Entry_Name (Buf.all, Hdr, I);
                  Stem : constant String :=
                    (if Name'Length > 0 then Name else "entry_" & Natural'Image (I));
                  DDS_Hdr : constant Byte_Array :=
                    Make_DDS_DXT5_Header (Info.Width, Info.Height, Info.Data_Size);
                  Out_Buf : Byte_Array (0 .. 128 + Natural (Info.Data_Size) - 1);
               begin
                  Out_Buf (0 .. 127) := DDS_Hdr;
                  Out_Buf (128 .. Out_Buf'Last) :=
                    Buf (Info.Pixel_Off .. Info.Pixel_Off + Natural (Info.Data_Size) - 1);
                  Write_All_Bytes (Out_Dir & "\" & Stem & ".dds", Out_Buf);
                  Extracted := Extracted + 1;
               end;
            end if;
         end;
      end loop;

      Free_Bytes (Buf);
   end Extract_KSLT_To_DDS;

   --  Procedural anti-aliased PlayStation button glyph rasterizer (pure Ada!)
   --  Maps standard Fatal Frame MOL btn_00..btn_54 slots cleanly to DualSense shapes.
   type PS_Shape is
     (Shape_None, Shape_Cross, Shape_Circle, Shape_Square, Shape_Triangle,
      Shape_L1, Shape_R1, Shape_L2, Shape_R2, Shape_Touchpad);

   function Classify_Button_Slot (Name : String) return PS_Shape is
   begin
      if Name = "btn_00" or else Name = "btn_16" then
         return Shape_Cross;
      elsif Name = "btn_01" or else Name = "btn_17" then
         return Shape_Circle;
      elsif Name = "btn_02" or else Name = "btn_18" then
         return Shape_Square;
      elsif Name = "btn_03" or else Name = "btn_19" then
         return Shape_Triangle;
      elsif Name = "btn_04" or else Name = "btn_20" then
         return Shape_L1;
      elsif Name = "btn_05" or else Name = "btn_21" then
         return Shape_R1;
      elsif Name = "btn_06" or else Name = "btn_22" then
         return Shape_L2;
      elsif Name = "btn_07" or else Name = "btn_23" then
         return Shape_R2;
      elsif Name = "btn_share" or else Name = "btn_08" then
         return Shape_Touchpad;
      else
         return Shape_None;
      end if;
   end Classify_Button_Slot;

   function Sample_PS_Glyph
     (Shape  : PS_Shape;
      X, Y   : Natural;
      W, H   : Natural) return RGBA_Pixel
   is
      CX : constant Float := Float (W) * 0.5;
      CY : constant Float := Float (H) * 0.5;
      R  : constant Float := Float'Min (CX, CY) * 0.82;
      DX : constant Float := (Float (X) + 0.5 - CX) / R;
      DY : constant Float := (Float (Y) + 0.5 - CY) / R;
      D2 : constant Float := DX * DX + DY * DY;
   begin
      if Shape = Shape_L1 or else Shape = Shape_R1
        or else Shape = Shape_L2 or else Shape = Shape_R2
        or else Shape = Shape_Touchpad
      then
         --  Sleek dark charcoal pill button with bright silver border
         if abs DX <= 0.92 and then abs DY <= 0.56 then
            if abs DX >= 0.82 or else abs DY >= 0.46 then
               return (R => 225, G => 230, B => 240, A => 255);
            elsif (Shape = Shape_L1 or else Shape = Shape_L2)
              and then DX >= -0.45 and then DX <= -0.15
              and then abs DY <= 0.25
            then
               return (R => 240, G => 245, B => 255, A => 255);
            elsif (Shape = Shape_R1 or else Shape = Shape_R2)
              and then DX >= 0.15 and then DX <= 0.45
              and then abs DY <= 0.25
            then
               return (R => 240, G => 245, B => 255, A => 255);
            else
               return (R => 34, G => 38, B => 46, A => 245);
            end if;
         end if;
         return (0, 0, 0, 0);
      end if;

      --  Circular DualSense face button base
      if D2 > 1.0 then
         return (0, 0, 0, 0);
      end if;
      if D2 > 0.84 then
         return (R => 185, G => 192, B => 205, A => 255);
      end if;

      case Shape is
         when Shape_Cross =>
            --  PlayStation Blue Cross (X)
            if abs DX <= 0.50 and then abs DY <= 0.50
              and then (abs (DX - DY) <= 0.14 or else abs (DX + DY) <= 0.14)
            then
               return (R => 112, G => 176, B => 255, A => 255);
            end if;
         when Shape_Circle =>
            --  PlayStation Red Circle (O)
            if D2 >= 0.22 and then D2 <= 0.42 then
               return (R => 255, G => 106, B => 106, A => 255);
            end if;
         when Shape_Square =>
            --  PlayStation Pink Square ([])
            if abs DX <= 0.48 and then abs DY <= 0.48
              and then (abs DX >= 0.34 or else abs DY >= 0.34)
            then
               return (R => 235, G => 126, B => 210, A => 255);
            end if;
         when Shape_Triangle =>
            --  PlayStation Green Triangle (/\)
            declare
               Top_Y : constant Float := -0.48;
               Bot_Y : constant Float := 0.40;
               Half_W : constant Float := (DY - Top_Y) * 0.60;
            begin
               if DY >= Top_Y and then DY <= Bot_Y and then abs DX <= Half_W then
                  if DY >= Bot_Y - 0.13 or else abs (abs DX - Half_W) <= 0.12 then
                     return (R => 88, G => 224, B => 178, A => 255);
                  end if;
               end if;
            end;
         when others =>
            null;
      end case;

      --  Dark matte button interior
      return (R => 28, G => 30, B => 38, A => 250);
   end Sample_PS_Glyph;

   procedure Encode_PS_Glyph_Into_Buffer
     (Buf   : in out Byte_Array;
      Info  : KSLT_Tex_Info;
      Shape : PS_Shape)
   is
      W      : constant Natural := Natural (Info.Width);
      H      : constant Natural := Natural (Info.Height);
      BW     : constant Natural := W / 4;
      BH     : constant Natural := H / 4;
      Out_P  : Natural := Info.Pixel_Off;
   begin
      if W < 4 or else H < 4 or else Natural (Info.Data_Size) < BW * BH * 16 then
         return;
      end if;

      for BY in 0 .. BH - 1 loop
         for BX in 0 .. BW - 1 loop
            declare
               Blk : RGBA_4x4_Block;
               Enc : BC3_Block;
            begin
               for PY in 0 .. 3 loop
                  for PX in 0 .. 3 loop
                     Blk (PY * 4 + PX) :=
                       Sample_PS_Glyph (Shape, BX * 4 + PX, BY * 4 + PY, W, H);
                  end loop;
               end loop;
               Enc := Encode_BC3_Block (Blk);
               Buf (Out_P .. Out_P + 15) := Enc;
               Out_P := Out_P + 16;
            end;
         end loop;
      end loop;
   end Encode_PS_Glyph_Into_Buffer;

   procedure Build_PlayStation_Prompts
     (Src_KSLT : String;
      Dst_KSLT : String;
      Replaced : out Natural)
   is
      Buf   : Byte_Array_Access := Read_All_Bytes (Src_KSLT);
      Hdr   : KSLT_Header;
      Valid : Boolean;
   begin
      Replaced := 0;
      if Buf = null then
         return;
      end if;

      Parse_Header (Buf.all, Hdr, Valid);
      if not Valid then
         Free_Bytes (Buf);
         return;
      end if;

      for I in 0 .. Hdr.Entry_Count - 1 loop
         declare
            Name  : constant String := Read_Entry_Name (Buf.all, Hdr, I);
            Shape : constant PS_Shape := Classify_Button_Slot (Name);
            Info  : KSLT_Tex_Info;
            Ok    : Boolean;
         begin
            if Shape /= Shape_None then
               Get_Entry_Tex_Info (Buf.all, Hdr, I, Info, Ok);
               if Ok and then Info.Pixel_Format = 3 then
                  Encode_PS_Glyph_Into_Buffer (Buf.all, Info, Shape);
                  Replaced := Replaced + 1;
               end if;
            end if;
         end;
      end loop;

      Write_All_Bytes (Dst_KSLT, Buf.all);
      Free_Bytes (Buf);
   end Build_PlayStation_Prompts;

   procedure Build_Custom_DDS_Prompts
     (Src_KSLT       : String;
      Custom_DDS_Dir : String;
      Dst_KSLT       : String;
      Replaced       : out Natural)
   is
      Buf   : Byte_Array_Access := Read_All_Bytes (Src_KSLT);
      Hdr   : KSLT_Header;
      Valid : Boolean;
   begin
      Replaced := 0;
      if Buf = null then
         return;
      end if;

      Parse_Header (Buf.all, Hdr, Valid);
      if not Valid then
         Free_Bytes (Buf);
         return;
      end if;

      for I in 0 .. Hdr.Entry_Count - 1 loop
         declare
            Name : constant String := Read_Entry_Name (Buf.all, Hdr, I);
            Path : constant String := Custom_DDS_Dir & "\" & Name & ".dds";
            Info : KSLT_Tex_Info;
            Ok   : Boolean;
         begin
            if Name'Length > 0 and then Ada.Directories.Exists (Path) then
               Get_Entry_Tex_Info (Buf.all, Hdr, I, Info, Ok);
               if Ok and then Info.Pixel_Format = 3 then
                  declare
                     DDS : Byte_Array_Access := Read_All_Bytes (Path);
                  begin
                     if DDS /= null
                       and then DDS'Length >= 128 + Natural (Info.Data_Size)
                       and then DDS (0) = Character'Pos ('D')
                       and then DDS (1) = Character'Pos ('D')
                       and then DDS (2) = Character'Pos ('S')
                       and then DDS (84) = Character'Pos ('D')
                       and then DDS (85) = Character'Pos ('X')
                       and then DDS (86) = Character'Pos ('T')
                       and then DDS (87) = Character'Pos ('5')
                       and then Read_U32_LE (DDS.all, 12) = Unsigned_32 (Info.Height)
                       and then Read_U32_LE (DDS.all, 16) = Unsigned_32 (Info.Width)
                     then
                        Buf (Info.Pixel_Off ..
                             Info.Pixel_Off + Natural (Info.Data_Size) - 1) :=
                          DDS (128 .. 128 + Natural (Info.Data_Size) - 1);
                        Replaced := Replaced + 1;
                     end if;
                     Free_Bytes (DDS);
                  end;
               end if;
            end if;
         end;
      end loop;

      Write_All_Bytes (Dst_KSLT, Buf.all);
      Free_Bytes (Buf);
   end Build_Custom_DDS_Prompts;

   function Patch_Company_Layout_Logos
     (Src_KSCL : String;
      Dst_KSCL : String) return Boolean
   is
      Buf : Byte_Array_Access := Read_All_Bytes (Src_KSCL);
      Magic : constant String (1 .. 8) := "TLSK4100";
      K_Off : Natural := 0;
   begin
      if Buf = null or else Buf'Length < 64 then
         Free_Bytes (Buf);
         return False;
      end if;

      --  Locate embedded TLSK4100 texture bank inside company_layout.kscl
      for I in 0 .. Buf'Last - 8 loop
         declare
            Match : Boolean := True;
         begin
            for K in 0 .. 7 loop
               if Buf (I + K) /= Unsigned_8 (Character'Pos (Magic (1 + K))) then
                  Match := False;
                  exit;
               end if;
            end loop;
            if Match then
               K_Off := I;
               exit;
            end if;
         end;
      end loop;

      if K_Off = 0 then
         Free_Bytes (Buf);
         return False;
      end if;

      declare
         Sub_Len : constant Natural := Buf'Length - K_Off;
         Sub     : Byte_Array_Access := new Byte_Array (0 .. Sub_Len - 1);
         Hdr     : KSLT_Header;
         Valid   : Boolean;
      begin
         Sub.all := Buf (K_Off .. Buf'Last);
         Parse_Header (Sub.all, Hdr, Valid);
         if Valid then
            for Idx in 0 .. Hdr.Entry_Count - 1 loop
               declare
                  Name : constant String := Read_Entry_Name (Sub.all, Hdr, Idx);
                  Info : KSLT_Tex_Info;
                  Ok   : Boolean;
               begin
                  if Name = "logo_caution"
                    or else Name = "logo_kt"
                    or else Name = "ps5_act_logo"
                  then
                     Get_Entry_Tex_Info (Sub.all, Hdr, Idx, Info, Ok);
                     if Ok and then Info.Data_Size > 0 then
                        --  Zero BC3 payload -> 100% transparent, preserves NOWLOADING & animations
                        for P in Info.Pixel_Off ..
                                 Info.Pixel_Off + Natural (Info.Data_Size) - 1
                        loop
                           Buf (K_Off + P) := 0;
                        end loop;
                     end if;
                  end if;
               end;
            end loop;
         end if;
         Free_Bytes (Sub);
      end;

      Write_All_Bytes (Dst_KSCL, Buf.all);
      Free_Bytes (Buf);
      return True;
   end Patch_Company_Layout_Logos;

   --  Blank fullscreen white flash textures (R_white / R_white_Re) inside
   --  title_layout.kscl across all languages (disables both Start & Load menu flashes
   --  while keeping logo, text, and menu animations 100% intact).
   function Patch_Title_Layout_Flashes
     (Src_KSCL : String;
      Dst_KSCL : String) return Boolean
   is
      Buf     : Byte_Array_Access := Read_All_Bytes (Src_KSCL);
      Magic   : constant String (1 .. 8) := "TLSK4100";
      K_Off   : Natural := 0;
      Cleared : Natural := 0;
   begin
      if Buf = null or else Buf'Length < 64 then
         Free_Bytes (Buf);
         return False;
      end if;

      for I in 0 .. Buf'Last - 8 loop
         declare
            Match : Boolean := True;
         begin
            for K in 0 .. 7 loop
               if Buf (I + K) /= Unsigned_8 (Character'Pos (Magic (1 + K))) then
                  Match := False;
                  exit;
               end if;
            end loop;
            if Match then
               K_Off := I;
               exit;
            end if;
         end;
      end loop;

      if K_Off = 0 then
         Free_Bytes (Buf);
         return False;
      end if;

      declare
         Sub_Len : constant Natural := Buf'Length - K_Off;
         Sub     : Byte_Array_Access := new Byte_Array (0 .. Sub_Len - 1);
         Hdr     : KSLT_Header;
         Valid   : Boolean;
      begin
         Sub.all := Buf (K_Off .. Buf'Last);
         Parse_Header (Sub.all, Hdr, Valid);
         if Valid then
            for Idx in 0 .. Hdr.Entry_Count - 1 loop
               declare
                  Name : constant String := Read_Entry_Name (Sub.all, Hdr, Idx);
                  Info : KSLT_Tex_Info;
                  Ok   : Boolean;
               begin
                  if Name = "R_white" or else Name = "R_white_Re" then
                     Get_Entry_Tex_Info (Sub.all, Hdr, Idx, Info, Ok);
                     if Ok and then Info.Data_Size > 0
                       and then K_Off + Info.Pixel_Off + Natural (Info.Data_Size) <= Buf'Length
                     then
                        --  Zero BC3 / RGBA8 payload -> RGBA(0,0,0,0) transparent
                        for P in Info.Pixel_Off ..
                                 Info.Pixel_Off + Natural (Info.Data_Size) - 1
                        loop
                           Buf (K_Off + P) := 0;
                        end loop;
                        Cleared := Cleared + 1;
                     end if;
                  end if;
               end;
            end loop;
         end if;
         Free_Bytes (Sub);
      end;

      if Cleared = 0 then
         Free_Bytes (Buf);
         return False;
      end if;

      Write_All_Bytes (Dst_KSCL, Buf.all);
      Free_Bytes (Buf);
      return True;
   end Patch_Title_Layout_Flashes;

   procedure Sync_Intro_Overrides
     (Game_Dir    : String;
      VFS_Root    : String;
      Cfg         : Mod_Config;
      Intro_Count : out Natural)
   is
      type Lang_Array is array (1 .. 6) of String (1 .. 2);
      Langs : constant Lang_Array := ["en", "fr", "ge", "jp", "sc", "tc"];
   begin
      Intro_Count := 0;

      for L of Langs loop
         declare
            Comp_Src : constant String :=
              Game_Dir & "\binary\layout\" & L & "\company_layout.kscl";
            Comp_Dst : constant String :=
              VFS_Root & "\binary\layout\" & L & "\company_layout.kscl";
            Title_Src : constant String :=
              Game_Dir & "\binary\layout\" & L & "\title_layout.kscl";
            Title_Dst : constant String :=
              VFS_Root & "\binary\layout\" & L & "\title_layout.kscl";
            --  Clean up any legacy tv_rating_layout override (that file is the in-game photo HUD!)
            Rate_Dst : constant String :=
              VFS_Root & "\binary\layout\" & L & "\tv_rating_layout.kscl";
         begin
            Delete_If_Exists (Rate_Dst);
            if Cfg.Enable_VFS and then Cfg.Enable_Skip_Intro then
               if Patch_Company_Layout_Logos (Comp_Src, Comp_Dst) then
                  Intro_Count := Intro_Count + 1;
               end if;
            else
               Delete_If_Exists (Comp_Dst);
            end if;

            if Cfg.Enable_VFS and then Cfg.Disable_Menu_Flashes then
               if Patch_Title_Layout_Flashes (Title_Src, Title_Dst) then
                  Intro_Count := Intro_Count + 1;
               end if;
            else
               Delete_If_Exists (Title_Dst);
            end if;
         end;
      end loop;
   end Sync_Intro_Overrides;

   --  #16: Blank every embedded TLSK4100 texture inside a HUD .kscl container
   --  by zeroing its BC3 pixel payload (100% transparent, preserves layout metadata).
   function Patch_Blank_All_KSCL_Textures
     (Src_KSCL : String;
      Dst_KSCL : String) return Boolean
   is
      Buf   : Byte_Array_Access := Read_All_Bytes (Src_KSCL);
      Magic : constant String (1 .. 8) := "TLSK4100";
      K_Off : Natural := 0;
   begin
      if Buf = null or else Buf'Length < 64 then
         Free_Bytes (Buf);
         return False;
      end if;

      for I in 0 .. Buf'Last - 8 loop
         declare
            Match : Boolean := True;
         begin
            for K in 0 .. 7 loop
               if Buf (I + K) /= Unsigned_8 (Character'Pos (Magic (1 + K))) then
                  Match := False;
                  exit;
               end if;
            end loop;
            if Match then
               K_Off := I;
               exit;
            end if;
         end;
      end loop;

      if K_Off = 0 then
         Free_Bytes (Buf);
         return False;
      end if;

      declare
         Sub_Len : constant Natural := Buf'Length - K_Off;
         Sub     : Byte_Array_Access := new Byte_Array (0 .. Sub_Len - 1);
         Hdr     : KSLT_Header;
         Valid   : Boolean;
         Cleared : Natural := 0;
      begin
         Sub.all := Buf (K_Off .. Buf'Last);
         Parse_Header (Sub.all, Hdr, Valid);
         if Valid then
            for Idx in 0 .. Hdr.Entry_Count - 1 loop
               declare
                  Info : KSLT_Tex_Info;
                  Ok   : Boolean;
               begin
                  Get_Entry_Tex_Info (Sub.all, Hdr, Idx, Info, Ok);
                  if Ok and then Info.Data_Size > 0
                    and then K_Off + Info.Pixel_Off + Natural (Info.Data_Size) <= Buf'Length
                  then
                     for P in Info.Pixel_Off ..
                              Info.Pixel_Off + Natural (Info.Data_Size) - 1
                     loop
                        Buf (K_Off + P) := 0;
                     end loop;
                     Cleared := Cleared + 1;
                  end if;
               end;
            end loop;
         end if;
         Free_Bytes (Sub);
         if Cleared = 0 then
            Free_Bytes (Buf);
            return False;
         end if;
      end;

      Write_All_Bytes (Dst_KSCL, Buf.all);
      Free_Bytes (Buf);
      return True;
   end Patch_Blank_All_KSCL_Textures;

   procedure Sync_HUD_Overrides
     (Game_Dir  : String;
      VFS_Root  : String;
      Cfg       : Mod_Config;
      HUD_Count : out Natural)
   is
      type Lang_Array is array (1 .. 6) of String (1 .. 2);
      Langs : constant Lang_Array := ["en", "fr", "ge", "jp", "sc", "tc"];

      procedure Handle_HUD_File
        (Lang         : String;
         File_Name    : String;
         Should_Blank : Boolean)
      is
         Src : constant String := Game_Dir & "\binary\layout\" & Lang & "\" & File_Name;
         Dst : constant String := VFS_Root & "\binary\layout\" & Lang & "\" & File_Name;
      begin
         if Cfg.Enable_VFS and then Should_Blank then
            if Patch_Blank_All_KSCL_Textures (Src, Dst) then
               HUD_Count := HUD_Count + 1;
            end if;
         else
            Delete_If_Exists (Dst);
         end if;
      end Handle_HUD_File;

      Blank_Minimal   : constant Boolean := Cfg.HUD_Mode /= HUD_Vanilla;
      Blank_Immersive : constant Boolean := Cfg.HUD_Mode = HUD_Immersive_Zero;
   begin
      HUD_Count := 0;
      for L of Langs loop
         --  Minimalist Horror: hide life gauge, button legend overlay, photo hint popups
         Handle_HUD_File (L, "finder_life_gauge.kscl", Blank_Minimal);
         Handle_HUD_File (L, "finder_controller.kscl", Blank_Minimal);
         Handle_HUD_File (L, "hint_photo_cmn.kscl", Blank_Minimal);
         --  Immersive Zero HUD: also hide exploration compass/meters, moon meter & filament
         Handle_HUD_File (L, "ingame_layout.kscl", Blank_Immersive);
         Handle_HUD_File (L, "finder_moon_meter.kscl", Blank_Immersive);
         Handle_HUD_File (L, "finder_filament.kscl", Blank_Immersive);
      end loop;
   end Sync_HUD_Overrides;

   procedure Sync_All_VFS_Packs
     (Game_Dir       : String;
      VFS_Root       : String;
      Custom_DDS_Dir : String;
      Cfg            : Mod_Config;
      XML_Count      : out Natural;
      Intro_Count    : out Natural;
      Prompt_Count   : out Natural;
      HUD_Count      : out Natural;
      GMPK_Models    : out Natural;
      GMPK_Submeshes : out Natural;
      GMPK_Textures  : out Natural;
      Audio_Banks    : out Natural;
      Audio_Tracks   : out Natural)
   is
      Rel_Btn : constant String := "\binary\layout\btn_texture\btn_tex.kslt";
   begin
      Sync_Lighting_Overrides (Game_Dir, VFS_Root, Cfg, XML_Count);
      Sync_Intro_Overrides (Game_Dir, VFS_Root, Cfg, Intro_Count);
      Sync_HUD_Overrides (Game_Dir, VFS_Root, Cfg, HUD_Count);

      Prompt_Count := 0;
      if not Cfg.Enable_VFS
        or else not Cfg.Enable_Button_Prompts
        or else Cfg.Prompt_Pack = Prompt_Vanilla
      then
         Delete_If_Exists (VFS_Root & Rel_Btn);
      elsif Cfg.Prompt_Pack = Prompt_PlayStation then
         Build_PlayStation_Prompts
           (Game_Dir & Rel_Btn, VFS_Root & Rel_Btn, Prompt_Count);
      elsif Cfg.Prompt_Pack = Prompt_Custom_DDS then
         Build_Custom_DDS_Prompts
           (Game_Dir & Rel_Btn, Custom_DDS_Dir, VFS_Root & Rel_Btn, Prompt_Count);
      end if;

      Sync_All_GMPK_Overrides
        (Game_Dir, VFS_Root, Cfg, GMPK_Models, GMPK_Submeshes, GMPK_Textures);
      Sync_All_Audio_Overrides
        (Game_Dir, VFS_Root, Cfg, Audio_Banks, Audio_Tracks);
   end Sync_All_VFS_Packs;

end Lunar_KSLT_Tool;
