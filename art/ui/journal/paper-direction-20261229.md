# 行军册纸绘与奶蛙眼睛

2026-12-29　用户认可了修正眼睛后的[营火样图](reference/campfire-approved.png)。这张图确定用笔、颜色和眼睛。下列十张图已依次重绘并接入，整套画面待用户审阅。原有[母版 v2](../../concepts/naiwa/naiwa-base-v2.png)仍决定身形和五官位置，职业装束固定。

## 看哪些细节

- 先看眼睛。浅橄榄绿要围住小而深的椭圆瞳孔，上缘稍亮，下缘略深。只留一点米白高光。眼球下方有很轻的赭色阴影。侧脸只画一只可见的眼，闭眼的职业保留眼睑线。
- 纸绘感来自棕墨轮廓的粗细、转折时收笔和水彩薄涂露出的底色。脸和肚子保持大块连续色面。盔甲用暖灰与短浅色折线，金饰用赭黄与橙色阴影。全画禁止皲皮，不叠做旧裂纹，不用镜面高光给全身塑形。
- 对照原图看装备、衣摆和小景物件，再在满员名册检查瞳孔和头饰是否分得开。书页右下角的守卫和事件人物同样遵循眼睛规范。保留原战斗全身画与装备图标。
- [图集裁切](../../../scripts/ui/journal_art.gd)以实图的透明间隔为准。导入后运行 [45 格边界检查](../../../tests/run_journal_art_tests.gd)，另看 1280 和 1920 宽度下的实际显示。参考图目录用 .gdignore 排除，游戏只加载正式画面。

## 在用画面

| 图 | 实际像素 | 用途 | 提示词顺序 |
|---|---:|---|---|
| [旅途小景](vignettes.png) | 1536 × 1024 | 旅途与胜负 | A + B + C + 01 |
| [事件插画](encounters.png) | 1536 × 1024 | 事件选择 | A + B + C + 02 |
| [遗物与金币](treasures.png) | 1619 × 972 | 14 件遗物和金币 | A + 03，再用 03b |
| [初始职业](company.png) | 1536 × 1024 | 5 人和行囊 | A + B + C + D + 04 |
| [同伴](companions.png) | 1536 × 1024 | 6 名同伴 | A + B + C + D + 05 |
| [专职](specialists.png) | 1536 × 1024 | 6 名专职 | A + B + C + D + 06 |
| [布阵册](journal.png) | 1672 × 941 | 布阵双页 | A + B + 07，再用 07b |
| [战斗草地](glade.png) | 1672 × 941 | 战场 | A + 08 |
| [旅途地图](trail.png) | 1672 × 941 | 地图节点下的风景 | A + 09 |
| [桌布](canvas.png) | 1672 × 941 | 通用衬底 | A + 10 |

## 内置 ImageGen 生成记录

每张首轮编辑均以营火样图为图一，以[上版](surface-revision-20261229.md)同名图片为图二。将表内字母段和数字段依次用空格连接。前六张输出透明背景，后四张输出不透明背景。03b 使用独立提示词，按营火样图和宝物图集的次序输入。07b 取旅途小景图集为图一，以 07 的摊页为图二，参考举旗奶蛙的三分之四侧脸。提示词中的画布尺寸与间距是生成目标，实际导入尺寸见表。

### A　墨线与设色

IMAGE ONE (single campfire illustration) is the exact APPROVED ART DIRECTION. IMAGE TWO is the EDIT TARGET. Redraw image TWO faithfully from scratch in the hand-painted style of image ONE. Take all composition, contents and object positions ONLY from image two. Only take the drawing style from image one. Result must look like another painting by the same illustrator in the same printed field journal. True TWO DIMENSIONAL pen-and-watercolor illustration. Fine expressive dark sepia dip-pen outlines, a subtle change of ink pressure and line weight at turns, confident tapered accents. Warm honey, indigo, brick red, ochre and sage with quiet creams. Broad clean, translucent watercolor washes with distinct brush-shaped shadow edges, two or three matte flat values and occasional fine light ink strokes only to turn a fold or leaf. Metals are flat warm grey or ochre with a short angular stroke of ivory. Spare, lovingly hand-inked details. Hand-authored shapes, NOT a digital filter. Absolutely NO airbrush, glossy modeling, dimensional bevels, shiny plastic, 3D, CGI, photorealism, specular streaks, dramatic gradients, realistic rendering or drop shadows. Strictly avoid surface cracks, scaly or wrinkled paint, faux weathering, scribbly distressed lines, grain filters, stippling, scratches, black speckles or patchy pigments. Neat continuous unbroken paint on EVERY object. No lettering, typography, legible words, numbers, labels, captions or watermarks.

