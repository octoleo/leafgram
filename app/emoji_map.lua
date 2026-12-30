--[[
The Papergram monochrome glyph sheets emoji_0 through emoji_3 were rendered
from Noto Emoji 2.001, Copyright 2013, 2022 Google Inc. All Rights Reserved.
The following license applies to these glyphs.

This Font Software is licensed under the SIL Open Font License,
Version 1.1.

This license is copied below, and is also available with a FAQ at:
http://scripts.sil.org/OFL

-----------------------------------------------------------
SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007
-----------------------------------------------------------
PREAMBLE

The goals of the Open Font License (OFL) are to stimulate worldwide
development of collaborative font projects, to support the font
creation efforts of academic and linguistic communities, and to provide
a free and open framework in which fonts may be shared and improved in
partnership with others.

The OFL allows the licensed fonts to be used, studied, modified and
redistributed freely as long as they are not sold by themselves. The
fonts, including any derivative works, can be bundled, embedded,
redistributed and/or sold with any software provided that any reserved
names are not used by derivative works. The fonts and derivatives,
however, cannot be released under any other type of license. The
requirement for fonts to remain under this license does not apply to
any document created using the fonts or their derivatives.

DEFINITIONS

"Font Software" refers to the set of files released by the Copyright
Holder(s) under this license and clearly marked as such. This may
include source files, build scripts and documentation.

"Reserved Font Name" refers to any names specified as such after the
copyright statement(s).

"Original Version" refers to the collection of Font Software components
as distributed by the Copyright Holder(s).

"Modified Version" refers to any derivative made by adding to,deleting,
or substituting -- in part or in whole -- any of the components of the
Original Version, by changing formats or by porting the Font Software
to a new environment.

"Author" refers to any designer, engineer, programmer, technical writer
or other person who contributed to the Font Software.

PERMISSION & CONDITIONS

Permission is hereby granted, free of charge, to any person obtaining a
copy of the Font Software, to use, study, copy, merge, embed, modify,
redistribute, and sell modified and unmodified copies of the Font
Software, subject to the following conditions:

1) Neither the Font Software nor any of its individual components, in
Original or Modified Versions, may be sold by itself.

2) Original or Modified Versions of the Font Software may be bundled,
redistributed and/or sold with any software, provided that each copy
contains the above copyright notice and this license. These can be
included either as stand-alone text files, human-readable headers or in
the appropriate machine-readable metadata fields within text or binary
files as long as those fields can be easily viewed by the user.

3) No Modified Version of the Font Software may use the Reserved Font
Name(s) unless explicit written permission is granted by the
corresponding Copyright Holder. This restriction only applies to the
primary font name as presented to the users.

4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font
Software shall not be used to promote, endorse or advertise any
Modified Version, except to acknowledge the contribution(s) of the
Copyright Holder(s) and the Author(s) or with their explicit written
permission.

5) The Font Software, modified or unmodified, in part or in whole, must
be distributed entirely under this license, and must not be distributed
under any other license. The requirement for fonts to remain under this
license does not apply to any document created using the Font Software.

TERMINATION

This license becomes null and void if any of the above conditions are
not met.

DISCLAIMER

THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
OF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE
COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
INCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL
DAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF THE USE OR INABILITY TO USE THE FONT SOFTWARE OR FROM
OTHER DEALINGS IN THE FONT SOFTWARE.
]]

