pragma SPARK_Mode (Off);

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Lunar_Types;           use Lunar_Types;
with Lunar_XML_Core;        use Lunar_XML_Core;
with Lunar_File_IO;         use Lunar_File_IO;

package body Lunar_XML_Patcher is

   function Scale_Attribute
     (XML       : String;
      Attr_Name : String;
      Scale_Pct : Percent_Range) return String
   is
      Pattern : constant String := Attr_Name & "=""";
      Res     : Unbounded_String;
      I       : Positive := XML'First;
      P_Len   : constant Natural := Pattern'Length;
   begin
      if Scale_Pct = 100 or else XML'Length < P_Len then
         return XML;
      end if;

      while I <= XML'Last loop
         if I + P_Len - 1 <= XML'Last
           and then XML (I .. I + P_Len - 1) = Pattern
         then
            Append (Res, Pattern);
            declare
               V_Start : constant Positive := I + P_Len;
               V_End   : Natural := V_Start;
            begin
               while V_End <= XML'Last and then XML (V_End) /= '"' loop
                  V_End := V_End + 1;
               end loop;

               if V_End <= XML'Last and then V_End > V_Start then
                  declare
                     Raw_Val : constant String := XML (V_Start .. V_End - 1);
                     Buf     : Scaled_Num_Buffer;
                     Len     : Scaled_Num_Length;
                     Ok      : Boolean;
                  begin
                     if Raw_Val'Length <= 32 then
                        Scale_Decimal_String (Raw_Val, Scale_Pct, Buf, Len, Ok);
                        if Ok then
                           Append (Res, Buf (1 .. Len));
                        else
                           Append (Res, Raw_Val);
                        end if;
                     else
                        Append (Res, Raw_Val);
                     end if;
                  end;
                  Append (Res, '"');
                  I := V_End + 1;
               else
                  I := V_Start;
               end if;
            end;
         else
            Append (Res, XML (I));
            I := I + 1;
         end if;
      end loop;

      return To_String (Res);
   end Scale_Attribute;

   function Scale_Color_Triplet_Attribute
     (XML       : String;
      Attr_Name : String;
      Scale_Pct : Percent_Range) return String
   is
      Pattern : constant String := Attr_Name & "=""";
      Res     : Unbounded_String;
      I       : Positive := XML'First;
      P_Len   : constant Natural := Pattern'Length;
   begin
      if Scale_Pct = 100 or else XML'Length < P_Len then
         return XML;
      end if;

      while I <= XML'Last loop
         if I + P_Len - 1 <= XML'Last
           and then XML (I .. I + P_Len - 1) = Pattern
         then
            Append (Res, Pattern);
            declare
               V_Start : constant Positive := I + P_Len;
               V_End   : Natural := V_Start;
            begin
               while V_End <= XML'Last and then XML (V_End) /= '"' loop
                  V_End := V_End + 1;
               end loop;

               if V_End <= XML'Last and then V_End > V_Start then
                  --  Scale each space-separated numeric component
                  declare
                     Pos : Positive := V_Start;
                  begin
                     while Pos < V_End loop
                        if XML (Pos) = ' ' then
                           Append (Res, ' ');
                           Pos := Pos + 1;
                        else
                           declare
                              Tok_End : Positive := Pos;
                              Buf     : Scaled_Num_Buffer;
                              Len     : Scaled_Num_Length;
                              Ok      : Boolean;
                           begin
                              while Tok_End < V_End and then XML (Tok_End) /= ' ' loop
                                 Tok_End := Tok_End + 1;
                              end loop;
                              declare
                                 Tok : constant String := XML (Pos .. Tok_End - 1);
                              begin
                                 if Tok'Length <= 32 then
                                    Scale_Decimal_String (Tok, Scale_Pct, Buf, Len, Ok);
                                    if Ok then
                                       Append (Res, Buf (1 .. Len));
                                    else
                                       Append (Res, Tok);
                                    end if;
                                 else
                                    Append (Res, Tok);
                                 end if;
                              end;
                              Pos := Tok_End;
                           end;
                        end if;
                     end loop;
                  end;
                  Append (Res, '"');
                  I := V_End + 1;
               else
                  I := V_Start;
               end if;
            end;
         else
            Append (Res, XML (I));
            I := I + 1;
         end if;
      end loop;

      return To_String (Res);
   end Scale_Color_Triplet_Attribute;

   procedure Sync_Lighting_Overrides
     (Game_Dir      : String;
      VFS_Root      : String;
      Cfg           : Mod_Config;
      Files_Patched : out Natural)
   is
      Rel_Master : constant String := "\binary\boot\master.lad";
      Rel_Local  : constant String := "\binary\boot\local_light.xml";
      Rel_Bloom  : constant String := "\binary\effect\face_bloom_effect_data.fbe";
      Rel_Light  : constant String := "\binary\effect\effect_light_data.eld";
   begin
      Files_Patched := 0;

      if not Cfg.Enable_VFS or else not Cfg.Enable_Lighting_Tweaks then
         Delete_If_Exists (VFS_Root & Rel_Master);
         Delete_If_Exists (VFS_Root & Rel_Local);
         Delete_If_Exists (VFS_Root & Rel_Bloom);
         Delete_If_Exists (VFS_Root & Rel_Light);
         return;
      end if;

      --  1) Shadow bias in binary\boot\master.lad
      if Cfg.Shadow_Bias_Scale_Pct /= 100 then
         declare
            Src : constant String := Read_Text_File (Game_Dir & Rel_Master);
         begin
            if Src'Length > 0 then
               declare
                  Out_S : constant String :=
                    Scale_Attribute (Src, "bias", Cfg.Shadow_Bias_Scale_Pct);
               begin
                  Write_Text_File (VFS_Root & Rel_Master, Out_S);
                  Files_Patched := Files_Patched + 1;
               end;
            end if;
         end;
      else
         Delete_If_Exists (VFS_Root & Rel_Master);
      end if;

      --  2) Face bloom & noise intensity in binary\effect\face_bloom_effect_data.fbe
      if Cfg.Face_Bloom_Scale_Pct /= 100 then
         declare
            Src : constant String := Read_Text_File (Game_Dir & Rel_Bloom);
         begin
            if Src'Length > 0 then
               declare
                  S1 : constant String :=
                    Scale_Attribute (Src, "rt_color_mul", Cfg.Face_Bloom_Scale_Pct);
                  S2 : constant String :=
                    Scale_Attribute (S1, "noise_alpha_coeff", Cfg.Face_Bloom_Scale_Pct);
                  S3 : constant String :=
                    Scale_Attribute (S2, "zoom_blur_scale", Cfg.Face_Bloom_Scale_Pct);
               begin
                  Write_Text_File (VFS_Root & Rel_Bloom, S3);
                  Files_Patched := Files_Patched + 1;
               end;
            end if;
         end;
      else
         Delete_If_Exists (VFS_Root & Rel_Bloom);
      end if;

      --  3) Character/stage local lighting in local_light.xml & effect_light_data.eld
      if Cfg.Local_Light_Scale_Pct /= 100 then
         declare
            Src_L : constant String := Read_Text_File (Game_Dir & Rel_Local);
            Src_E : constant String := Read_Text_File (Game_Dir & Rel_Light);
         begin
            if Src_L'Length > 0 then
               declare
                  L1 : constant String :=
                    Scale_Color_Triplet_Attribute
                      (Src_L, "color", Cfg.Local_Light_Scale_Pct);
                  L2 : constant String :=
                    Scale_Color_Triplet_Attribute
                      (L1, "sky_color", Cfg.Local_Light_Scale_Pct);
                  L3 : constant String :=
                    Scale_Color_Triplet_Attribute
                      (L2, "ground_color", Cfg.Local_Light_Scale_Pct);
               begin
                  Write_Text_File (VFS_Root & Rel_Local, L3);
                  Files_Patched := Files_Patched + 1;
               end;
            end if;

            if Src_E'Length > 0 then
               declare
                  E1 : constant String :=
                    Scale_Attribute
                      (Src_E, "color_scale_chara", Cfg.Local_Light_Scale_Pct);
                  E2 : constant String :=
                    Scale_Attribute
                      (E1, "color_scale_stage", Cfg.Local_Light_Scale_Pct);
               begin
                  Write_Text_File (VFS_Root & Rel_Light, E2);
                  Files_Patched := Files_Patched + 1;
               end;
            end if;
         end;
      else
         Delete_If_Exists (VFS_Root & Rel_Local);
         Delete_If_Exists (VFS_Root & Rel_Light);
      end if;
   end Sync_Lighting_Overrides;

end Lunar_XML_Patcher;