### B　奶蛙与眼睛

Every character is EXACTLY the same butter-yellow Naiwa as the campfire reference. Important: match the ACTUAL EYES IN IMAGE ONE. Softly protruding slightly oval pale OLIVE GREEN eyes with a light celery upper wash and a deeper green crescent near the lower edge, clear small deep umber-black oval pupils surrounded by wide olive margins, just ONE tiny ivory catchlight at the upper left of each eye. Soft ochre contact shadow under each eye. The only softly rounded shading is on those eyes. A short thin brown mouth. No nose, no blush, no ears, no black button eyes, no white sclera, no anime or glassy eyes. Same little top of head that merges into broad pear body without a neck, cream belly, little cocoa brown hands and feet where visible. Preserve the original unique costume, colors, action, pose, perspective and mood for each individual.

### C　六格间距

TRANSPARENT RGBA game atlas. EXACTLY 6 isolated fully visible illustrated cutouts in 3 columns and 2 rows on a 1536 x 1024 landscape 3:2 canvas. Each occupies the middle 87 percent of one 512x512 square. Each has clear air on all sides, at least 24px transparent padding INSIDE each tile, no touching. Follow second image spacing. No panel edges, backgrounds, grid lines, captions or mockup. Preserve transparent negative space and all gaps.

### D　职业半身像

Preserve IMAGE TWO as the exact model sheet for pose and clothing. SIX separate close chest-up die-cut paper PORTRAIT stickers with even narrow ivory paper rims, a shallow curved base and complete accessories in frame. All look slightly to our left. Absolutely no scenes, little bodies, scenery, tents, map, or fire. Do not copy the knight's costume onto the other professions! Keep the very thin warm sepia drawing with luminous matte paper washes from image one, clean bold silhouettes easily distinguished at 64px. Avoid computer gradients, NO glossy metal, no gold specular 3D game icons.

### 01　旅途小景 · vignettes

Each miniature on its own organic island of painted ground, no pale sticker stroke around the scene. TOP LEFT exactly copy the approved campfire vignette from image 1 at small scale, holding a folded map, tent, fire, blue shield, daisies, gazing gently down at the map. TOP CENTER just the open blue treasure chest of coins with red drapery and pearls. TOP RIGHT same blue guard looking across at a castle through a brass spyglass, his shield on his back. BOTTOM LEFT blue guard indicating a wooden signpost at the fork, half side view. BOTTOM MIDDLE blue guard celebrating with orange flag on the mountain, eyes open happy smile. BOTTOM RIGHT heartbroken slumped blue guard in autumn leaves with lowered eyes, a broken flag spear and spare helmet. No extra characters. Keep the clear hand-painted lightness of image ONE.

### 02　事件插画 · encounters

Each miniature stands on its own irregular patch of grass and stones, no outer sticker outline. No armor on civilians. TOP LEFT green-capped merchant with little blue potion bottle at an orange striped stand, books, chest and coins. TOP MIDDLE stranded swordsman with red headband sitting on log with medic bandage and backpack, looking up to ask for help. TOP RIGHT green cap merchant at brass scales examines blue and gold shield through magnifier, light blue glass and small white reflection only, no third eye. BOTTOM LEFT blacksmith with ivory bandana and apron, hammering orange hot sword at anvil by forge. BOTTOM CENTER purple star mage with jade lamp over purple altar. BOTTOM RIGHT solitary supply wagon with pale cream cover, barrels, shield, flag and crates, no character. Do not draw the campfire scene or map anywhere on this sheet.

### 03　遗物与金币 · treasures

INVENTORY ONLY. 15 separate hand-inked heraldic objects on TRANSPARENT background, identical silhouettes, order, spacing and color coding to IMAGE TWO. Flat mustard gold with a little brown shadow wash and ivory edge light, internal lines describing craftsmanship. Saturated colors for readability at tiny sizes. Transparent 1600x960 PNG, exactly FIVE COLUMNS by THREE ROWS. Aligned icon centers, 320x320 square cells with minimum 22px clear transparent margin INSIDE all four edges of every tile. No object touching the next cell, no frames, no halos, no extra objects. ROW 1: a red sun pennant, green shield with gold star and laurel, golden lantern with green flame, red marching drum with two beaters, winged turquoise teardrop pendant with red cord. ROW 2: red doctor's bag with cream cross, purple sand hourglass, bronze wind chime with green strip, golden eagle coin, brown leather belt with brass buckle. ROW 3: crossed silver swords, purple wax seal with gold branch and chain, winged red boot, two hands cradling star shield, three golden coins with engraved leaves. Absolutely NO characters or camping scene. The soft matte painted colors and warm fine hand-drawn outlines of image one are vital.

