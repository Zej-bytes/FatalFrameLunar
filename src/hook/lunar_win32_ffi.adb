pragma SPARK_Mode (Off);

with System.Storage_Elements; use System.Storage_Elements;

package body Lunar_Win32_FFI is

   function To_Lower (C : Character) return Character is
     (if C in 'A' .. 'Z'
      then Character'Val (Character'Pos (C) + 32)
      else C);

   function Equal_Case_Insensitive (A, B : String) return Boolean is
   begin
      if A'Length /= B'Length then
         return False;
      end if;
      for I in 0 .. A'Length - 1 loop
         if To_Lower (A (A'First + I)) /= To_Lower (B (B'First + I)) then
            return False;
         end if;
      end loop;
      return True;
   end Equal_Case_Insensitive;

   function Peek_U8 (Addr : Address) return Unsigned_8 is
      V : Unsigned_8 with Import, Address => Addr;
   begin
      return V;
   end Peek_U8;

   function Peek_U16 (Addr : Address) return Unsigned_16 is
      V : Unsigned_16 with Import, Address => Addr;
   begin
      return V;
   end Peek_U16;

   function Peek_U32 (Addr : Address) return Unsigned_32 is
      V : Unsigned_32 with Import, Address => Addr;
   begin
      return V;
   end Peek_U32;

   function Peek_U64 (Addr : Address) return Unsigned_64 is
      V : Unsigned_64 with Import, Address => Addr;
   begin
      return V;
   end Peek_U64;

   function Peek_Addr (Addr : Address) return Address is
      V : Address with Import, Address => Addr;
   begin
      return V;
   end Peek_Addr;

   procedure Poke_Addr (Addr : Address; Val : Address) is
      V : Address with Import, Address => Addr;
   begin
      V := Val;
   end Poke_Addr;

   function Peek_C_String (Ptr : Address; Max_Len : Positive := 260) return String is
      Buf : String (1 .. Max_Len);
      Len : Natural := 0;
   begin
      if Ptr = Null_Address then
         return "";
      end if;
      while Len < Max_Len loop
         declare
            B : constant Unsigned_8 := Peek_U8 (Ptr + Storage_Offset (Len));
         begin
            exit when B = 0;
            Len := Len + 1;
            Buf (Len) := Character'Val (B);
         end;
      end loop;
      return Buf (1 .. Len);
   end Peek_C_String;

   function Peek_Wide_String (Ptr : Address; Max_Len : Positive := 260) return String is
      Buf : String (1 .. Max_Len);
      Len : Natural := 0;
   begin
      if Ptr = Null_Address then
         return "";
      end if;
      while Len < Max_Len loop
         declare
            W : constant Unsigned_16 := Peek_U16 (Ptr + Storage_Offset (Len) * 2);
         begin
            exit when W = 0;
            Len := Len + 1;
            Buf (Len) := (if W <= 127 then Character'Val (Natural (W)) else '?');
         end;
      end loop;
      return Buf (1 .. Len);
   end Peek_Wide_String;

   function To_Wide_C (S : String) return wchar_array is
      Res : wchar_array (0 .. S'Length);
   begin
      for I in 0 .. S'Length - 1 loop
         Res (size_t (I)) := wchar_t'Val (Character'Pos (S (S'First + I)));
      end loop;
      Res (size_t (S'Length)) := wide_nul;
      return Res;
   end To_Wide_C;

   function Patch_Pointer_Slot
     (Slot_Addr   : Address;
      Replacement : Address;
      Original    : out Address) return Boolean
   is
      Old_Prot : aliased Win_DWORD := 0;
      Tmp_Prot : aliased Win_DWORD := 0;
   begin
      Original := Null_Address;
      if Slot_Addr = Null_Address or else Replacement = Null_Address then
         return False;
      end if;

      if VirtualProtect (Slot_Addr, 8, PAGE_READWRITE, Old_Prot'Access) = 0 then
         return False;
      end if;

      Original := Peek_Addr (Slot_Addr);
      if Original /= Replacement then
         Poke_Addr (Slot_Addr, Replacement);
      end if;

      declare
         Ignored : constant Win_BOOL :=
           VirtualProtect (Slot_Addr, 8, Old_Prot, Tmp_Prot'Access);
         pragma Unreferenced (Ignored);
      begin
         null;
      end;
      return True;
   end Patch_Pointer_Slot;

   function Hook_IAT_Internal
     (Target_DLL  : String;
      By_Ordinal  : Boolean;
      Func_Name   : String;
      Ordinal     : Unsigned_16;
      Replacement : Address;
      Original    : out Address) return Boolean
   is
      Base_Mod : constant Win_HModule := GetModuleHandleA (Null_Address);
      Base     : Address;
      PE_Off   : Unsigned_32;
      Opt_Off  : Storage_Offset;
      Imp_RVA  : Unsigned_32;
      Desc_Off : Storage_Offset;
   begin
      Original := Null_Address;
      if Base_Mod = Null_Module then
         return False;
      end if;

      Base := To_Address (Integer_Address (Base_Mod));
      if Peek_U16 (Base) /= 16#5A4D# then --  "MZ"
         return False;
      end if;

      PE_Off := Peek_U32 (Base + 16#3C#);
      if Peek_U32 (Base + Storage_Offset (PE_Off)) /= 16#0000_4550# then --  "PE\0\0"
         return False;
      end if;

      Opt_Off := Storage_Offset (PE_Off) + 24;
      if Peek_U16 (Base + Opt_Off) /= 16#020B# then --  PE32+ (x64)
         return False;
      end if;

      --  DataDirectory[1] = Import Table at Opt_Off + 112 + 8 = Opt_Off + 120
      Imp_RVA := Peek_U32 (Base + Opt_Off + 120);
      if Imp_RVA = 0 then
         return False;
      end if;

      Desc_Off := Storage_Offset (Imp_RVA);
      loop
         declare
            ILT_RVA  : constant Unsigned_32 := Peek_U32 (Base + Desc_Off);
            Name_RVA : constant Unsigned_32 := Peek_U32 (Base + Desc_Off + 12);
            IAT_RVA  : constant Unsigned_32 := Peek_U32 (Base + Desc_Off + 16);
         begin
            exit when Name_RVA = 0 and then ILT_RVA = 0 and then IAT_RVA = 0;

            if Name_RVA /= 0 and then IAT_RVA /= 0 then
               declare
                  DLL_Name : constant String :=
                    Peek_C_String (Base + Storage_Offset (Name_RVA), 128);
               begin
                  if Equal_Case_Insensitive (DLL_Name, Target_DLL) then
                     declare
                        Lookup_RVA : constant Unsigned_32 :=
                          (if ILT_RVA /= 0 then ILT_RVA else IAT_RVA);
                        Idx : Storage_Offset := 0;
                     begin
                        loop
                           declare
                              Thunk_Val : constant Unsigned_64 :=
                                Peek_U64 (Base + Storage_Offset (Lookup_RVA) + Idx * 8);
                              Slot_Addr : constant Address :=
                                Base + Storage_Offset (IAT_RVA) + Idx * 8;
                              Is_Ord    : constant Boolean :=
                                (Thunk_Val and 16#8000_0000_0000_0000#) /= 0;
                           begin
                              exit when Thunk_Val = 0;

                              if By_Ordinal and then Is_Ord then
                                 if Unsigned_16 (Thunk_Val and 16#FFFF#) = Ordinal then
                                    return Patch_Pointer_Slot (Slot_Addr, Replacement, Original);
                                 end if;
                              elsif (not By_Ordinal) and then (not Is_Ord) then
                                 declare
                                    Hint_Name : constant String :=
                                      Peek_C_String
                                        (Base + Storage_Offset (Thunk_Val and 16#7FFF_FFFF#) + 2,
                                         128);
                                 begin
                                    if Hint_Name = Func_Name then
                                       return Patch_Pointer_Slot (Slot_Addr, Replacement, Original);
                                    end if;
                                 end;
                              end if;
                           end;
                           Idx := Idx + 1;
                           exit when Idx > 4096;
                        end loop;
                     end;
                  end if;
               end;
            end if;
         end;
         Desc_Off := Desc_Off + 20;
      end loop;

      return False;
   end Hook_IAT_Internal;

   function Hook_IAT_By_Name
     (Target_DLL  : String;
      Func_Name   : String;
      Replacement : Address;
      Original    : out Address) return Boolean
   is
   begin
      return Hook_IAT_Internal
        (Target_DLL  => Target_DLL,
         By_Ordinal  => False,
         Func_Name   => Func_Name,
         Ordinal     => 0,
         Replacement => Replacement,
         Original    => Original);
   end Hook_IAT_By_Name;

   function Hook_IAT_By_Ordinal
     (Target_DLL  : String;
      Ordinal     : Unsigned_16;
      Replacement : Address;
      Original    : out Address) return Boolean
   is
   begin
      return Hook_IAT_Internal
        (Target_DLL  => Target_DLL,
         By_Ordinal  => True,
         Func_Name   => "",
         Ordinal     => Ordinal,
         Replacement => Replacement,
         Original    => Original);
   end Hook_IAT_By_Ordinal;

   function Hook_VTable_Slot
     (COM_Object  : Address;
      Slot_Index  : Natural;
      Replacement : Address;
      Original    : out Address) return Boolean
   is
      VTable : Address;
      Slot   : Address;
   begin
      Original := Null_Address;
      if COM_Object = Null_Address then
         return False;
      end if;
      VTable := Peek_Addr (COM_Object);
      if VTable = Null_Address then
         return False;
      end if;
      Slot := VTable + Storage_Offset (Slot_Index) * 8;
      return Patch_Pointer_Slot (Slot, Replacement, Original);
   end Hook_VTable_Slot;

end Lunar_Win32_FFI;
