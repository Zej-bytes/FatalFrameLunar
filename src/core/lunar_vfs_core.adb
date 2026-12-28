pragma SPARK_Mode (On);

package body Lunar_VFS_Core is

   function To_Lower_ASCII (C : Character) return Character is
     (if C in 'A' .. 'Z'
      then Character'Val (Character'Pos (C) + 32)
      else C);

   function Norm_Sep (C : Character) return Character is
     (if C = '/' then '\' else C);

   function Matches_Binary_Prefix (S : String; Pos : Positive) return Boolean
     with Pre => Pos >= S'First and then Pos <= S'Last and then S'Last - Pos >= 6
   is
      Target : constant String (1 .. 7) := "binary\";
   begin
      for K in 0 .. 6 loop
         pragma Loop_Invariant (K in 0 .. 6);
         if To_Lower_ASCII (Norm_Sep (S (Pos + K))) /= Target (1 + K) then
            return False;
         end if;
      end loop;
      return True;
   end Matches_Binary_Prefix;

   procedure Extract_Binary_Relative
     (Input_Path : String;
      Rel_Path   : out Bounded_Path;
      Matched    : out Boolean)
   is
      Found_Pos : Natural := 0;
   begin
      Rel_Path := (Data => [others => ' '], Len => 0);
      Matched  := False;

      if Input_Path'Length < 8 then
         return;
      end if;

      --  Locate "binary\" anchored at start or immediately after a separator.
      for I in Input_Path'First .. Input_Path'Last - 6 loop
         pragma Loop_Invariant (Found_Pos = 0);
         if Matches_Binary_Prefix (Input_Path, I) then
            if I = Input_Path'First
              or else Norm_Sep (Input_Path (I - 1)) = '\'
            then
               Found_Pos := I;
               exit;
            end if;
         end if;
      end loop;

      if Found_Pos = 0 then
         return;
      end if;

      declare
         Sub_Len : constant Natural := Input_Path'Last - Found_Pos + 1;
      begin
         if Sub_Len < 8 then
            return;
         end if;

         --  Reject path traversal ("..") and control characters.
         for K in 0 .. Sub_Len - 1 loop
            pragma Loop_Invariant (Rel_Path.Len = 0);
            declare
               Ch : constant Character := Norm_Sep (Input_Path (Found_Pos + K));
            begin
               if Character'Pos (Ch) < 32 or else Ch = ':' then
                  return;
               end if;
               if K >= 1
                 and then Ch = '.'
                 and then Norm_Sep (Input_Path (Found_Pos + K - 1)) = '.'
               then
                  return;
               end if;
               Rel_Path.Data (1 + K) := Ch;
            end;
         end loop;

         Rel_Path.Len := Sub_Len;
         Matched := True;
      end;
   end Extract_Binary_Relative;

   procedure Build_Override_Path
     (VFS_Root  : Bounded_Path;
      Rel_Path  : Bounded_Path;
      Full_Path : out Bounded_Path;
      Ok        : out Boolean)
   is
      Need_Sep : Boolean;
      Total    : Natural;
      Pos      : Natural := 0;
   begin
      Full_Path := (Data => [others => ' '], Len => 0);
      Ok := False;

      if VFS_Root.Len = 0 then
         return;
      end if;

      Need_Sep := Norm_Sep (VFS_Root.Data (VFS_Root.Len)) /= '\';
      Total := VFS_Root.Len + (if Need_Sep then 1 else 0) + Rel_Path.Len;

      if Total > Max_Path_Length then
         return;
      end if;

      for I in 1 .. VFS_Root.Len loop
         pragma Loop_Invariant (Pos = I - 1 and Pos < Total);
         Pos := Pos + 1;
         Full_Path.Data (Pos) := Norm_Sep (VFS_Root.Data (I));
      end loop;

      if Need_Sep then
         Pos := Pos + 1;
         Full_Path.Data (Pos) := '\';
      end if;

      for I in 1 .. Rel_Path.Len loop
         pragma Loop_Invariant
           (Pos = VFS_Root.Len + (if Need_Sep then 1 else 0) + (I - 1)
            and then Pos < Total);
         Pos := Pos + 1;
         Full_Path.Data (Pos) := Rel_Path.Data (I);
      end loop;

      Full_Path.Len := Total;
      Ok := True;
   end Build_Override_Path;

end Lunar_VFS_Core;
