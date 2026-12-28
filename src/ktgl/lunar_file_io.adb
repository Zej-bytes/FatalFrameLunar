pragma SPARK_Mode (Off);

with Ada.Directories;
with Ada.Sequential_IO;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Interfaces;   use Interfaces;
with Interfaces.C; use Interfaces.C;

package body Lunar_File_IO is

   function CopyFileW
     (Src          : wchar_array;
      Dst          : wchar_array;
      FailIfExists : Integer_32) return Integer_32
     with Import, Convention => Stdcall, External_Name => "CopyFileW";

   function To_Wide_Path (S : String) return wchar_array is
      Res : wchar_array (0 .. S'Length);
   begin
      for I in 0 .. S'Length - 1 loop
         Res (size_t (I)) := wchar_t'Val (Character'Pos (S (S'First + I)));
      end loop;
      Res (size_t (S'Length)) := wide_nul;
      return Res;
   end To_Wide_Path;

   procedure Dealloc is new Ada.Unchecked_Deallocation
     (Byte_Array, Byte_Array_Access);

   procedure Free_Bytes (Ptr : in out Byte_Array_Access) is
   begin
      if Ptr /= null then
         Dealloc (Ptr);
      end if;
   end Free_Bytes;

   procedure Ensure_Directory (Dir_Path : String) is
   begin
      if Dir_Path'Length > 0 and then not Ada.Directories.Exists (Dir_Path) then
         Ada.Directories.Create_Path (Dir_Path);
      end if;
   end Ensure_Directory;

   procedure Ensure_Parent_Directory (File_Path : String) is
      Parent : constant String := Ada.Directories.Containing_Directory (File_Path);
   begin
      Ensure_Directory (Parent);
   exception
      when others =>
         null;
   end Ensure_Parent_Directory;

   procedure Delete_If_Exists (Path : String) is
   begin
      if Ada.Directories.Exists (Path) then
         Ada.Directories.Delete_File (Path);
      end if;
   exception
      when others =>
         null;
   end Delete_If_Exists;

   function Copy_File_Overwrite (Src, Dst : String) return Boolean is
   begin
      if not Ada.Directories.Exists (Src) then
         return False;
      end if;
      Ensure_Parent_Directory (Dst);
      return CopyFileW (To_Wide_Path (Src), To_Wide_Path (Dst), 0) /= 0;
   exception
      when others =>
         return False;
   end Copy_File_Overwrite;

   function Load_Config (Path : String) return Mod_Config is
      Cfg     : Mod_Config := Make_Preset (Preset_Purist_Enhanced);
      F       : Ada.Text_IO.File_Type;
      Applied : Boolean;
   begin
      if not Ada.Directories.Exists (Path) then
         return Cfg;
      end if;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Path);
      begin
         while not Ada.Text_IO.End_Of_File (F) loop
            declare
               Line : constant String := Ada.Text_IO.Get_Line (F);
            begin
               if Line'Length <= Max_Line_Length then
                  Apply_INI_Line (Cfg, Line, Applied);
               end if;
            end;
         end loop;
         Ada.Text_IO.Close (F);
      exception
         when others =>
            if Ada.Text_IO.Is_Open (F) then
               Ada.Text_IO.Close (F);
            end if;
      end;
      return Cfg;
   end Load_Config;

   procedure Save_Config (Path : String; Cfg : Mod_Config) is
      Buf : Config_Text_Buffer;
      Len : Config_Text_Length;
      F   : Ada.Text_IO.File_Type;
   begin
      Serialize_INI (Cfg, Buf, Len);
      Ensure_Parent_Directory (Path);
      Ada.Text_IO.Create (F, Ada.Text_IO.Out_File, Path);
      begin
         if Len > 0 then
            Ada.Text_IO.Put (F, Buf (1 .. Len));
         end if;
         Ada.Text_IO.Close (F);
      exception
         when others =>
            if Ada.Text_IO.Is_Open (F) then
               Ada.Text_IO.Close (F);
            end if;
            raise;
      end;
   end Save_Config;

   function Read_All_Bytes (Path : String) return Byte_Array_Access is
      use Ada.Streams;
      use Ada.Streams.Stream_IO;
      use type Ada.Directories.File_Size;
      Chunk_Size : constant := 65_536;
      F          : File_Type;
      Sz         : Ada.Directories.File_Size;
      Res        : Byte_Array_Access := null;
   begin
      if not Ada.Directories.Exists (Path) then
         return null;
      end if;
      Sz := Ada.Directories.Size (Path);
      if Sz = 0 or else Sz > 512_000_000 then
         return null;
      end if;

      Res := new Byte_Array (0 .. Natural (Sz) - 1);
      Open (F, In_File, Path);
      begin
         declare
            Chunk  : Stream_Element_Array (1 .. Chunk_Size);
            Last   : Stream_Element_Offset;
            Offset : Natural := 0;
            Total  : constant Natural := Natural (Sz);
         begin
            while Offset < Total loop
               declare
                  Want : constant Stream_Element_Offset :=
                    Stream_Element_Offset (Natural'Min (Chunk_Size, Total - Offset));
               begin
                  Read (F, Chunk (1 .. Want), Last);
                  if Last = 0 then
                     exit;
                  end if;
                  for I in 1 .. Natural (Last) loop
                     Res (Offset + I - 1) := Unsigned_8 (Chunk (Stream_Element_Offset (I)));
                  end loop;
                  Offset := Offset + Natural (Last);
               end;
            end loop;
         end;
         Close (F);
      exception
         when others =>
            if Is_Open (F) then
               Close (F);
            end if;
            Free_Bytes (Res);
            return null;
      end;
      return Res;
   end Read_All_Bytes;

   procedure Write_All_Bytes (Path : String; Data : Byte_Array) is
      use Ada.Streams;
      use Ada.Streams.Stream_IO;
      Chunk_Size : constant := 65_536;
      F          : File_Type;
      Chunk      : Stream_Element_Array (1 .. Chunk_Size);
      Offset     : Natural := 0;
      Total      : constant Natural := Data'Length;
   begin
      Ensure_Parent_Directory (Path);
      Create (F, Out_File, Path);
      begin
         while Offset < Total loop
            declare
               Take : constant Natural := Natural'Min (Chunk_Size, Total - Offset);
            begin
               for I in 1 .. Take loop
                  Chunk (Stream_Element_Offset (I)) :=
                    Stream_Element (Data (Data'First + Offset + I - 1));
               end loop;
               Write (F, Chunk (1 .. Stream_Element_Offset (Take)));
               Offset := Offset + Take;
            end;
         end loop;
         Close (F);
      exception
         when others =>
            if Is_Open (F) then
               Close (F);
            end if;
            raise;
      end;
   end Write_All_Bytes;

   function Read_Text_File (Path : String) return String is
      Bytes : Byte_Array_Access := Read_All_Bytes (Path);
   begin
      if Bytes = null then
         return "";
      end if;
      declare
         S : String (1 .. Bytes'Length);
      begin
         for I in 0 .. Bytes'Length - 1 loop
            S (I + 1) := Character'Val (Bytes (Bytes'First + I));
         end loop;
         Free_Bytes (Bytes);
         return S;
      end;
   end Read_Text_File;

   procedure Write_Text_File (Path : String; Content : String) is
      package Byte_IO is new Ada.Sequential_IO (Unsigned_8);
      F : Byte_IO.File_Type;
   begin
      Ensure_Parent_Directory (Path);
      Byte_IO.Create (F, Byte_IO.Out_File, Path);
      begin
         for C of Content loop
            Byte_IO.Write (F, Unsigned_8 (Character'Pos (C)));
         end loop;
         Byte_IO.Close (F);
      exception
         when others =>
            if Byte_IO.Is_Open (F) then
               Byte_IO.Close (F);
            end if;
            raise;
      end;
   end Write_Text_File;

end Lunar_File_IO;
