pragma SPARK_Mode (Off);

package body Lunar_Win32_GUI is

   function To_Wide (S : String) return wchar_array is
      Res : wchar_array (0 .. S'Length);
   begin
      for I in 0 .. S'Length - 1 loop
         Res (size_t (I)) := wchar_t'Val (Character'Pos (S (S'First + I)));
      end loop;
      Res (size_t (S'Length)) := wide_nul;
      return Res;
   end To_Wide;

   function Get_Edit_String (W : HWND) return String is
      Buf : aliased wchar_array (0 .. 260) := [others => wide_nul];
      Len : constant Integer_32 := GetWindowTextW (W, Buf (0)'Address, 260);
   begin
      if Len <= 0 then
         return "";
      end if;
      declare
         S : String (1 .. Natural (Len));
      begin
         for I in 0 .. Natural (Len) - 1 loop
            declare
               Code : constant Natural := wchar_t'Pos (Buf (size_t (I)));
            begin
               S (I + 1) := (if Code <= 127 then Character'Val (Code) else '?');
            end;
         end loop;
         return S;
      end;
   end Get_Edit_String;

   function Get_Check (W : HWND) return Boolean is
     (SendMessageW (W, BM_GETCHECK, 0, 0) = LRESULT (BST_CHECKED));

   procedure Set_Check (W : HWND; Checked : Boolean) is
      Ignored : constant LRESULT :=
        SendMessageW (W, BM_SETCHECK, (if Checked then BST_CHECKED else BST_UNCHECKED), 0);
      pragma Unreferenced (Ignored);
   begin
      null;
   end Set_Check;

   procedure Set_Font (W : HWND; F : HFONT) is
      Ignored : constant LRESULT :=
        SendMessageW (W, WM_SETFONT, WPARAM (F), 1);
      pragma Unreferenced (Ignored);
   begin
      null;
   end Set_Font;

   function Browse_For_Folder (Owner : HWND; Title : String) return String is
      Disp_Buf : aliased wchar_array (0 .. 260) := [others => wide_nul];
      Path_Buf : aliased wchar_array (0 .. 260) := [others => wide_nul];
      Title_W  : aliased wchar_array := To_Wide (Title);
      BI       : aliased BROWSEINFOW;
      PIDL     : Address;
      Ok       : BOOL;
      Len      : Natural := 0;
   begin
      BI.hwndOwner      := Owner;
      BI.pszDisplayName := Disp_Buf (0)'Address;
      BI.lpszTitle      := Title_W (0)'Address;
      BI.ulFlags        := BIF_RETURNONLYFSDIRS or BIF_NEWDIALOGSTYLE;

      PIDL := SHBrowseForFolderW (BI'Access);
      if PIDL = Null_Address then
         return "";
      end if;

      Ok := SHGetPathFromIDListW (PIDL, Path_Buf (0)'Address);
      CoTaskMemFree (PIDL);
      if Ok = 0 then
         return "";
      end if;

      while Len < 260 and then Path_Buf (size_t (Len)) /= wide_nul loop
         Len := Len + 1;
      end loop;

      declare
         Res : String (1 .. Len);
      begin
         for I in 0 .. Len - 1 loop
            declare
               Code : constant Natural := wchar_t'Pos (Path_Buf (size_t (I)));
            begin
               Res (I + 1) := (if Code <= 127 then Character'Val (Code) else '?');
            end;
         end loop;
         return Res;
      end;
   end Browse_For_Folder;

end Lunar_Win32_GUI;