### 03b　金色与反光修订

Repaint the fifteen icons in IMAGE TWO as ink drawings hand-tinted in watercolor from the same book as IMAGE ONE. A very visible change of style is required. Keep each identity, dominant colors, motif, count, position, order, scale and transparent margins of image TWO. Give them the slightly imperfect HAND DRAWN character of the camping objects in image ONE. Warm walnut pen outlines with thicker outer edge and thin inner lines, fluid tapering and slight hand wobble. Broad quiet matte watercolor areas and a few little brush marks. FLAT simplified illustrations with a two-value cel shadow and some thin brown ink accents only. Gold is a block of ochre yellow paper with ONE flat orange shadow on the lower edge. Absolutely no embossed, bevelled or glossy effects. No white specular reflections, glowing or computer gradients. No stipples, gritty old paint, speckles, distressed surface, flaking or craquelure. Preserve clean smooth paper washes. At 32px the silhouette and distinct heraldic symbols must be legible. NO person, camp, paper page, or background. Only objects. 5 columns x 3 rows of SEPARATE objects on TRANSPARENT PNG canvas 1600x960. Keep centers aligned and transparent gutters of at least 20px inside each 320x320 cell. First row red sun pennant, green star shield with laurels, gold lantern with green flame, drum with red leather and two sticks, wing pendant with teal jewel. Second row doctor's satchel with cross, hourglass, windchime, golden eagle medallion, brown belt. Third row crossed swords, purple seal and chain, winged boot, two hands cupping star shield, three gold coins. No text, no UI or grid lines.

### 04　初始职业 · company

First row left to right: silver and blue helmet guard with blue diamond shield and cape like image one, swordsman with tied red bandanna and little sword pin plus a red scarf, purple wizard hat and star-tipped wand. Second row: commander with ochre helmet red banner and red cloak, hooded green ranger with quiver and arrows, just one ochre leather backpack with straps and a rolled bedroll on top (no character in this tile).

### 05　同伴 · companions

First row left to right: red jewel on gold tiara and red cloak with a hero sword, bard with teal musical beret orange feather and lute, crescent moon circlet and silver crescent bell staff and lilac robe. Second row: three levitating turquoise crystals and blue coat with curved halberd, dark red hat with tassel holding a lantern and wine-red coat, star wand with star headband and navy cape. Reproduce all six unique silhouettes exactly.

### 06　专职 · specialists

First row: spearman with bronze helmet and red plume, turquoise headband with six-point magic seal and copper disc, purple occultist with triangle rune halo reading a spellbook. Second row: herbalist with sage green robe white cap and mortar & pestle, solemn lavender monk with CLOSED eyes and straight mouth praying and tiny horizontal dash on headband, golden uniform officer with a compass pin on hat and ribbon baton. Preserve these exact six costumes, no swapped hats or staffs.

### 07　布阵册 · journal

ONE widescreen full-bleed 16:9 top-down game background, an open horizontal journal. THE EXACT GEOMETRY OF IMAGE TWO IS REQUIRED. Do NOT enlarge or recompose. Preserve the restful ivory paper (faintly tactile smooth watercolor paper with no noisy texture), the four binding stitches on the crease exactly at 50%, the book almost touching the frame edges, layered page edges 7% from the top and 8% from the bottom, dark bottle green cloth under the book and corner leaves. LEFT PAGE ENTIRELY EMPTY, upper 52% of right page ENTIRELY EMPTY. On the LOWER RIGHT ONLY a delicately inked miniature with green hills, blue-grey ridges, pale clouds, birds, fir trees, river, tents with tiny flags and flickering fire. A single tiny Naiwa guard in PROFILE on a rock at FAR RIGHT looking left, like image two, with eye as in image one. Holding an orange banner, blue shield on back, blue plumed silver helmet, blue coat, big cream belly. Guard itself only 18 percent of canvas height. Everything from a small hand-drawn naturalist's travel picture book. Keep all scenery strictly within the original boundaries in image two, below and to the right. No map in hand, no seated guard. No writing anywhere.

