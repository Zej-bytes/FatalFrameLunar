pragma SPARK_Mode (On);

with Lunar_Types; use Lunar_Types;

package Lunar_XML_Core is

   Max_Scaled_Num_Len : constant := 24;
   subtype Scaled_Num_Buffer is String (1 .. Max_Scaled_Num_Len);
   subtype Scaled_Num_Length is Natural range 0 .. Max_Scaled_Num_Len;

   --  Scale a non-negative decimal number string (e.g. "0.002000" or "1.15")
   --  by Scale_Pct / 100 (using exact integer fixed-point with 6 fractional digits).
   procedure Scale_Decimal_String
     (Input     : String;
      Scale_Pct : Percent_Range;
      Output    : out Scaled_Num_Buffer;
      Out_Len   : out Scaled_Num_Length;
      Valid     : out Boolean)
     with Global  => null,
          Depends => ((Output, Out_Len) => (Input, Scale_Pct),
                      Valid             => Input),
          Always_Terminates,
          Pre     => Input'Length <= 32,
          Post    => (if Valid then Out_Len >= 8 else Out_Len = 0);

end Lunar_XML_Core;
