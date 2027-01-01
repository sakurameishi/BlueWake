# 东线地图考据与取舍

这两张图表现 1945 年 4 月柏林战役中的两个局部战场。作战图上北下南，东西与南北都按米量距。双方都能改变据点归属。历史地标、地形、进攻方向有资料依据，局内胜负、编制与交火过程由游戏模拟。

## 泽洛高地 · 东侧坡地

苏军从东侧的奥得低地向西推进，沿屈斯特林至柏林的一号公路接近铁路。北路可攻泽洛车站和高坡，正面要穿过铁路与公路交会的狭窄地段。德军可借车站、切口和坡地的高低差设防。田间成排的排水沟留有通路，装甲车辆需要寻找缺口。

- 作战区约 3.95 × 2.90 千米。局部坐标原点取北纬 52.53500°、东经 14.39580°，位于今天纪念区附近。游戏没有把战后纪念碑放回战时阵地。
- [泽洛高地纪念馆的战场地貌说明](https://seelowerhoehen.de/landschaft.php)记载了低地、排水沟和坡缘对装甲行动的影响。馆方所说的最大高差涵盖整条高地。本图选择泽洛城东一段，野外起点约 7 米，城区约 51 米。地形依据现代公开高程网格重建，公路切口局部下切，实际可行驶的高度由地表三角网计算。
- [苏军总参谋部战史英译本《The Berlin Operation 1945》](https://www.everand.com/book/400042893/The-Berlin-Operation-1945)描述了公路进城段、站台及镇东入口的防御。车站附近布置了工事，北坡与城镇保留多条反击路线。轨道与旧路走向按照量测结果概化，枕木、路边电杆、田界和火力点的逐个位置为场景设计。
- 坐标校验参考[泽洛车站](https://de.wikipedia.org/wiki/Bahnhof_Seelow_%28Mark%29)、[泽洛市教堂](https://commons.wikimedia.org/wiki/Category%3AStadtpfarrkirche_Seelow)和[泽洛历史地形图目录，图幅 3452](https://igrek.amzp.pl/result.php?cat=TK25GER&cmd=id&god=3452)。60 米间距的高程数据经过平滑，不包含精确到单栋住宅的历史地籍或 1945 年逐坑实测。

## 柏林 · 国会大厦战区

主攻轴线从施普雷河北的莱尔特车站，经毛奇桥及内政部旧址，通向克罗尔歌剧院、国王广场和国会大厦西侧台阶。德军后方集结区设在勃兰登堡门西面。桥面是本图装甲部队的主要渡河通道。步兵和战车过桥后可在街区分路，再从广场的缺口穿越积水壕沟。

- 作战区约 1.26 × 1.59 千米。坐标原点取国会大厦附近北纬 52.51861°、东经 13.37611°。毛奇桥中心位于西北约 617 米处。桥轴按西北至东南方向放置，桥头随河湾转向。施普雷河及洪堡港阻断车辆通行。
- 进攻方向、反击路线与广场积水障碍参考[英国皇家退伍军人协会的国会大厦战斗示意图](https://counties.britishlegion.org.uk/media/babdbpny/hants-link-apr-25.pdf#page=3)及[柏林战役纪事](https://www.historyofwar.org/articles/battles_berlin.html)。只截取北部突击部队的一条主轴，城内其他方向的攻势与桥梁没有全部展开。
- 建筑研究可对照[柏林历史地图档案](https://histomapberlin.de/de/)、[1945 年 3 月莱尔特车站地区航拍档案](https://commons.wikimedia.org/wiki/File%3AAerial_view_of_Berlin_Lehrter_Bahnhof_and_Hambuger_Bahnhof%2C_Germany%2C_15_March_1945_%28220895155%29.jpg)、[柏林文保名录中的毛奇桥](https://denkmaldatenbank.berlin.de/daobj.php?obj_dok_nr=09050379)及[联邦议院的历史建筑资料](https://www.bundestag.de/resource/blob/480634/c1666d24783777d8859472d41dfff83d/exhibition_dome-data.pdf)。大厦采用旧式四角塔、正立面柱廊和受损穹顶钢架。[克罗尔歌剧院](https://www.bundestag.de/parlament/geschichte/schauplaetze/kroll_oper/)以受损外壳表示。
- 柏林街道使用统一基准地面。桥下净空、码头水深及壕沟断面不作模拟。住宅、厂房残墙、街垒及其毁伤程度在战时街区范围内程序化布置。主地标保留固定阻挡体，普通街屋及野战工事可以分段破坏。远景城市、林带与烟柱只提供视觉参照。

## 数据来源及署名

- 河道、港池、桥轴、铁路和公路以公开测绘坐标校准，保留战时地名与进攻方向。地理数据 © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)，依 [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/) 提供。抽样的局部坐标见 [east_layout.gd](../east_layout.gd) 中的 SPREE、HARBOUR、BRIDGE、RAIL、HIGHWAY。现代道路改线及河岸整治可能与 1945 年有局部差异。
- [Terrain Tiles on AWS](https://registry.opendata.aws/terrain-tiles/) / Mapzen，2027-01-01 读取 Skadi N52E014。以约 60 米间距抽取，每点对邻近九个高程求均值并四舍五入，结果保存在 [east_relief.gd](../east_relief.gd)。[上游数据署名](https://github.com/tilezen/joerd/blob/master/docs/attribution.md)。
- Produced using Copernicus data and information funded by the European Union - EU-DEM layers. SRTM data courtesy of the U.S. Geological Survey.