-- Zero-based sprite indexes. Single code point ranges are sorted by Unicode.
local ranges = {
    0xa9, 0xa9, 0,  0xae, 0xae, 1,  0x203c, 0x203c, 2,
    0x2049, 0x2049, 3,  0x2122, 0x2122, 4,  0x2139, 0x2139, 5,
    0x2194, 0x2199, 6,  0x21a9, 0x21aa, 12,  0x231a, 0x231b, 14,
    0x2328, 0x2328, 16,  0x23cf, 0x23cf, 17,  0x23e9, 0x23f3, 18,
    0x23f8, 0x23fa, 29,  0x24c2, 0x24c2, 32,  0x25aa, 0x25ab, 33,
    0x25b6, 0x25b6, 35,  0x25c0, 0x25c0, 36,  0x25fb, 0x25fe, 37,
    0x2600, 0x2604, 41,  0x260e, 0x260e, 46,  0x2611, 0x2611, 47,
    0x2614, 0x2615, 48,  0x2618, 0x2618, 50,  0x261d, 0x261d, 51,
    0x2620, 0x2620, 52,  0x2622, 0x2623, 53,  0x2626, 0x2626, 55,
    0x262a, 0x262a, 56,  0x262e, 0x262f, 57,  0x2638, 0x263a, 59,
    0x2640, 0x2640, 62,  0x2642, 0x2642, 63,  0x2648, 0x2653, 64,
    0x265f, 0x2660, 76,  0x2663, 0x2663, 78,  0x2665, 0x2666, 79,
    0x2668, 0x2668, 81,  0x267b, 0x267b, 82,  0x267e, 0x267f, 83,
    0x2692, 0x2697, 85,  0x2699, 0x2699, 91,  0x269b, 0x269c, 92,
    0x26a0, 0x26a1, 94,  0x26a7, 0x26a7, 96,  0x26aa, 0x26ab, 97,
    0x26b0, 0x26b1, 99,  0x26bd, 0x26be, 101,  0x26c4, 0x26c5, 103,
    0x26c8, 0x26c8, 105,  0x26ce, 0x26cf, 106,  0x26d1, 0x26d1, 108,
    0x26d3, 0x26d4, 109,  0x26e9, 0x26ea, 111,  0x26f0, 0x26f5, 113,
    0x26f7, 0x26fa, 119,  0x26fd, 0x26fd, 123,  0x2702, 0x2702, 124,
    0x2705, 0x2705, 125,  0x2708, 0x270d, 126,  0x270f, 0x270f, 132,
    0x2712, 0x2712, 133,  0x2714, 0x2714, 134,  0x2716, 0x2716, 135,
    0x271d, 0x271d, 136,  0x2721, 0x2721, 137,  0x2728, 0x2728, 138,
    0x2733, 0x2734, 139,  0x2744, 0x2744, 141,  0x2747, 0x2747, 142,
    0x274c, 0x274c, 143,  0x274e, 0x274e, 144,  0x2753, 0x2755, 145,
    0x2757, 0x2757, 148,  0x2763, 0x2764, 149,  0x2795, 0x2797, 151,
    0x27a1, 0x27a1, 154,  0x27b0, 0x27b0, 155,  0x27bf, 0x27bf, 156,
    0x2934, 0x2935, 157,  0x2b05, 0x2b07, 159,  0x2b1b, 0x2b1c, 162,
    0x2b50, 0x2b50, 164,  0x2b55, 0x2b55, 165,  0x3030, 0x3030, 166,
    0x303d, 0x303d, 167,  0x3297, 0x3297, 168,  0x3299, 0x3299, 169,
    0x1f004, 0x1f004, 170,  0x1f0cf, 0x1f0cf, 171,  0x1f170, 0x1f171, 172,
    0x1f17e, 0x1f17f, 174,  0x1f18e, 0x1f18e, 176,  0x1f191, 0x1f19a, 177,
    0x1f201, 0x1f202, 187,  0x1f21a, 0x1f21a, 189,  0x1f22f, 0x1f22f, 190,
    0x1f232, 0x1f23a, 191,  0x1f250, 0x1f251, 200,  0x1f300, 0x1f321, 202,
    0x1f324, 0x1f393, 236,  0x1f396, 0x1f397, 348,  0x1f399, 0x1f39b, 350,
    0x1f39e, 0x1f3f0, 353,  0x1f3f3, 0x1f3f5, 436,  0x1f3f7, 0x1f3fa, 439,
    0x1f400, 0x1f4fd, 443,  0x1f4ff, 0x1f53d, 697,  0x1f549, 0x1f54e, 760,
    0x1f550, 0x1f567, 766,  0x1f56f, 0x1f570, 790,  0x1f573, 0x1f57a, 792,
    0x1f587, 0x1f587, 800,  0x1f58a, 0x1f58d, 801,  0x1f590, 0x1f590, 805,
    0x1f595, 0x1f596, 806,  0x1f5a4, 0x1f5a5, 808,  0x1f5a8, 0x1f5a8, 810,
    0x1f5b1, 0x1f5b2, 811,  0x1f5bc, 0x1f5bc, 813,  0x1f5c2, 0x1f5c4, 814,
    0x1f5d1, 0x1f5d3, 817,  0x1f5dc, 0x1f5de, 820,  0x1f5e1, 0x1f5e1, 823,
    0x1f5e3, 0x1f5e3, 824,  0x1f5e8, 0x1f5e8, 825,  0x1f5ef, 0x1f5ef, 826,
    0x1f5f3, 0x1f5f3, 827,  0x1f5fa, 0x1f64f, 828,  0x1f680, 0x1f6c5, 914,
    0x1f6cb, 0x1f6d2, 984,  0x1f6d5, 0x1f6d7, 992,  0x1f6dc, 0x1f6e5, 995,
    0x1f6e9, 0x1f6e9, 1005,  0x1f6eb, 0x1f6ec, 1006,  0x1f6f0, 0x1f6f0, 1008,
    0x1f6f3, 0x1f6fc, 1009,  0x1f7e0, 0x1f7eb, 1019,  0x1f7f0, 0x1f7f0, 1031,
    0x1f90c, 0x1f93a, 1032,  0x1f93c, 0x1f945, 1079,  0x1f947, 0x1f9af, 1089,
    0x1f9b4, 0x1f9ff, 1194,  0x1fa70, 0x1fa7c, 1270,  0x1fa80, 0x1fa88, 1283,
    0x1fa90, 0x1fabd, 1292,  0x1fabf, 0x1fac5, 1338,  0x1face, 0x1fadb, 1345,
    0x1fae0, 0x1fae8, 1359,  0x1faf0, 0x1faf8, 1368,
}

