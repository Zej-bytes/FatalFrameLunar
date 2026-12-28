pragma SPARK_Mode (Off);

with Ada.Command_Line;      use Ada.Command_Line;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Lunar_Backup;          use Lunar_Backup;
with Lunar_Config;          use Lunar_Config;
with Lunar_File_IO;         use Lunar_File_IO;
with Lunar_Game_Detect;     use Lunar_Game_Detect;
with Lunar_KSLT_Tool;       use Lunar_KSLT_Tool;
with Lunar_GMPK_Tool;       use Lunar_GMPK_Tool;
with Lunar_Audio_Tool;      use Lunar_Audio_Tool;

procedure Lunar_KTGL_Main is
   procedure Print_Usage is
   begin
      Put_Line ("lunar_ktgl - Fatal Frame: Mask of the Lunar Eclipse Asset Tool");
      Put_Line ("Usage:");
      Put_Line ("  lunar_ktgl detect");
      Put_Line ("  lunar_ktgl build-vfs <game_dir|auto> <config_ini> <vfs_root> [custom_dds_dir]");
      Put_Line ("  lunar_ktgl backup-create <game_dir|auto> [label]");
      Put_Line ("  lunar_ktgl backup-list <game_dir|auto>");
      Put_Line ("  lunar_ktgl backup-restore <game_dir|auto> <backup_name> [--with-saves]");
      Put_Line ("  lunar_ktgl kslt-extract <btn_tex.kslt> <out_dds_dir>");
      Put_Line ("  lunar_ktgl kslt-pack-ps <src.kslt> <dst.kslt>");
      Put_Line ("  lunar_ktgl gmpk-list <game_dir|auto>");
      Put_Line ("  lunar_ktgl gmpk-inspect <model.gmpk>");
      Put_Line ("  lunar_ktgl gmpk-extract <model.gmpk> <out_dds_dir>");
      Put_Line ("  lunar_ktgl gmpk-sync <game_dir|auto> <config_ini> <vfs_root>");
      Put_Line ("  lunar_ktgl audio-list <game_dir|auto> <SOUND_DDX|SOUND_STREAM|SOUND_SFX1..5>");
      Put_Line ("  lunar_ktgl audio-extract <game_dir|auto> <bank> <out_dir> [track_idx]");
      Put_Line ("  lunar_ktgl audio-sync <game_dir|auto> <config_ini> <vfs_root>");
   end Print_Usage;

   function Resolve_Game_Dir (Arg : String) return String is
     (if Arg = "auto" or else Arg = "AUTO" then Auto_Detect_Game_Dir else Arg);