### 07b　举旗守卫的眼睛与朝向

Replace just the flagbearer in the open book in IMAGE TWO with the little plump character lifting an orange flag from the BOTTOM MIDDLE of IMAGE ONE. Use FIRST image bottom middle as a precise model sheet. IMPORTANT: the SMALL ROUND GOLDEN YELLOW CREATURE has the silhouette of a single upright rounded PEAR, its face merging directly into its big tummy. Like a little round dumpling in a large silver helmet. No neck, no chin, no waist, no belt, no legs. Tiny cocoa-brown feet sticking directly out from under a big oval cream belly. Head and pot belly are one continuous yellow shape. Place him on the same rock in the lower right corner on the right-hand page. BOTH bulging light OLIVE GREEN eyes with small dark pupils visible; face in 3/4 looking toward the left. Happy like the reference. He has a silver helmet with a short blue crest, blue cape, a blue and gold shield, brown mitten hand holding an orange flag, exactly as in the bottom middle miniature. He should stay small, his feet at 77% canvas height and the helmet top at 57% canvas height. Preserve the open-book background of IMAGE TWO carefully: perfectly centered binding seam, perfectly empty left page and upper half of the right page, no text or symbols on the paper. Keep full width, border, margins, trees, mountains, tents, river and clouds intact. Same beautifully drawn fine brown pen contour lines, luminous clean watercolor washes, natural brush-shaped shadows, matte colors and tidy details as image one. NO scuffs, cracks, peeling paint, heavy grain, glossy 3D shading, human anatomy or long limbs. Output only the one seamless landscape-format 16:9 game background of image 2, no sticker borders or extra scenes.

### 08　战斗草地 · glade

One full bleed wide horizontal 16:9 game battle background. Keep the exact geometry and VALUES OF IMAGE TWO, a pale warm GOLDEN straw meadow with the horizon at only 21 percent down from the top, tiny river running at upper left side, little tents and watchtower and distant mountain castle, blue-grey peaks, pines, fine pale clouds and birds. Foliage and flowers in the extreme corners only. The foreground 78 percent remains perfectly EMPTY LEVEL open meadow for the game characters, softly tinted warm pale straw watercolor wash on clean smooth paper, with the few small ink sprigs at the edges as shown. No shadows or objects in meadow, no rings, boundary, path, rocks or obstacles across the central play space. Concentrate all ink detail into the upper strip and corners, with playful tiny hand-inked happy shapes and lightly overlapping washes. Preserve light values throughout. NO characters, no foreground camp or objects from the style reference, no border or page edge.

### 09　旅途地图 · trail

Full bleed 16:9 blank handmade ivory map background. Keep precisely image two's dimensions and composition including the very narrow forest green border peeking through at the edges and soft deckle paper outline. A few small painted olive leaves at upper corners, a nearly invisible faint little compass rose without letters. The center and upper 81% of the page stays completely blank relaxing pale cream smooth watercolor paper. Very subtle natural tooth only in the paper. NO additional decorations or markings in blank space, do NOT draw roads or a map or emblems. Bottom 16 percent only: a beautiful tiny hand-drawn illustrated panoramic decorative fringe with very fine varied sepia pen work, village, flag, river, bridge, little windmill, grassy hills, distant pale cool blue ridges, cream clouds, castle and trees in the exact original places. Flat illustrative washes and tapered small brown ink strokes under roofs and along ridges, like folk illustration. Soft colors less saturated than a foreground object. No figures or camping elements or page fold.

### 10　桌布 · canvas

Full bleed 16:9 horizontal game menu backdrop. Keep EXACTLY the composition, object placement and DEEP DARK BOTTLE GREEN overall value of image 2. A flat elegant dark evergreen cloth hand-painted with quiet even tones. Preserve the very faint staggered little three-leaf pattern, and the stitched double ochre seam at the very edge. Thin botanical sprigs, ferns, tiny gold flowers and oak leaves only in four corners. Partial ochre leather pouch and old brass compass pressed against the left outer edge, a delicate cream quill and three copper coins at the extreme right. Ink these objects by hand with confident playful sepia lines, subtle pen strokes for leaf veins, matt gouache and watercolor in subdued colors. Keep center 82% clear empty very dark green for usability, do not bring objects inward. Do not fill this area with cream paper. No frame outside the cloth. Absolutely NO character, tent, map, banner, book, paper, campfire, typography or interface.
