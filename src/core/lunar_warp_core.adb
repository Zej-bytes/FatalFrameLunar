pragma SPARK_Mode (On);

package body Lunar_Warp_Core is

   function Pad_Label (S : String) return Room_Name_String
     with Pre => S'Length <= Room_Name_Length'Last
   is
      Res : Room_Name_String := [others => ' '];
   begin
      for I in 0 .. S'Length - 1 loop
         pragma Loop_Invariant (I < S'Length);
         Res (1 + I) := S (S'First + I);
      end loop;
      return Res;
   end Pad_Label;

   function Mk
     (ID   : Unsigned_32;
      Area : Area_Filter_Kind;
      Text : String) return Room_Catalog_Entry
     with Pre => Text'Length <= Room_Name_Length'Last
   is
   begin
      return
        (Room_ID => ID,
         Area    => Area,
         Label   => Pad_Label (Text),
         Len     => Text'Length);
   end Mk;

   Catalog : constant array (Room_Catalog_Index) of Room_Catalog_Entry :=
     [
      --  Haibara Infirmary (R101..R174)
      1  => Mk (101, Area_Haibara_Infirmary, "R101 - Haibara Infirmary 1F"),
      2  => Mk (102, Area_Haibara_Infirmary, "R102 - Haibara Infirmary 1F"),
      3  => Mk (103, Area_Haibara_Infirmary, "R103 - Haibara Infirmary 1F"),
      4  => Mk (104, Area_Haibara_Infirmary, "R104 - Haibara Infirmary 1F"),
      5  => Mk (105, Area_Haibara_Infirmary, "R105 - Haibara Infirmary 1F"),
      6  => Mk (106, Area_Haibara_Infirmary, "R106 - Haibara Infirmary 1F / B1F Stairs"),
      7  => Mk (107, Area_Haibara_Infirmary, "R107 - Haibara Infirmary 1F"),
      8  => Mk (110, Area_Haibara_Infirmary, "R110 - Haibara Infirmary 1F"),
      9  => Mk (121, Area_Haibara_Infirmary, "R121 - Haibara Infirmary 2F"),
      10 => Mk (122, Area_Haibara_Infirmary, "R122 - Haibara Infirmary 2F"),
      11 => Mk (123, Area_Haibara_Infirmary, "R123 - Haibara Infirmary 2F / 3F Stairs"),
      12 => Mk (126, Area_Haibara_Infirmary, "R126 - Haibara Infirmary 2F"),
      13 => Mk (131, Area_Haibara_Infirmary, "R131 - Haibara Infirmary 3F"),
      14 => Mk (132, Area_Haibara_Infirmary, "R132 - Haibara Infirmary 3F / Roof"),
      15 => Mk (161, Area_Haibara_Infirmary, "R161 - Haibara Infirmary 1F/2F Lobby"),
      16 => Mk (162, Area_Haibara_Infirmary, "R162 - Haibara Infirmary 1F"),
      17 => Mk (163, Area_Haibara_Infirmary, "R163 - Haibara Infirmary 2F"),
      18 => Mk (164, Area_Haibara_Infirmary, "R164 - Haibara Infirmary 2F"),
      19 => Mk (170, Area_Haibara_Infirmary, "R170 - Haibara Infirmary B1F / B2F"),
      20 => Mk (171, Area_Haibara_Infirmary, "R171 - Haibara Infirmary B1F"),
      21 => Mk (172, Area_Haibara_Infirmary, "R172 - Haibara Infirmary B1F"),
      22 => Mk (173, Area_Haibara_Infirmary, "R173 - Haibara Infirmary B2F"),
      23 => Mk (174, Area_Haibara_Infirmary, "R174 - Shugen Temple / Subterranean"),

      --  Rogetsu Hall (R201..R251)
      24 => Mk (201, Area_Rogetsu_Hall, "R201 - Rogetsu Hall 1F / 2F"),
      25 => Mk (202, Area_Rogetsu_Hall, "R202 - Rogetsu Hall 1F Entrance Hall"),
      26 => Mk (203, Area_Rogetsu_Hall, "R203 - Rogetsu Hall 1F"),
      27 => Mk (204, Area_Rogetsu_Hall, "R204 - Rogetsu Hall 1F"),
      28 => Mk (205, Area_Rogetsu_Hall, "R205 - Rogetsu Hall 1F"),
      29 => Mk (206, Area_Rogetsu_Hall, "R206 - Rogetsu Hall 1F"),
      30 => Mk (207, Area_Rogetsu_Hall, "R207 - Rogetsu Hall Lift Lobby (1F-3F)"),
      31 => Mk (208, Area_Rogetsu_Hall, "R208 - Rogetsu Hall Courtyard / B1F"),
      32 => Mk (211, Area_Rogetsu_Hall, "R211 - Rogetsu Hall B1F"),
      33 => Mk (213, Area_Rogetsu_Hall, "R213 - Rogetsu Hall B1F"),
      34 => Mk (214, Area_Rogetsu_Hall, "R214 - Rogetsu Hall B1F"),
      35 => Mk (216, Area_Rogetsu_Hall, "R216 - Rogetsu Hall Courtyard"),
      36 => Mk (217, Area_Rogetsu_Hall, "R217 - Rogetsu Hall 2F"),
      37 => Mk (219, Area_Rogetsu_Hall, "R219 - Rogetsu Hall 2F"),
      38 => Mk (221, Area_Rogetsu_Hall, "R221 - Rogetsu Hall 2F"),
      39 => Mk (222, Area_Rogetsu_Hall, "R222 - Rogetsu Hall 2F"),
      40 => Mk (226, Area_Rogetsu_Hall, "R226 - Rogetsu Hall 3F"),
      41 => Mk (227, Area_Rogetsu_Hall, "R227 - Rogetsu Hall 3F"),
      42 => Mk (228, Area_Rogetsu_Hall, "R228 - Rogetsu Hall 3F"),
      43 => Mk (229, Area_Rogetsu_Hall, "R229 - Rogetsu Hall 3F"),
      44 => Mk (230, Area_Rogetsu_Hall, "R230 - Rogetsu Hall 3F"),
      45 => Mk (231, Area_Rogetsu_Hall, "R231 - Rogetsu Hall 3F"),
      46 => Mk (232, Area_Rogetsu_Hall, "R232 - Rogetsu Hall 3F"),
      47 => Mk (233, Area_Rogetsu_Hall, "R233 - Rogetsu Hall 3F"),
      48 => Mk (234, Area_Rogetsu_Hall, "R234 - Rogetsu Hall 3F"),
      49 => Mk (235, Area_Rogetsu_Hall, "R235 - Rogetsu Hall 4F"),
      50 => Mk (236, Area_Rogetsu_Hall, "R236 - Rogetsu Hall 4F Lift Lobby"),
      51 => Mk (237, Area_Rogetsu_Hall, "R237 - Rogetsu Hall 4F"),
      52 => Mk (238, Area_Rogetsu_Hall, "R238 - Rogetsu Hall 4F"),
      53 => Mk (240, Area_Rogetsu_Hall, "R240 - Rogetsu Hall 2F"),
      54 => Mk (244, Area_Rogetsu_Hall, "R244 - Rogetsu Hall 1F"),
      55 => Mk (245, Area_Rogetsu_Hall, "R245 - Rogetsu Hall 2F"),
      56 => Mk (246, Area_Rogetsu_Hall, "R246 - Rogetsu Hall 2F"),
      57 => Mk (250, Area_Rogetsu_Hall, "R250 - Rogetsu Hall B1F"),
      58 => Mk (251, Area_Rogetsu_Hall, "R251 - Connecting Passage"),

      --  Yomotsuki Residence & Temple of the Lunar Eclipse (R301..R332)
      59 => Mk (301, Area_Yomotsuki_Temple, "R301 - Yomotsuki Residence 1F"),
      60 => Mk (302, Area_Yomotsuki_Temple, "R302 - Yomotsuki Residence 1F"),
      61 => Mk (303, Area_Yomotsuki_Temple, "R303 - Yomotsuki Residence 1F"),
      62 => Mk (304, Area_Yomotsuki_Temple, "R304 - Yomotsuki Residence 1F"),
      63 => Mk (307, Area_Yomotsuki_Temple, "R307 - Primeval Passage"),
      64 => Mk (310, Area_Yomotsuki_Temple, "R310 - Yomotsuki Residence 1F / 2F"),
      65 => Mk (311, Area_Yomotsuki_Temple, "R311 - Yomotsuki Residence 2F"),
      66 => Mk (312, Area_Yomotsuki_Temple, "R312 - Yomotsuki Residence 1F"),
      67 => Mk (313, Area_Yomotsuki_Temple, "R313 - Yomotsuki Residence 2F"),
      68 => Mk (315, Area_Yomotsuki_Temple, "R315 - Primeval Passage"),
      69 => Mk (319, Area_Yomotsuki_Temple, "R319 - Temple of the Lunar Eclipse 1F/2F"),
      70 => Mk (320, Area_Yomotsuki_Temple, "R320 - Temple of the Lunar Eclipse"),
      71 => Mk (321, Area_Yomotsuki_Temple, "R321 - Temple of the Lunar Eclipse 1F/2F"),
      72 => Mk (330, Area_Yomotsuki_Temple, "R330 - Temple of the Lunar Eclipse"),
      73 => Mk (331, Area_Yomotsuki_Temple, "R331 - Temple of the Lunar Eclipse B1F"),
      74 => Mk (332, Area_Yomotsuki_Temple, "R332 - Temple of the Lunar Eclipse B1F"),

      --  Cape Tsukiyomi Lighthouse & Lunar Shrine (R501..R513)
      75 => Mk (501, Area_Lighthouse_Shrine, "R501 - Path to Lighthouse"),
      76 => Mk (502, Area_Lighthouse_Shrine, "R502 - Path to Lighthouse"),
      77 => Mk (510, Area_Lighthouse_Shrine, "R510 - Cape Tsukiyomi Lighthouse"),
      78 => Mk (512, Area_Lighthouse_Shrine, "R512 - Lighthouse Upper Level"),
      79 => Mk (513, Area_Lighthouse_Shrine, "R513 - Lighthouse Top / Lunar Shrine"),

      --  Special / Cutscene Stages (R802..R902)
      80 => Mk (802, Area_Special_Cutscene, "R802 - Special / Cutscene Stage"),
      81 => Mk (803, Area_Special_Cutscene, "R803 - Special / Cutscene Stage"),
      82 => Mk (806, Area_Special_Cutscene, "R806 - Special / Cutscene Stage"),
      83 => Mk (901, Area_Special_Cutscene, "R901 - Special / Event Stage"),
      84 => Mk (902, Area_Special_Cutscene, "R902 - Special / Event Stage")
     ];

   function Get_Room_Entry (Idx : Room_Catalog_Index) return Room_Catalog_Entry is
     (Catalog (Idx));

   function Find_Room_Index (ID : Unsigned_32) return Natural is
   begin
      for I in Room_Catalog_Index loop
         pragma Loop_Invariant (I in Room_Catalog_Index);
         if Catalog (I).Room_ID = ID then
            return I;
         end if;
      end loop;
      return 0;
   end Find_Room_Index;

   function Is_Known_Retail_Room (ID : Unsigned_32) return Boolean is
     (Find_Room_Index (ID) /= 0);

end Lunar_Warp_Core;