-- Sequences use their canonical keys without presentation selectors or skin tones.
local groups = {
    ["#⃣"] = 1377, ["*⃣"] = 1378, ["0⃣"] = 1379, ["1⃣"] = 1380,
    ["2⃣"] = 1381, ["3⃣"] = 1382, ["4⃣"] = 1383, ["5⃣"] = 1384,
    ["6⃣"] = 1385, ["7⃣"] = 1386, ["8⃣"] = 1387, ["9⃣"] = 1388,
    ["🇦🇨"] = 1389, ["🇦🇩"] = 1390, ["🇦🇪"] = 1391, ["🇦🇫"] = 1392,
    ["🇦🇬"] = 1393, ["🇦🇮"] = 1394, ["🇦🇱"] = 1395, ["🇦🇲"] = 1396,
    ["🇦🇴"] = 1397, ["🇦🇶"] = 1398, ["🇦🇷"] = 1399, ["🇦🇸"] = 1400,
    ["🇦🇹"] = 1401, ["🇦🇺"] = 1402, ["🇦🇼"] = 1403, ["🇦🇽"] = 1404,
    ["🇦🇿"] = 1405, ["🇧🇦"] = 1406, ["🇧🇧"] = 1407, ["🇧🇩"] = 1408,
    ["🇧🇪"] = 1409, ["🇧🇫"] = 1410, ["🇧🇬"] = 1411, ["🇧🇭"] = 1412,
    ["🇧🇮"] = 1413, ["🇧🇯"] = 1414, ["🇧🇱"] = 1415, ["🇧🇲"] = 1416,
    ["🇧🇳"] = 1417, ["🇧🇴"] = 1418, ["🇧🇶"] = 1419, ["🇧🇷"] = 1420,
    ["🇧🇸"] = 1421, ["🇧🇹"] = 1422, ["🇧🇻"] = 1423, ["🇧🇼"] = 1424,
    ["🇧🇾"] = 1425, ["🇧🇿"] = 1426, ["🇨🇦"] = 1427, ["🇨🇨"] = 1428,
    ["🇨🇩"] = 1429, ["🇨🇫"] = 1430, ["🇨🇬"] = 1431, ["🇨🇭"] = 1432,
    ["🇨🇮"] = 1433, ["🇨🇰"] = 1434, ["🇨🇱"] = 1435, ["🇨🇲"] = 1436,
    ["🇨🇳"] = 1437, ["🇨🇴"] = 1438, ["🇨🇵"] = 1439, ["🇨🇷"] = 1440,
    ["🇨🇺"] = 1441, ["🇨🇻"] = 1442, ["🇨🇼"] = 1443, ["🇨🇽"] = 1444,
    ["🇨🇾"] = 1445, ["🇨🇿"] = 1446, ["🇩🇪"] = 1447, ["🇩🇬"] = 1448,
    ["🇩🇯"] = 1449, ["🇩🇰"] = 1450, ["🇩🇲"] = 1451, ["🇩🇴"] = 1452,
    ["🇩🇿"] = 1453, ["🇪🇦"] = 1454, ["🇪🇨"] = 1455, ["🇪🇪"] = 1456,
    ["🇪🇬"] = 1457, ["🇪🇭"] = 1458, ["🇪🇷"] = 1459, ["🇪🇸"] = 1460,
    ["🇪🇹"] = 1461, ["🇪🇺"] = 1462, ["🇫🇮"] = 1463, ["🇫🇯"] = 1464,
    ["🇫🇰"] = 1465, ["🇫🇲"] = 1466, ["🇫🇴"] = 1467, ["🇫🇷"] = 1468,
    ["🇬🇦"] = 1469, ["🇬🇧"] = 1470, ["🇬🇩"] = 1471, ["🇬🇪"] = 1472,
    ["🇬🇫"] = 1473, ["🇬🇬"] = 1474, ["🇬🇭"] = 1475, ["🇬🇮"] = 1476,
    ["🇬🇱"] = 1477, ["🇬🇲"] = 1478, ["🇬🇳"] = 1479, ["🇬🇵"] = 1480,
    ["🇬🇶"] = 1481, ["🇬🇷"] = 1482, ["🇬🇸"] = 1483, ["🇬🇹"] = 1484,
    ["🇬🇺"] = 1485, ["🇬🇼"] = 1486, ["🇬🇾"] = 1487, ["🇭🇰"] = 1488,
    ["🇭🇲"] = 1489, ["🇭🇳"] = 1490, ["🇭🇷"] = 1491, ["🇭🇹"] = 1492,
    ["🇭🇺"] = 1493, ["🇮🇨"] = 1494, ["🇮🇩"] = 1495, ["🇮🇪"] = 1496,
    ["🇮🇱"] = 1497, ["🇮🇲"] = 1498, ["🇮🇳"] = 1499, ["🇮🇴"] = 1500,
    ["🇮🇶"] = 1501, ["🇮🇷"] = 1502, ["🇮🇸"] = 1503, ["🇮🇹"] = 1504,
    ["🇯🇪"] = 1505, ["🇯🇲"] = 1506, ["🇯🇴"] = 1507, ["🇯🇵"] = 1508,
    ["🇰🇪"] = 1509, ["🇰🇬"] = 1510, ["🇰🇭"] = 1511, ["🇰🇮"] = 1512,
    ["🇰🇲"] = 1513, ["🇰🇳"] = 1514, ["🇰🇵"] = 1515, ["🇰🇷"] = 1516,
    ["🇰🇼"] = 1517, ["🇰🇾"] = 1518, ["🇰🇿"] = 1519, ["🇱🇦"] = 1520,
    ["🇱🇧"] = 1521, ["🇱🇨"] = 1522, ["🇱🇮"] = 1523, ["🇱🇰"] = 1524,
    ["🇱🇷"] = 1525, ["🇱🇸"] = 1526, ["🇱🇹"] = 1527, ["🇱🇺"] = 1528,
    ["🇱🇻"] = 1529, ["🇱🇾"] = 1530, ["🇲🇦"] = 1531, ["🇲🇨"] = 1532,
    ["🇲🇩"] = 1533, ["🇲🇪"] = 1534, ["🇲🇫"] = 1535, ["🇲🇬"] = 1536,
    ["🇲🇭"] = 1537, ["🇲🇰"] = 1538, ["🇲🇱"] = 1539, ["🇲🇲"] = 1540,
    ["🇲🇳"] = 1541, ["🇲🇴"] = 1542, ["🇲🇵"] = 1543, ["🇲🇶"] = 1544,
    ["🇲🇷"] = 1545, ["🇲🇸"] = 1546, ["🇲🇹"] = 1547, ["🇲🇺"] = 1548,
    ["🇲🇻"] = 1549, ["🇲🇼"] = 1550, ["🇲🇽"] = 1551, ["🇲🇾"] = 1552,
    ["🇲🇿"] = 1553, ["🇳🇦"] = 1554, ["🇳🇨"] = 1555, ["🇳🇪"] = 1556,
    ["🇳🇫"] = 1557, ["🇳🇬"] = 1558, ["🇳🇮"] = 1559, ["🇳🇱"] = 1560,
    ["🇳🇴"] = 1561, ["🇳🇵"] = 1562, ["🇳🇷"] = 1563, ["🇳🇺"] = 1564,
    ["🇳🇿"] = 1565, ["🇴🇲"] = 1566, ["🇵🇦"] = 1567, ["🇵🇪"] = 1568,
    ["🇵🇫"] = 1569, ["🇵🇬"] = 1570, ["🇵🇭"] = 1571, ["🇵🇰"] = 1572,
    ["🇵🇱"] = 1573, ["🇵🇲"] = 1574, ["🇵🇳"] = 1575, ["🇵🇷"] = 1576,
    ["🇵🇸"] = 1577, ["🇵🇹"] = 1578, ["🇵🇼"] = 1579, ["🇵🇾"] = 1580,
    ["🇶🇦"] = 1581, ["🇷🇪"] = 1582, ["🇷🇴"] = 1583, ["🇷🇸"] = 1584,
    ["🇷🇺"] = 1585, ["🇷🇼"] = 1586, ["🇸🇦"] = 1587, ["🇸🇧"] = 1588,
    ["🇸🇨"] = 1589, ["🇸🇩"] = 1590, ["🇸🇪"] = 1591, ["🇸🇬"] = 1592,
    ["🇸🇭"] = 1593, ["🇸🇮"] = 1594, ["🇸🇯"] = 1595, ["🇸🇰"] = 1596,
    ["🇸🇱"] = 1597, ["🇸🇲"] = 1598, ["🇸🇳"] = 1599, ["🇸🇴"] = 1600,
    ["🇸🇷"] = 1601, ["🇸🇸"] = 1602, ["🇸🇹"] = 1603, ["🇸🇻"] = 1604,
    ["🇸🇽"] = 1605, ["🇸🇾"] = 1606, ["🇸🇿"] = 1607, ["🇹🇦"] = 1608,
    ["🇹🇨"] = 1609, ["🇹🇩"] = 1610, ["🇹🇫"] = 1611, ["🇹🇬"] = 1612,
    ["🇹🇭"] = 1613, ["🇹🇯"] = 1614, ["🇹🇰"] = 1615, ["🇹🇱"] = 1616,
    ["🇹🇲"] = 1617, ["🇹🇳"] = 1618, ["🇹🇴"] = 1619, ["🇹🇷"] = 1620,
    ["🇹🇹"] = 1621, ["🇹🇻"] = 1622, ["🇹🇼"] = 1623, ["🇹🇿"] = 1624,
    ["🇺🇦"] = 1625, ["🇺🇬"] = 1626, ["🇺🇲"] = 1627, ["🇺🇳"] = 1628,
    ["🇺🇸"] = 1629, ["🇺🇾"] = 1630, ["🇺🇿"] = 1631, ["🇻🇦"] = 1632,
    ["🇻🇨"] = 1633, ["🇻🇪"] = 1634, ["🇻🇬"] = 1635, ["🇻🇮"] = 1636,
    ["🇻🇳"] = 1637, ["🇻🇺"] = 1638, ["🇼🇫"] = 1639, ["🇼🇸"] = 1640,
    ["🇽🇰"] = 1641, ["🇾🇪"] = 1642, ["🇾🇹"] = 1643, ["🇿🇦"] = 1644,
    ["🇿🇲"] = 1645, ["🇿🇼"] = 1646, ["⛹‍♂"] = 1647, ["⛹‍♀"] = 1648,
    ["❤‍🔥"] = 1649, ["❤‍🩹"] = 1650, ["🏃‍♂"] = 1651, ["🏃‍♀"] = 1652,
    ["🏄‍♂"] = 1653, ["🏄‍♀"] = 1654, ["🏊‍♂"] = 1655, ["🏊‍♀"] = 1656,
    ["🏋‍♂"] = 1657, ["🏋‍♀"] = 1658, ["🏌‍♂"] = 1659, ["🏌‍♀"] = 1660,
    ["🏳‍🌈"] = 1661, ["🏳‍⚧"] = 1662, ["🏴‍☠"] = 1663, ["🐈‍⬛"] = 1664,
    ["🐕‍🦺"] = 1665, ["🐦‍⬛"] = 1666, ["🐻‍❄"] = 1667, ["👁‍🗨"] = 1668,
    ["👨‍🦰"] = 1669, ["👨‍🦱"] = 1670, ["👨‍🦳"] = 1671, ["👨‍🦲"] = 1672,
    ["👨‍⚕"] = 1673, ["👨‍🎓"] = 1674, ["👨‍🏫"] = 1675, ["👨‍⚖"] = 1676,
    ["👨‍🌾"] = 1677, ["👨‍🍳"] = 1678, ["👨‍🔧"] = 1679, ["👨‍🏭"] = 1680,
    ["👨‍💼"] = 1681, ["👨‍🔬"] = 1682, ["👨‍💻"] = 1683, ["👨‍🎤"] = 1684,
    ["👨‍🎨"] = 1685, ["👨‍✈"] = 1686, ["👨‍🚀"] = 1687, ["👨‍🚒"] = 1688,
    ["👨‍🍼"] = 1689, ["👨‍🦯"] = 1690, ["👨‍🦼"] = 1691, ["👨‍🦽"] = 1692,
    ["👨‍👦"] = 1693, ["👨‍👧"] = 1694, ["👩‍🦰"] = 1695, ["👩‍🦱"] = 1696,
    ["👩‍🦳"] = 1697, ["👩‍🦲"] = 1698, ["👩‍⚕"] = 1699, ["👩‍🎓"] = 1700,
    ["👩‍🏫"] = 1701, ["👩‍⚖"] = 1702, ["👩‍🌾"] = 1703, ["👩‍🍳"] = 1704,
    ["👩‍🔧"] = 1705, ["👩‍🏭"] = 1706, ["👩‍💼"] = 1707, ["👩‍🔬"] = 1708,
    ["👩‍💻"] = 1709, ["👩‍🎤"] = 1710, ["👩‍🎨"] = 1711, ["👩‍✈"] = 1712,
    ["👩‍🚀"] = 1713, ["👩‍🚒"] = 1714, ["👩‍🍼"] = 1715, ["👩‍🦯"] = 1716,
    ["👩‍🦼"] = 1717, ["👩‍🦽"] = 1718, ["👩‍👦"] = 1719, ["👩‍👧"] = 1720,
    ["👮‍♂"] = 1721, ["👮‍♀"] = 1722, ["👯‍♂"] = 1723, ["👯‍♀"] = 1724,
    ["👰‍♂"] = 1725, ["👰‍♀"] = 1726, ["👱‍♀"] = 1727, ["👱‍♂"] = 1728,
    ["👳‍♂"] = 1729, ["👳‍♀"] = 1730, ["👷‍♂"] = 1731, ["👷‍♀"] = 1732,
    ["💁‍♂"] = 1733, ["💁‍♀"] = 1734, ["💂‍♂"] = 1735, ["💂‍♀"] = 1736,
    ["💆‍♂"] = 1737, ["💆‍♀"] = 1738, ["💇‍♂"] = 1739, ["💇‍♀"] = 1740,
    ["🕵‍♂"] = 1741, ["🕵‍♀"] = 1742, ["😮‍💨"] = 1743, ["😵‍💫"] = 1744,
    ["😶‍🌫"] = 1745, ["🙅‍♂"] = 1746, ["🙅‍♀"] = 1747, ["🙆‍♂"] = 1748,
    ["🙆‍♀"] = 1749, ["🙇‍♂"] = 1750, ["🙇‍♀"] = 1751, ["🙋‍♂"] = 1752,
    ["🙋‍♀"] = 1753, ["🙍‍♂"] = 1754, ["🙍‍♀"] = 1755, ["🙎‍♂"] = 1756,
    ["🙎‍♀"] = 1757, ["🚣‍♂"] = 1758, ["🚣‍♀"] = 1759, ["🚴‍♂"] = 1760,
    ["🚴‍♀"] = 1761, ["🚵‍♂"] = 1762, ["🚵‍♀"] = 1763, ["🚶‍♂"] = 1764,
    ["🚶‍♀"] = 1765, ["🤦‍♂"] = 1766, ["🤦‍♀"] = 1767, ["🤵‍♂"] = 1768,
    ["🤵‍♀"] = 1769, ["🤷‍♂"] = 1770, ["🤷‍♀"] = 1771, ["🤸‍♂"] = 1772,
    ["🤸‍♀"] = 1773, ["🤹‍♂"] = 1774, ["🤹‍♀"] = 1775, ["🤼‍♂"] = 1776,
    ["🤼‍♀"] = 1777, ["🤽‍♂"] = 1778, ["🤽‍♀"] = 1779, ["🤾‍♂"] = 1780,
    ["🤾‍♀"] = 1781, ["🦸‍♂"] = 1782, ["🦸‍♀"] = 1783, ["🦹‍♂"] = 1784,
    ["🦹‍♀"] = 1785, ["🧍‍♂"] = 1786, ["🧍‍♀"] = 1787, ["🧎‍♂"] = 1788,
    ["🧎‍♀"] = 1789, ["🧏‍♂"] = 1790, ["🧏‍♀"] = 1791, ["🧑‍🦰"] = 1792,
    ["🧑‍🦱"] = 1793, ["🧑‍🦳"] = 1794, ["🧑‍🦲"] = 1795, ["🧑‍⚕"] = 1796,
    ["🧑‍🎓"] = 1797, ["🧑‍🏫"] = 1798, ["🧑‍⚖"] = 1799, ["🧑‍🌾"] = 1800,
    ["🧑‍🍳"] = 1801, ["🧑‍🔧"] = 1802, ["🧑‍🏭"] = 1803, ["🧑‍💼"] = 1804,
    ["🧑‍🔬"] = 1805, ["🧑‍💻"] = 1806, ["🧑‍🎤"] = 1807, ["🧑‍🎨"] = 1808,
    ["🧑‍✈"] = 1809, ["🧑‍🚀"] = 1810, ["🧑‍🚒"] = 1811, ["🧑‍🍼"] = 1812,
    ["🧑‍🎄"] = 1813, ["🧑‍🦯"] = 1814, ["🧑‍🦼"] = 1815, ["🧑‍🦽"] = 1816,
    ["🧔‍♂"] = 1817, ["🧔‍♀"] = 1818, ["🧖‍♂"] = 1819, ["🧖‍♀"] = 1820,
    ["🧗‍♂"] = 1821, ["🧗‍♀"] = 1822, ["🧘‍♂"] = 1823, ["🧘‍♀"] = 1824,
    ["🧙‍♂"] = 1825, ["🧙‍♀"] = 1826, ["🧚‍♂"] = 1827, ["🧚‍♀"] = 1828,
    ["🧛‍♂"] = 1829, ["🧛‍♀"] = 1830, ["🧜‍♂"] = 1831, ["🧜‍♀"] = 1832,
    ["🧝‍♂"] = 1833, ["🧝‍♀"] = 1834, ["🧞‍♂"] = 1835, ["🧞‍♀"] = 1836,
    ["🧟‍♂"] = 1837, ["🧟‍♀"] = 1838, ["👨‍❤‍👨"] = 1839, ["👨‍👩‍👦"] = 1840,
    ["👨‍👩‍👧"] = 1841, ["👨‍👨‍👦"] = 1842, ["👨‍👨‍👧"] = 1843, ["👨‍👦‍👦"] = 1844,
    ["👨‍👧‍👦"] = 1845, ["👨‍👧‍👧"] = 1846, ["👩‍❤‍👨"] = 1847, ["👩‍❤‍👩"] = 1848,
    ["👩‍👩‍👦"] = 1849, ["👩‍👩‍👧"] = 1850, ["👩‍👦‍👦"] = 1851, ["👩‍👧‍👦"] = 1852,
    ["👩‍👧‍👧"] = 1853, ["🧑‍🤝‍🧑"] = 1854, ["🏴󠁧󠁢󠁥󠁮󠁧󠁿"] = 1855, ["🏴󠁧󠁢󠁳󠁣󠁴󠁿"] = 1856,
    ["🏴󠁧󠁢󠁷󠁬󠁳󠁿"] = 1857, ["👨‍❤‍💋‍👨"] = 1858, ["👨‍👩‍👧‍👦"] = 1859, ["👨‍👩‍👦‍👦"] = 1860,
    ["👨‍👩‍👧‍👧"] = 1861, ["👨‍👨‍👧‍👦"] = 1862, ["👨‍👨‍👦‍👦"] = 1863, ["👨‍👨‍👧‍👧"] = 1864,
    ["👩‍❤‍💋‍👨"] = 1865, ["👩‍❤‍💋‍👩"] = 1866, ["👩‍👩‍👧‍👦"] = 1867, ["👩‍👩‍👦‍👦"] = 1868,
    ["👩‍👩‍👧‍👧"] = 1869, ["🫱‍🫲"] = 1049, ["👨‍🤝‍👨"] = 551, ["👩‍🤝‍👩"] = 552,
    ["👩‍🤝‍👨"] = 550, ["🧑‍❤‍🧑"] = 588, ["🧑‍❤‍💋‍🧑"] = 586, ["🧑‍🧒"] = 1720,
    ["🧑‍🧒‍🧒"] = 1852, ["🧑‍🧑‍🧒"] = 549, ["🧑‍🧑‍🧒‍🧒"] = 1859, ["🍄‍🟫"] = 268,
    ["🍋‍🟩"] = 275, ["🏃‍➡"] = 390, ["🚶‍➡"] = 968, ["🧎‍➡"] = 1220,
    ["🏃‍♀‍➡"] = 1652, ["🏃‍♂‍➡"] = 1651, ["👨‍🦯‍➡"] = 1690, ["👨‍🦼‍➡"] = 1691,
    ["👨‍🦽‍➡"] = 1692, ["👩‍🦯‍➡"] = 1716, ["👩‍🦼‍➡"] = 1717, ["👩‍🦽‍➡"] = 1718,
    ["🚶‍♀‍➡"] = 1765, ["🚶‍♂‍➡"] = 1764, ["🧎‍♀‍➡"] = 1789, ["🧎‍♂‍➡"] = 1788,
    ["🧑‍🦯‍➡"] = 1814, ["🧑‍🦼‍➡"] = 1815, ["🧑‍🦽‍➡"] = 1816,
}

return {ranges = ranges, groups = groups}