begin
   if Argument_Count < 1 then
      Print_Usage;
      return;
   end if;

   declare
      Cmd : constant String := Argument (1);
   begin
      if Cmd = "detect" then
         declare
            Found : constant String := Auto_Detect_Game_Dir;
         begin
            if Found'Length > 0 then
               Put_Line (Found);
            else
               Put_Line ("NOT_FOUND");
               Set_Exit_Status (Failure);
            end if;
         end;
      elsif Cmd = "build-vfs" and then Argument_Count >= 4 then
         declare
            Raw_Dir  : constant String := Argument (2);
            Game_Dir : constant String :=
              (if Raw_Dir = "auto" or else Raw_Dir = "AUTO"
               then Auto_Detect_Game_Dir
               else Raw_Dir);
            Cfg_Path : constant String := Argument (3);
            VFS_Root : constant String := Argument (4);
            DDS_Dir  : constant String :=
              (if Argument_Count >= 5 then Argument (5) else VFS_Root & "\..\custom_glyphs");
            Cfg      : constant Mod_Config := Load_Config (Cfg_Path);
            XC, IC, PC, HC, MC, SC, TC, AB, AT_Cnt : Natural;
         begin
            if not Is_Valid_Game_Dir (Game_Dir) then
               Put_Line ("Error: Could not locate FATAL_FRAME_MOL.exe");
               Set_Exit_Status (Failure);
               return;
            end if;
            Sync_All_VFS_Packs
              (Game_Dir, VFS_Root, DDS_Dir, Cfg, XC, IC, PC, HC, MC, SC, TC, AB, AT_Cnt);
            Put_Line ("VFS sync complete: xml=" & Natural'Image (XC)
                      & " intro=" & Natural'Image (IC)
                      & " prompts=" & Natural'Image (PC)
                      & " hud=" & Natural'Image (HC)
                      & " gmpk_models=" & Natural'Image (MC)
                      & " submeshes_hidden=" & Natural'Image (SC)
                      & " textures_repacked=" & Natural'Image (TC)
                      & " audio_banks=" & Natural'Image (AB)
                      & " audio_tracks=" & Natural'Image (AT_Cnt));
         end;
      elsif Cmd = "backup-create" and then Argument_Count >= 2 then
         declare
            GDir : constant String := Resolve_Game_Dir (Argument (2));
            Tag  : constant String := (if Argument_Count >= 3 then Argument (3) else "manual");
            Name : Unbounded_String;
            Cnt  : Natural;
         begin
            if not Is_Valid_Game_Dir (GDir) then
               Put_Line ("Error: Could not locate FATAL_FRAME_MOL.exe");
               Set_Exit_Status (Failure);
               return;
            end if;
            Create_Backup (GDir, Tag, Name, Cnt);
            Put_Line ("Created backup: " & To_String (Name) & " (" & Natural'Image (Cnt) & " files)");
         end;
      elsif Cmd = "backup-list" and then Argument_Count >= 2 then
         declare
            GDir : constant String := Resolve_Game_Dir (Argument (2));
            List : constant String_Vectors.Vector := List_Backups (GDir);
         begin
            for S of List loop
               Put_Line (S);
            end loop;
         end;
      elsif Cmd = "backup-restore" and then Argument_Count >= 3 then
         declare
            GDir  : constant String := Resolve_Game_Dir (Argument (2));
            Saves : constant Boolean :=
              (Argument_Count >= 4 and then Argument (4) = "--with-saves");
            Cnt   : Natural;
         begin
            Restore_Backup (GDir, Argument (3), Saves, Cnt);
            Put_Line ("Restored files:" & Natural'Image (Cnt));
         end;
      elsif Cmd = "kslt-extract" and then Argument_Count >= 3 then
         declare
            Count : Natural;
         begin
            Extract_KSLT_To_DDS (Argument (2), Argument (3), Count);
            Put_Line ("Extracted DDS entries:" & Natural'Image (Count));
         end;
      elsif Cmd = "kslt-pack-ps" and then Argument_Count >= 3 then
         declare
            Count : Natural;
         begin
            Build_PlayStation_Prompts (Argument (2), Argument (3), Count);
            Put_Line ("Packed PlayStation glyphs:" & Natural'Image (Count));
         end;
      elsif Cmd = "gmpk-list" and then Argument_Count >= 2 then
         declare
            GDir   : constant String := Resolve_Game_Dir (Argument (2));
            Models : constant String_Vectors.Vector := List_Character_GMPKs (GDir);
         begin
            for M of Models loop
               Put_Line (Model_ID_From_Rel (M) & "  (" & M & ")");
            end loop;
         end;
      elsif Cmd = "gmpk-inspect" and then Argument_Count >= 2 then
         declare
            Subs : constant Submesh_Vectors.Vector := Inspect_GMPK_Submeshes (Argument (2));
            TCnt : constant Natural := Count_GMPK_Textures (Argument (2));
         begin
            Put_Line ("G1T textures:" & Natural'Image (TCnt));
            Put_Line ("G1MG sub-meshes:" & Natural'Image (Natural (Subs.Length)));
            for S of Subs loop
               Put_Line ("  [" & To_String (S.Key) & "] "
                         & To_String (S.Part_Name)
                         & " | tris=" & Natural'Image (S.Tri_Count)
                         & " mat=" & Natural'Image (S.Material_Idx));
            end loop;
         end;
      elsif Cmd = "gmpk-extract" and then Argument_Count >= 3 then
         declare
            Count : Natural;
         begin
            Extract_GMPK_Textures (Argument (2), Argument (3), Count);
            Put_Line ("Extracted G1T DDS textures:" & Natural'Image (Count));
         end;
      elsif Cmd = "gmpk-sync" and then Argument_Count >= 4 then
         declare
            GDir        : constant String := Resolve_Game_Dir (Argument (2));
            Cfg         : constant Mod_Config := Load_Config (Argument (3));
            MC, SC, TC  : Natural;
         begin
            Sync_All_GMPK_Overrides (GDir, Argument (4), Cfg, MC, SC, TC);
            Put_Line ("GMPK sync complete: models=" & Natural'Image (MC)
                      & " submeshes_hidden=" & Natural'Image (SC)
                      & " textures_repacked=" & Natural'Image (TC));
         end;
      elsif Cmd = "audio-list" and then Argument_Count >= 3 then
         declare
            GDir : constant String := Resolve_Game_Dir (Argument (2));
            Bank : Audio_Bank_Kind;
         begin
            if not Parse_Bank_Name (Argument (3), Bank) then
               Put_Line ("Error: Unknown bank '" & Argument (3) & "'");
               Set_Exit_Status (Failure);
               return;
            end if;
            declare
               Tracks : constant Track_Vectors.Vector := List_Bank_Tracks (GDir, Bank);
            begin
               Put_Line (Bank_Display_Name (Bank) & " ->" & Natural'Image (Natural (Tracks.Length)) & " track(s)");
               for T of Tracks loop
                  Put_Line ("  [" & Natural'Image (T.Index) & "] 0x" & Hex32_Str (T.UID)
                            & " | " & Natural'Image (T.Duration_Tenths / 10) & "."
                            & Natural'Image (T.Duration_Tenths mod 10) & "s"
                            & " | " & Natural'Image (T.Sample_Rate) & " Hz "
                            & Natural'Image (T.Channels) & "ch"
                            & (if T.Has_Custom then " [CUSTOM]" else ""));
               end loop;
            end;
         end;
      elsif Cmd = "audio-extract" and then Argument_Count >= 4 then
         declare
            GDir : constant String := Resolve_Game_Dir (Argument (2));
            Bank : Audio_Bank_Kind;
         begin
            if not Parse_Bank_Name (Argument (3), Bank) then
               Put_Line ("Error: Unknown bank '" & Argument (3) & "'");
               Set_Exit_Status (Failure);
               return;
            end if;
            if Argument_Count >= 5 then
               declare
                  Idx  : constant Natural := Natural'Value (Argument (5));
                  OutP : Unbounded_String;
                  Ok   : Boolean;
               begin
                  Extract_Single_Track (GDir, Bank, Idx, Argument (4), OutP, Ok);
                  if Ok then
                     Put_Line ("Extracted: " & To_String (OutP));
                  else
                     Put_Line ("Error: Track extraction failed");
                     Set_Exit_Status (Failure);
                  end if;
               end;
            else
               declare
                  Cnt : Natural;
               begin
                  Extract_Whole_Bank (GDir, Bank, Argument (4), Cnt);
                  Put_Line ("Extracted audio tracks:" & Natural'Image (Cnt));
               end;
            end if;
         end;
      elsif Cmd = "audio-sync" and then Argument_Count >= 4 then
         declare
            GDir   : constant String := Resolve_Game_Dir (Argument (2));
            Cfg    : constant Mod_Config := Load_Config (Argument (3));
            AB, AT_Cnt : Natural;
         begin
            Sync_All_Audio_Overrides (GDir, Argument (4), Cfg, AB, AT_Cnt);
            Put_Line ("Audio sync complete: banks=" & Natural'Image (AB)
                      & " tracks_swapped=" & Natural'Image (AT_Cnt));
         end;
      else
         Print_Usage;
         Set_Exit_Status (Failure);
      end if;
   end;
end Lunar_KTGL_Main;
