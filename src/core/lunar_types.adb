pragma SPARK_Mode (On);

package body Lunar_Types is

   function Make_Bounded_Path (S : String) return Bounded_Path is
      Result : Bounded_Path;
   begin
      Result.Len := S'Length;
      if S'Length > 0 then
         for I in 0 .. S'Length - 1 loop
            pragma Loop_Invariant (I in 0 .. S'Length - 1);
            Result.Data (1 + I) := S (S'First + I);
         end loop;
      end if;
      return Result;
   end Make_Bounded_Path;

   function To_String (P : Bounded_Path) return String is
   begin
      if P.Len = 0 then
         return "";
      else
         return P.Data (1 .. P.Len);
      end if;
   end To_String;

   function Align_Up_16_Bytes (V : Natural) return Natural is
      Rem_16 : constant Natural := V mod 16;
   begin
      if Rem_16 = 0 then
         return V;
      else
         return V + (16 - Rem_16);
      end if;
   end Align_Up_16_Bytes;

   function Read_U16_LE (Buf : Byte_Array; Offset : Natural) return Unsigned_16 is
      B0 : constant Unsigned_16 := Unsigned_16 (Buf (Offset));
      B1 : constant Unsigned_16 := Unsigned_16 (Buf (Offset + 1));
   begin
      return B0 or Shift_Left (B1, 8);
   end Read_U16_LE;

   function Read_I16_LE (Buf : Byte_Array; Offset : Natural) return Integer_16 is
      U : constant Unsigned_16 := Read_U16_LE (Buf, Offset);
   begin
      if U >= 32_768 then
         return Integer_16 (Integer_32 (U) - 65_536);
      else
         return Integer_16 (U);
      end if;
   end Read_I16_LE;

   function Read_U32_LE (Buf : Byte_Array; Offset : Natural) return Unsigned_32 is
      B0 : constant Unsigned_32 := Unsigned_32 (Buf (Offset));
      B1 : constant Unsigned_32 := Unsigned_32 (Buf (Offset + 1));
      B2 : constant Unsigned_32 := Unsigned_32 (Buf (Offset + 2));
      B3 : constant Unsigned_32 := Unsigned_32 (Buf (Offset + 3));
   begin
      return B0
             or Shift_Left (B1, 8)
             or Shift_Left (B2, 16)
             or Shift_Left (B3, 24);
   end Read_U32_LE;

   procedure Write_U16_LE
     (Buf    : in out Byte_Array;
      Offset : Natural;
      Value  : Unsigned_16)
   is
   begin
      Buf (Offset)     := Unsigned_8 (Value and 16#FF#);
      Buf (Offset + 1) := Unsigned_8 (Shift_Right (Value, 8) and 16#FF#);
   end Write_U16_LE;

   procedure Write_U32_LE
     (Buf    : in out Byte_Array;
      Offset : Natural;
      Value  : Unsigned_32)
   is
   begin
      Buf (Offset)     := Unsigned_8 (Value and 16#FF#);
      Buf (Offset + 1) := Unsigned_8 (Shift_Right (Value, 8) and 16#FF#);
      Buf (Offset + 2) := Unsigned_8 (Shift_Right (Value, 16) and 16#FF#);
      Buf (Offset + 3) := Unsigned_8 (Shift_Right (Value, 24) and 16#FF#);
   end Write_U32_LE;

end Lunar_Types;
