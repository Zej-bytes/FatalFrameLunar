pragma SPARK_Mode (On);

with Interfaces; use Interfaces;

package body Lunar_XML_Core is

   procedure Scale_Decimal_String
     (Input     : String;
      Scale_Pct : Percent_Range;
      Output    : out Scaled_Num_Buffer;
      Out_Len   : out Scaled_Num_Length;
      Valid     : out Boolean)
   is
      type Pow10_Table is array (Natural range 0 .. 6) of Unsigned_64;
      Pow10 : constant Pow10_Table :=
        [0 => 1_000_000,
         1 =>   100_000,
         2 =>    10_000,
         3 =>     1_000,
         4 =>       100,
         5 =>        10,
         6 =>         1];

      Int_Part  : Unsigned_64 := 0;
      Frac_Part : Unsigned_64 := 0;
      Frac_Digs : Natural range 0 .. 6 := 0;
      Seen_Dot  : Boolean := False;
      Seen_Dig  : Boolean := False;
   begin
      Output  := [others => ' '];
      Out_Len := 0;
      Valid   := False;

      if Input'Length = 0 then
         return;
      end if;

      for I in Input'Range loop
         pragma Loop_Invariant (Int_Part <= 10_000_000);
         pragma Loop_Invariant (Frac_Part < 1_000_000);
         pragma Loop_Invariant (Frac_Digs <= 6);
         declare
            C : constant Character := Input (I);
         begin
            if C = '.' then
               if Seen_Dot then
                  return;
               end if;
               Seen_Dot := True;
            elsif C in '0' .. '9' then
               Seen_Dig := True;
               declare
                  D : constant Unsigned_64 :=
                    Unsigned_64 (Character'Pos (C) - Character'Pos ('0'));
               begin
                  if not Seen_Dot then
                     if Int_Part > 999_999 then
                        return;
                     end if;
                     Int_Part := Int_Part * 10 + D;
                  elsif Frac_Digs < 6 then
                     if Frac_Part < 100_000 then
                        Frac_Part := Frac_Part * 10 + D;
                     end if;
                     Frac_Digs := Frac_Digs + 1;
                  end if;
               end;
            else
               return;
            end if;
         end;
      end loop;

      if not Seen_Dig then
         return;
      end if;

      declare
         Micros : constant Unsigned_64 :=
           Int_Part * 1_000_000 + Frac_Part * Pow10 (Frac_Digs);
         Scaled : constant Unsigned_64 :=
           (Micros * Unsigned_64 (Scale_Pct) + 50) / 100;
         Out_I  : Natural := Natural (Scaled / 1_000_000);
         Out_F  : Natural := Natural (Scaled mod 1_000_000);
         Tmp_I  : String (1 .. 10) := [others => '0'];
         I_Pos  : Positive := 10;
         Pos    : Natural := 0;
      begin
         if Out_I = 0 then
            Pos := 1;
            Output (1) := '0';
         else
            while Out_I > 0 and then I_Pos > 1 loop
               pragma Loop_Invariant (I_Pos in 1 .. 10);
               pragma Loop_Variant (Decreases => Out_I);
               Tmp_I (I_Pos) :=
                 Character'Val (Character'Pos ('0') + (Out_I mod 10));
               Out_I := Out_I / 10;
               if Out_I > 0 then
                  I_Pos := I_Pos - 1;
               end if;
            end loop;
            for K in I_Pos .. 10 loop
               pragma Loop_Invariant (Pos = K - I_Pos and Pos < 10);
               Pos := Pos + 1;
               Output (Pos) := Tmp_I (K);
            end loop;
         end if;

         pragma Assert (Pos >= 1 and Pos <= 10);
         Pos := Pos + 1;
         Output (Pos) := '.';

         declare
            Base_Pos : constant Natural := Pos;
            F_Str    : String (1 .. 6);
         begin
            for K in reverse 1 .. 6 loop
               pragma Loop_Invariant (K in 1 .. 6);
               F_Str (K) :=
                 Character'Val (Character'Pos ('0') + (Out_F mod 10));
               Out_F := Out_F / 10;
            end loop;

            for K in 1 .. 6 loop
               pragma Loop_Invariant (Pos = Base_Pos + (K - 1));
               Pos := Pos + 1;
               Output (Pos) := F_Str (K);
            end loop;
         end;

         Out_Len := Pos;
         Valid   := True;
      end;
   end Scale_Decimal_String;

end Lunar_XML_Core;
