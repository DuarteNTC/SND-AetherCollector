--[=====[
[[SND Metadata]]
author: Duarte (built on the Fate Farming 3.2.6 framework)
version: 1.0.6
description: >-
  Aether Current collector. Walks (mounted, never flying) to every FIELD aether current of the
  expansion/zone you pick, attunes to it, and moves on.

  - Exact world positions for all 152 field currents (HW, SB, ShB, EW, DT) with wiki map coords + descriptions.

  - Skips currents you already have (reads the game's unlock state when available).

  - Nearest-first route, teleports to a closer aetheryte via Lifestream when that is faster.

  - Handles currents that need a straight-line approach or a jump.

  - Keeps going on foot when it can't mount (deep water), and teleports out of long swims to the aetheryte closest to the current.

  - Fights back when attacked (Wrath / RotationSolver / BossMod / BossModReborn) and dodges with BMR/VBM AI.

  - Prints a final report with map coordinates of anything it could not reach (usually story-locked).

  Quest-reward aether currents are NOT handled.
plugin_dependencies:
- vnavmesh
- Lifestream
- TextAdvance
configs:
  Expansion:
    description: Which expansion to collect. Ignored if Zone or Zone list is set.
    default: "Dawntrail"
    type: string
    is_choice: true
    choices: ["Heavensward", "Stormblood", "Shadowbringers", "Endwalker", "Dawntrail", "All expansions"]
  Zone:
    description: Pick a single zone, "Current zone", or leave on "All zones in expansion".
    default: "All zones in expansion"
    type: string
    is_choice: true
    choices: ["All zones in expansion", "Current zone", "Coerthas Western Highlands", "The Dravanian Forelands", "The Dravanian Hinterlands", "The Churning Mists", "The Sea of Clouds", "The Fringes", "The Peaks", "The Lochs", "The Ruby Sea", "Yanxia", "The Azim Steppe", "Lakeland", "Kholusia", "Amh Araeng", "Il Mheg", "The Rak'tika Greatwood", "The Tempest", "Labyrinthos", "Thavnair", "Garlemald", "Mare Lamentorum", "Ultima Thule", "Elpis", "Urqopacha", "Kozama'uka", "Yak T'el", "Shaaloani", "Heritage Found", "Living Memory"]
  Zone list:
    description: Optional. Comma-separated zone names (partial names OK, e.g. "kozama, yak"). Overrides Expansion and Zone.
    default: ""
    type: string
  Mount:
    description: Mount name, or "mount roulette".
    default: "mount roulette"
    type: string
  Fight back when attacked?:
    description: When a mob aggroes, dismount (if needed), kill it with your rotation plugin, then resume. If off (or no rotation plugin), the script just keeps riding.
    default: true
    type: boolean
  Rotation Plugin:
    description: Plugin used to fight mobs that aggro you.
    default: "Any"
    type: string
    is_choice: true
    choices: ["Any", "Wrath", "RotationSolver", "BossModReborn", "BossMod", "None"]
  BossMod preset:
    description: Only for BossMod/BossModReborn as rotation plugin - the autorotation preset name to activate in combat.
    default: ""
    type: string
  Dodging Plugin:
    default: "Any"
    type: string
    is_choice: true
    choices: ["Any", "BossModReborn", "BossMod", "None"]
  Use aetheryte teleports?:
    description: Teleport to a closer aetheryte (and Crystarium aethernet shortcut) when faster than riding.
    default: true
    type: boolean
  Teleport-only zones:
    description: Comma-separated zones split into gated sections (gatekeepers). There the script never rides between sections - it always teleports to the aetheryte nearest each current. All of that zone's aetherytes must be attuned.
    default: "Living Memory"
    type: string
  Return on death?:
    description: Accept the "return to home point" prompt when you die. If off, waits for a raise.
    default: true
    type: boolean
  Seconds before skipping a current:
    description: Give up on a current after this long (e.g. story-locked or unreachable). It is listed in the final report.
    default: 180
    type: int
    min: 30
    max: 900
    required: true
  Echo logs:
    default: "All"
    type: string
    is_choice: true
    choices: ["All", "Summary", "None"]
[[End Metadata]]
--]=====]
--[[
********************************************************************************
*                              Aether Currents                                 *
********************************************************************************
  Field currents only. Ground travel only (you can't fly until the zone is done).

  Data sources:
    - World positions / object ids: Questionable quest paths (WigglyCorp/WigglyQuest @23e623d),
      every dataId cross-checked against the EObj sheet.
    - Map coordinates + descriptions: ffxiv.consolegameswiki.com "<Zone> AC" pages.
      map.z = (worldY - TerritoryTypeTransient.OffsetZ) / 100 (verified on all 152).

  Requirements: "Divine Intervention" (HW MSQ) done, and at least one aetheryte attuned in each zone.
  Some currents are story-locked (Sea of Clouds, Hinterlands #3/#4, Azim Steppe #3, Thavnair #3/#4 ...):
  they will be skipped after the timeout and listed in the report.
]]

import("System.Numerics")

--#region Data

CharacterCondition = {
    dead = 2,
    mounted = 4,
    inCombat = 26,
    casting = 27,
    occupiedInEvent = 31,
    occupiedInQuestEvent = 32,
    occupied = 33,
    betweenAreas = 45,
    jumping48 = 48,
    jumping61 = 61,
    betweenAreasForDuty = 51,
    mounting57 = 57,
    mounting64 = 64,
    beingMoved = 70,
    flying = 77,
    swimming = 80,
    diving = 81
}

ExpansionCodes = {
    ["Heavensward"] = "HW",
    ["Stormblood"] = "SB",
    ["Shadowbringers"] = "ShB",
    ["Endwalker"] = "EW",
    ["Dawntrail"] = "DT"
}

AetherCurrentData = {
    { expansion = "HW", zoneName = "Coerthas Western Highlands", territoryId = 397, compFlgSetId = 1,
        questCurrents = { { aetherCurrentId = 2818048, questName = "Purple Flame, Purple Flame" }, { aetherCurrentId = 2818049, questName = "Bridge over Frozen Water" }, { aetherCurrentId = 2818050, questName = "Protecting What's Important" }, { aetherCurrentId = 2818051, questName = "Baby Steps" }, { aetherCurrentId = 2818052, questName = "For All the Nights to Come" } },
        currents = {
            { aetherCurrentId = 2818053, dataId = 2005536, position = Vector3(402.0293, 191.51587, 561.4252), map = { x = 30.6, y = 33.8, z = 1.4 }, desc = "On road north of Falcon's Nest." },
            { aetherCurrentId = 2818055, dataId = 2006187, position = Vector3(424.94836, 164.29382, -536.9192), map = { x = 31.1, y = 11.8, z = 1.1 }, desc = "Behind Gorgagne Mills, at the southwest corner of the stone platform the house rests on. (note: Formerly located on top of the house.)" },
            { aetherCurrentId = 2818057, dataId = 2006189, position = Vector3(-332.90613, 126.81775, -29.953552), map = { x = 15.9, y = 22.0, z = 0.7 }, desc = "Overlooking The Convictory." },
            { aetherCurrentId = 2818058, dataId = 2006190, position = Vector3(-660.15106, 135.51526, -376.63843), map = { x = 9.4, y = 15.0, z = 0.8 }, desc = "On the edge of a cliff." },
        } },
    { expansion = "HW", zoneName = "The Dravanian Forelands", territoryId = 398, compFlgSetId = 2,
        questCurrents = { { aetherCurrentId = 2818063, questName = "Mourn in Passing" }, { aetherCurrentId = 2818064, questName = "Some Bad News" }, { aetherCurrentId = 2818065, questName = "Natural Repellent" }, { aetherCurrentId = 2818066, questName = "Chocobo's Last Stand" }, { aetherCurrentId = 2818067, questName = "A Lesson in Humility" } },
        currents = {
            { aetherCurrentId = 2818068, dataId = 2006195, position = Vector3(765.0111, -15.85179, 289.082), approach = { type = "Interact", position = Vector3(801.90735, -19.788122, 311.75696), distance = 43.5 }, map = { x = 37.9, y = 28.4, z = 1.4 }, desc = "On top of the arched tree straight ahead after entering the zone" },
            { aetherCurrentId = 2818070, dataId = 2006197, position = Vector3(433.52405, -47.776062, -286.24402), map = { x = 31.3, y = 16.8, z = 1.1 }, desc = "In Whilom River just north of fork in river" },
            { aetherCurrentId = 2818074, dataId = 2006201, position = Vector3(-480.30823, -5.996826, -425.28424), map = { x = 13.0, y = 14.1, z = 1.5 }, desc = "In the cavern on Mourn" },
            { aetherCurrentId = 2818077, dataId = 2006204, position = Vector3(406.75964, -89.79938, 686.6101), map = { x = 30.7, y = 36.3, z = 0.7 }, desc = "In Loth ast Gnath just past the second door from the main entrance" },
        } },
    { expansion = "HW", zoneName = "The Dravanian Hinterlands", territoryId = 399, compFlgSetId = 3,
        questCurrents = { { aetherCurrentId = 2818078, questName = "Forbidden Knowledge" }, { aetherCurrentId = 2818079, questName = "Louder than Words" }, { aetherCurrentId = 2818080, questName = "Ebb and Aetherflow" }, { aetherCurrentId = 2818081, questName = "Taking Stock" }, { aetherCurrentId = 2818082, questName = "Saro Roggo's Common Life" } },
        currents = {
            { aetherCurrentId = 2818083, dataId = 2006205, position = Vector3(729.21326, 134.93542, 150.89636), map = { x = 37.2, y = 25.6, z = 1.0 }, desc = "Entrance to area from main quest" },
            { aetherCurrentId = 2818086, dataId = 2006208, position = Vector3(98.89368, 73.07532, -174.36487), map = { x = 24.6, y = 19.1, z = 0.4 }, desc = "Across the bridge east of Bigwest Shortstop settlement" },
            { aetherCurrentId = 2818088, dataId = 2006210, position = Vector3(-487.48004, 144.64026, -285.359), map = { x = 12.8, y = 16.9, z = 1.1 }, desc = "Entrance to The Answering Quarter" },
            { aetherCurrentId = 2818092, dataId = 2006214, position = Vector3(-452.38422, 138.10938, 678.18713), map = { x = 13.5, y = 36.2, z = 1.0 }, desc = "In the caverns by Matoya's Cave" },
        } },
    { expansion = "HW", zoneName = "The Churning Mists", territoryId = 400, compFlgSetId = 4,
        questCurrents = { { aetherCurrentId = 2818093, questName = "Into the Aery" }, { aetherCurrentId = 2818094, questName = "The Bathing Bully" }, { aetherCurrentId = 2818095, questName = "Road Kill" }, { aetherCurrentId = 2818096, questName = "The Unceasing Gardener" }, { aetherCurrentId = 2818097, questName = "Waiting to Inhale" } },
        currents = {
            { aetherCurrentId = 2818099, dataId = 2006216, position = Vector3(421.1642, -43.05859, 661.7684), map = { x = 31.0, y = 35.8, z = 0.4 }, desc = "Leave Moghome via the east tunnel and climb the rocky ramp on the east side of the cavern." },
            { aetherCurrentId = 2818100, dataId = 2006217, position = Vector3(-93.7973, -6.7597656, 223.83447), stopDistance = 5.0, approach = { type = "AcceptQuest", position = Vector3(-79.88104, -8.844478, 206.22559), distance = 22.5 }, map = { x = 20.7, y = 27.1, z = 0.7 }, desc = "In Asah" },
            { aetherCurrentId = 2818101, dataId = 2006218, position = Vector3(-775.26514, 123.73535, 243.70178), approach = { type = "WalkTo", position = Vector3(-718.6387, 83.7983, 241.97528), distance = 69.3 }, map = { x = 7.1, y = 27.5, z = 2.0 }, desc = "At the top of the palace in Zenith." },
            { aetherCurrentId = 2818107, dataId = 2006224, position = Vector3(340.01672, -25.375793, -130.54095), map = { x = 29.4, y = 20.0, z = 0.6 }, desc = "On path leading to Monsterie" },
        } },
    { expansion = "HW", zoneName = "The Sea of Clouds", territoryId = 401, compFlgSetId = 5,
        questCurrents = { { aetherCurrentId = 2818108, questName = "Bolt, Chain, and Island" }, { aetherCurrentId = 2818109, questName = "Clipped Wings" }, { aetherCurrentId = 2818110, questName = "Search and Rescue" }, { aetherCurrentId = 2818111, questName = "Sleepless in Ok' Zundu" }, { aetherCurrentId = 2818112, questName = "Flying the Nest" } },
        currents = {
            { aetherCurrentId = 2818116, dataId = 2006228, position = Vector3(-747.097, -57.09793, 163.8361), approach = { type = "AcceptQuest", position = Vector3(-805.53906, -57.828876, 157.64087), distance = 58.8 }, map = { x = 7.6, y = 25.9, z = 1.8 }, desc = "after Familiar Faces, right when you get off the airship on the main quest" },
            { aetherCurrentId = 2818117, dataId = 2006229, position = Vector3(-759.4263, -9.201294, -110.85681), disableNavmesh = true, approach = { type = "Jump", position = Vector3(-756.4804, -13.877342, -121.33485), distance = 11.8, jumpTo = Vector3(-759.4263, -9.201294, -110.85681) }, map = { x = 7.4, y = 20.4, z = 2.3 }, desc = "after Familiar Faces, right before the entrance to Ok' Zundu" },
            { aetherCurrentId = 2818119, dataId = 2006231, position = Vector3(-180.34644, -14.938599, -543.1144), map = { x = 19.0, y = 11.7, z = 2.3 }, desc = "after Familiar Faces, next to Cid's Airship" },
            { aetherCurrentId = 2818122, dataId = 2006234, position = Vector3(-564.8127, -36.68513, -349.0807), approach = { type = "Interact", position = Vector3(-538.0178, -37.04666, -392.0501), distance = 50.6 }, map = { x = 11.3, y = 15.6, z = 2.0 }, desc = "after Familiar Faces, up the stairs behind Vanu chieftain Sonu Vanu, and in the back" },
        } },
    { expansion = "HW", zoneName = "Azys Lla", territoryId = 402, compFlgSetId = 6,
        questCurrents = { { aetherCurrentId = 2818123, questName = "Fetters of Lament" }, { aetherCurrentId = 2818124, questName = "Systematic Exploration" }, { aetherCurrentId = 2818125, questName = "In Node We Trust" }, { aetherCurrentId = 2818126, questName = "Chimerical Maintenance" }, { aetherCurrentId = 2818127, questName = "Close Encounters of the VIth Kind" } },
        currents = {
        } },
    { expansion = "SB", zoneName = "The Fringes", territoryId = 612, compFlgSetId = 7,
        questCurrents = { { aetherCurrentId = 2818128, questName = "The Silence of the Gods" }, { aetherCurrentId = 2818129, questName = "Magiteknical Failure" }, { aetherCurrentId = 2818130, questName = "The Hidden Truth" }, { aetherCurrentId = 2818131, questName = "Unexpected Guests" }, { aetherCurrentId = 2818132, questName = "Eyes Bigger than Her Stomach" } },
        currents = {
            { aetherCurrentId = 2818133, dataId = 2007965, position = Vector3(-487.26636, 76.70703, -249.56134), map = { x = 11.7, y = 16.5, z = 0.6 }, desc = "Under the bridge" },
            { aetherCurrentId = 2818135, dataId = 2007967, position = Vector3(155.84033, 53.3302, -499.44305), map = { x = 24.6, y = 11.5, z = 0.4 }, desc = "On a rock by the path" },
            { aetherCurrentId = 2818139, dataId = 2007971, position = Vector3(322.59094, 88.97534, 10.513428), map = { x = 28.0, y = 21.7, z = 0.8 }, desc = "On a cliff overlooking the village" },
            { aetherCurrentId = 2818140, dataId = 2007972, position = Vector3(743.00745, 180.98718, -214.06885), map = { x = 36.4, y = 17.2, z = 1.7 }, desc = "On a ledge below the path leading up" },
        } },
    { expansion = "SB", zoneName = "The Peaks", territoryId = 620, compFlgSetId = 9,
        questCurrents = { { aetherCurrentId = 2818143, questName = "Liberty or Death" }, { aetherCurrentId = 2818144, questName = "Saint Sayer" }, { aetherCurrentId = 2818145, questName = "Out of Sight" }, { aetherCurrentId = 2818146, questName = "A Hunger for Trade" }, { aetherCurrentId = 2818147, questName = "Closing Up Shop" } },
        currents = {
            { aetherCurrentId = 2818149, dataId = 2007976, position = Vector3(202.86865, 133.89783, -753.1395), map = { x = 25.6, y = 6.4, z = 0.9 }, desc = "Starting at Ala Gannha go NW up two inclines, follow this path straight to the coordinates." },
            { aetherCurrentId = 2818151, dataId = 2007978, position = Vector3(-271.2597, 157.91565, -280.2625), map = { x = 16.1, y = 15.9, z = 1.1 }, desc = "Find the stairs at (15.8, 14.2) go 2/3 of the way up and go left." },
            { aetherCurrentId = 2818154, dataId = 2007981, position = Vector3(-485.22168, 304.46313, 247.39441), approach = { type = "Combat", position = Vector3(-460.92932, 295.58252, 256.0005), distance = 27.3 }, map = { x = 11.8, y = 26.5, z = 2.6 }, desc = "Edge of a cliff" },
            { aetherCurrentId = 2818157, dataId = 2007984, position = Vector3(146.6239, 303.7307, 460.80713), map = { x = 24.4, y = 30.7, z = 2.6 }, desc = "Edge of a small cliff" },
        } },
    { expansion = "SB", zoneName = "The Lochs", territoryId = 621, compFlgSetId = 11,
        questCurrents = { { aetherCurrentId = 2818158, questName = "Stormblood" }, { aetherCurrentId = 2818159, questName = "It's a Zu Out There" }, { aetherCurrentId = 2818160, questName = "A Rite to Rest" }, { aetherCurrentId = 2818161, questName = "If I Were a Fish" }, { aetherCurrentId = 2818162, questName = "Are They Ill-tempered" } },
        currents = {
            { aetherCurrentId = 2818165, dataId = 2007987, position = Vector3(-380.2091, 10.055664, 16.891724), map = { x = 13.9, y = 21.8, z = 0.1 }, desc = "On a small rock next to a cliff, short way north from the main road." },
            { aetherCurrentId = 2818170, dataId = 2007992, position = Vector3(109.60547, 41.97754, 788.63196), approach = { type = "AcceptQuest", position = Vector3(66.544556, 45.410225, 766.47595), distance = 48.5, stopDistance = 5.0 }, map = { x = 23.7, y = 37.3, z = 0.4 }, desc = "Edge of a cliff behind Sali Monastery." },
            { aetherCurrentId = 2818171, dataId = 2007993, position = Vector3(261.5243, 78.3855, 69.93213), map = { x = 26.7, y = 22.9, z = 0.8 }, desc = "At the edge of the podium overlooking the way in." },
            { aetherCurrentId = 2818172, dataId = 2007994, position = Vector3(683.40576, 69.99304, 521.1719), map = { x = 35.2, y = 31.9, z = 0.7 }, desc = "Next to one of the Gatekeeper map markers." },
        } },
    { expansion = "SB", zoneName = "The Ruby Sea", territoryId = 613, compFlgSetId = 8,
        questCurrents = { { aetherCurrentId = 2818173, questName = "Tide Goes in, Imperials Go Out" }, { aetherCurrentId = 2818174, questName = "The Price of Betrayal" }, { aetherCurrentId = 2818175, questName = "Pulling Double Booty" }, { aetherCurrentId = 2818176, questName = "The Sword in the Stone" }, { aetherCurrentId = 2818177, questName = "The Palace of Lost Souls" } },
        currents = {
            { aetherCurrentId = 2818178, dataId = 2007995, position = Vector3(423.54468, 15.823547, 801.541), approach = { type = "AcceptQuest", position = Vector3(464.5609, 30.21226, 791.53125), distance = 44.6 }, map = { x = 30.0, y = 37.5, z = 0.2 }, desc = "Southwest of Sakazuki" },
            { aetherCurrentId = 2818182, dataId = 2007999, position = Vector3(21.286316, 24.002441, -623.621), approach = { type = "Jump", position = Vector3(20.867485, 25.111027, -634.323), distance = 10.8, jumpTo = Vector3(20.556915, 26.25455, -633.04), stopDistance = 0.25 }, map = { x = 21.9, y = 9.0, z = 0.3 }, desc = "On roof of hut" },
            { aetherCurrentId = 2818185, dataId = 2008002, position = Vector3(694.7584, 1.9073486, -53.48291), map = { x = 35.4, y = 20.4, z = 0.0 }, desc = "Below cliff next to a tree" },
            { aetherCurrentId = 2818187, dataId = 2008004, position = Vector3(-805.7832, 36.575806, 235.18726), map = { x = 5.4, y = 26.2, z = 0.4 }, desc = "On The Isle of Zekki, swim to an underwater cave at (12.2, 25.3, -1.1)" },
        } },
    { expansion = "SB", zoneName = "Yanxia", territoryId = 614, compFlgSetId = 10,
        questCurrents = { { aetherCurrentId = 2818188, questName = "All the Little Angels" }, { aetherCurrentId = 2818189, questName = "Something Smells" }, { aetherCurrentId = 2818190, questName = "Fly, My Pretties" }, { aetherCurrentId = 2818191, questName = "Whacking Day" }, { aetherCurrentId = 2818192, questName = "Wolves and Weeds" } },
        currents = {
            { aetherCurrentId = 2818195, dataId = 2008007, position = Vector3(497.27625, 16.342407, 402.48718), approach = { type = "Interact", position = Vector3(529.56433, 19.872318, 350.24023), distance = 61.5 }, map = { x = 31.5, y = 29.6, z = 0.2 }, desc = "On ledge of rock" },
            { aetherCurrentId = 2818196, dataId = 2008008, position = Vector3(163.5614, 144.60962, -11.917358), approach = { type = "Interact", position = Vector3(208.8197, 141.52237, -28.82434), distance = 48.4 }, map = { x = 24.8, y = 21.3, z = 1.5 }, desc = "Climb to top of cliff in Namai" },
            { aetherCurrentId = 2818199, dataId = 2008011, position = Vector3(457.51123, 32.36438, 822.4154), approach = { type = "AcceptQuest", position = Vector3(455.95483, 29.324865, 759.6703), distance = 62.8 }, map = { x = 30.7, y = 38.0, z = 0.3 }, desc = "Edge of cliff, south end of Castrum Fluminis" },
            { aetherCurrentId = 2818201, dataId = 2008013, position = Vector3(-97.428955, 13.260071, 563.714), map = { x = 19.5, y = 32.8, z = 0.2 }, desc = "Western edge of broken bridge" },
        } },
    { expansion = "SB", zoneName = "The Azim Steppe", territoryId = 622, compFlgSetId = 12,
        questCurrents = { { aetherCurrentId = 2818203, questName = "Glory to the Khagan" }, { aetherCurrentId = 2818204, questName = "Words Are Very Unnecessary" }, { aetherCurrentId = 2818205, questName = "Sheep Snatcher" }, { aetherCurrentId = 2818206, questName = "Forty Years and Counting" }, { aetherCurrentId = 2818207, questName = "Mauci of the Seven Worries" } },
        currents = {
            { aetherCurrentId = 2818208, dataId = 2008015, position = Vector3(570.27527, -19.516357, 438.16272), map = { x = 32.9, y = 30.3, z = -0.2 }, desc = "Just outside Reunion southern entrance" },
            { aetherCurrentId = 2818210, dataId = 2008017, position = Vector3(231.98291, 93.36987, -515.8008), map = { x = 26.1, y = 11.2, z = 0.9 }, desc = "Climb up cliff side and fall to lower ledge" },
            { aetherCurrentId = 2818212, dataId = 2008019, position = Vector3(105.607666, 116.01428, -49.69867), map = { x = 23.6, y = 20.5, z = 1.2 }, desc = "Edge of The Dawn Throne (available after The Children of Azim)" },
            { aetherCurrentId = 2818215, dataId = 2008022, position = Vector3(-693.8301, 7.263198, 658.8989), approach = { type = "AcceptQuest", position = Vector3(-705.50085, 6.554513, 613.1837), distance = 47.2 }, map = { x = 7.6, y = 34.7, z = 0.1 }, desc = "Southern edge of map" },
        } },
    { expansion = "ShB", zoneName = "Lakeland", territoryId = 813, compFlgSetId = 13,
        questCurrents = { { aetherCurrentId = 2818218, questName = "Logistics of War" }, { aetherCurrentId = 2818219, questName = " A Jobb Well Done" }, { aetherCurrentId = 2818220, questName = " Imperative Repairs" }, { aetherCurrentId = 2818221, questName = " The Astute Amaro" }, { aetherCurrentId = 2818222, questName = " An Unreasonable Request" } },
        currents = {
            { aetherCurrentId = 2818223, dataId = 2010024, position = Vector3(554.2534, 17.92926, 352.1018), aetheryteShortcut = "Crystarium", aethernetShortcut = { "[Crystarium] Aetheryte Plaza", "[Crystarium] Tessellation (Lakeland)" }, map = { x = 32.6, y = 28.5, z = 0.2 }, desc = "Atop a flight of stairs at The Accensor Gate" },
            { aetherCurrentId = 2818227, dataId = 2010028, position = Vector3(613.24475, 24.002441, -231.15894), approach = { type = "WalkTo", position = Vector3(601.42426, 23.210327, -223.36815), distance = 14.2 }, map = { x = 33.8, y = 16.9, z = 0.3 }, desc = "On the small rocky ledge, bit east of the road fork." },
            { aetherCurrentId = 2818230, dataId = 2010031, position = Vector3(-149.82837, 15.27417, -102.49487), map = { x = 18.5, y = 19.4, z = 0.2 }, desc = "On the second floor of the tower structure." },
            { aetherCurrentId = 2818231, dataId = 2010032, position = Vector3(-619.6537, 51.499146, -199.11499), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(-628.89685, 52.60457, -190.31772), distance = 12.8, disableNavmesh = true }, map = { x = 9.1, y = 17.5, z = 0.5 }, desc = "On the castle wall. Northwest and below from the Amarokeep." },
        } },
    { expansion = "ShB", zoneName = "Kholusia", territoryId = 814, compFlgSetId = 16,
        questCurrents = { { aetherCurrentId = 2818233, questName = "Extinguishing the Last Light" }, { aetherCurrentId = 2818234, questName = " A Plankless Task" }, { aetherCurrentId = 2818235, questName = " Village of Woe" }, { aetherCurrentId = 2818236, questName = " Fugitive of Fear" }, { aetherCurrentId = 2818237, questName = " A Disagreeable Dwarf" } },
        currents = {
            { aetherCurrentId = 2818238, dataId = 2010034, position = Vector3(650.5377, 0.3508911, 556.38965), approach = { type = "WalkTo", position = Vector3(639.3296, 0.52189386, 533.5061), distance = 25.5 }, map = { x = 34.5, y = 32.6, z = 0.0 }, desc = "End of a pier along the coast, next to a boat" },
            { aetherCurrentId = 2818242, dataId = 2010038, position = Vector3(-651.1788, -0.015319824, 588.4031), approach = { type = "Interact", position = Vector3(-638.11707, 0.2956289, 571.5265), distance = 21.3, stopDistance = 7.0 }, map = { x = 8.5, y = 33.3, z = -0.0 }, desc = "On the shoreline, next to a rock" },
            { aetherCurrentId = 2818245, dataId = 2010041, position = Vector3(623.7429, 285.93872, -555.26056), approach = { type = "Interact", position = Vector3(611.9325, 278.146, -512.4437), distance = 45.1 }, map = { x = 34.0, y = 10.4, z = 2.9 }, desc = "Right in front of the entrance to The Duergar's Tewel, on a hill." },
            { aetherCurrentId = 2818246, dataId = 2010042, position = Vector3(-62.912964, 345.11328, -16.556091), map = { x = 20.2, y = 21.2, z = 3.5 }, desc = "On top of a rock mound, southwest of the road fork." },
        } },
    { expansion = "ShB", zoneName = "Amh Araeng", territoryId = 815, compFlgSetId = 14,
        questCurrents = { { aetherCurrentId = 2818248, questName = "A Fresh Start" }, { aetherCurrentId = 2818249, questName = " Work to Live or Live to Work" }, { aetherCurrentId = 2818250, questName = " Scavengers Assemble" }, { aetherCurrentId = 2818251, questName = " Charmless Man" }, { aetherCurrentId = 2818252, questName = " A Vein Pursuit" } },
        currents = {
            { aetherCurrentId = 2818253, dataId = 2010044, position = Vector3(446.0669, -60.56305, -523.7049), map = { x = 30.4, y = 11.0, z = 0.6 }, desc = "North of bridge when entering from The Crystarium" },
            { aetherCurrentId = 2818256, dataId = 2010047, position = Vector3(344.6554, -66.54462, 538.9332), map = { x = 28.4, y = 32.3, z = 0.5 }, desc = "The Derrick, directly south from The Inn at Journey's Head" },
            { aetherCurrentId = 2818259, dataId = 2010050, position = Vector3(-343.80103, 46.98242, -235.43152), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(-341.64484, 46.191288, -244.7952), distance = 9.6 }, map = { x = 14.6, y = 16.8, z = 1.6 }, desc = "On the railroad track, east of Twine" },
            { aetherCurrentId = 2818261, dataId = 2010052, position = Vector3(158.804, -61.09476, 674.8915), approach = { type = "Interact", position = Vector3(138.96387, -77.836365, 621.3627), distance = 59.5 }, map = { x = 24.7, y = 35.0, z = 0.6 }, desc = "On the round platform in the center of The Pristine Palace of Amh Malik" },
        } },
    { expansion = "ShB", zoneName = "Il Mheg", territoryId = 816, compFlgSetId = 15,
        questCurrents = { { aetherCurrentId = 2818263, questName = "Acht-la Ormh Inn" }, { aetherCurrentId = 2818264, questName = " The Forbidden Lran" }, { aetherCurrentId = 2818265, questName = " Delightful Decorations" }, { aetherCurrentId = 2818266, questName = " The Path to Popularity" }, { aetherCurrentId = 2818267, questName = " A New Amaro" } },
        currents = {
            { aetherCurrentId = 2818270, dataId = 2010056, position = Vector3(-231.4141, 4.701926, 160.8437), map = { x = 16.9, y = 24.7, z = 0.0 }, desc = "The roof of a sunken house" },
            { aetherCurrentId = 2818273, dataId = 2010059, position = Vector3(12.832764, 110.73462, -851.25507), disableNavmesh = true, approach = { type = "Jump", position = Vector3(21.853422, 111.3742, -847.6101), distance = 9.8, jumpTo = Vector3(18.00289, 111.8963, -847.90894), jumpDelaySeconds = 0.1 }, map = { x = 21.8, y = 4.5, z = 1.1 }, desc = "Up a staircase of mushrooms in Pla Enni" },
            { aetherCurrentId = 2818276, dataId = 2010062, position = Vector3(432.45593, 90.440186, -770.4128), map = { x = 30.2, y = 6.1, z = 0.9 }, desc = "Just northeast of the Wolekdorf Aetheryte" },
            { aetherCurrentId = 2818277, dataId = 2010063, position = Vector3(-9.018127, 89.28052, -247.66925), map = { x = 21.3, y = 16.5, z = 0.9 }, desc = "Platform on the stairs towards Lyhe Ghiah" },
        } },
    { expansion = "ShB", zoneName = "The Rak'tika Greatwood", territoryId = 817, compFlgSetId = 17,
        questCurrents = { { aetherCurrentId = 2818278, questName = "The Burden of Knowledge" }, { aetherCurrentId = 2818279, questName = " What We Do for Family" }, { aetherCurrentId = 2818280, questName = " The Great Deceiver" }, { aetherCurrentId = 2818281, questName = " Suit Up" }, { aetherCurrentId = 2818282, questName = " Stand on Ceremony" } },
        currents = {
            { aetherCurrentId = 2818283, dataId = 2010064, position = Vector3(-405.9548, 7.1691, 506.5442), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(-398.71173, 6.5935116, 505.39233), distance = 7.4, disableNavmesh = true }, map = { x = 13.4, y = 31.6, z = 0.1 }, desc = "North edge of the ruins of Fort Gohn" },
            { aetherCurrentId = 2818285, dataId = 2010066, position = Vector3(-141.58856, -0.9003296, 49.759644), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(-138.85619, -3.036951, 54.482983), distance = 5.9 }, map = { x = 18.7, y = 22.5, z = -0.0 }, desc = "On rock near the end of the Rotzatl River" },
            { aetherCurrentId = 2818288, dataId = 2010069, position = Vector3(338.6129, 24.12439, 203.17383), approach = { type = "WalkTo", position = Vector3(334.33804, 23.86952, 271.9542), distance = 68.9, disableNavmesh = true }, map = { x = 28.3, y = 25.6, z = 0.2 }, desc = "On top of a cliff overseeing the blue petal path between Slitherbough and Fanow" },
            { aetherCurrentId = 2818292, dataId = 2010073, position = Vector3(681.1168, -39.2005, -262.77563), map = { x = 35.1, y = 16.2, z = -0.4 }, desc = "North-eastern edge of the cliff" },
        } },
    { expansion = "ShB", zoneName = "The Tempest", territoryId = 818, compFlgSetId = 18,
        questCurrents = { { aetherCurrentId = 2818293, questName = "A Greater Purpose" }, { aetherCurrentId = 2818294, questName = " Koal of the Cups" }, { aetherCurrentId = 2818295, questName = " Responsible Creation" }, { aetherCurrentId = 2818296, questName = " Debate and Discourse" }, { aetherCurrentId = 2818297, questName = " Community Cohesion" } },
        currents = {
            { aetherCurrentId = 2818298, dataId = 2010074, position = Vector3(358.20544, 396.536, -715.90753), map = { x = 28.7, y = 7.2, z = -1.5 }, desc = "Between rock ledges beneath the pillar southeast of the Kholusia map transition" },
            { aetherCurrentId = 2818300, dataId = 2010076, position = Vector3(50.18689, 380.0868, -512.0775), map = { x = 22.5, y = 11.2, z = -1.7 }, desc = "Near a rock formation north of the Walls of the Forgotten" },
            { aetherCurrentId = 2818303, dataId = 2010079, position = Vector3(339.1012, 298.6953, -280.01837), map = { x = 28.3, y = 15.9, z = -2.5 }, desc = "Underground path starts at (31.5, 16.2, -2.0)" },
            { aetherCurrentId = 2818307, dataId = 2010083, position = Vector3(-774.25806, 63.1875, -97.73407), map = { x = 6.0, y = 19.5, z = -4.8 }, desc = "On edge of cliff overlooking Amaurot." },
        } },
    { expansion = "EW", zoneName = "Labyrinthos", territoryId = 956, compFlgSetId = 20,
        questCurrents = { { aetherCurrentId = 2818309, questName = "Bonds of Adamant(ite)" }, { aetherCurrentId = 2818310, questName = " Lost Little Troll" }, { aetherCurrentId = 2818311, questName = " The Lad in Labyrinthos" }, { aetherCurrentId = 2818312, questName = " Gleaner's Wish" }, { aetherCurrentId = 2818313, questName = " Let the Good Times Troll" } },
        currents = {
            { aetherCurrentId = 2818314, dataId = 2011980, position = Vector3(346.51697, 209.3385, -767.7577), map = { x = 28.4, y = 6.1, z = 4.3 }, desc = "Atop the cliff next to the tower Mistloom" },
            { aetherCurrentId = 2818315, dataId = 2011981, position = Vector3(748.53125, 106.7063, 66.75818), map = { x = 36.5, y = 22.8, z = 3.3 }, desc = "In mineshaft, take the first tunnel on the left. It is on the ledge. The Thirty-third Facet" },
            { aetherCurrentId = 2818316, dataId = 2011985, position = Vector3(-547.7532, -18.051514, 661.86), approach = { type = "WalkTo", position = Vector3(-596.4733, -22.860794, 666.64417), distance = 49.2, comment = "Avoids aggro + possible navmesh issue" }, map = { x = 10.5, y = 34.8, z = 2.1 }, desc = "On a ledge that looks over a tower, northwest of Logistikon Gamma" },
            { aetherCurrentId = 2818317, dataId = 2011986, position = Vector3(-128.06903, -20.523438, 676.7223), disableNavmesh = true, approach = { type = "Jump", position = Vector3(-120.48093, -21.96263, 685.2332), distance = 11.5, jumpTo = Vector3(-124.55376, -19.659834, 686.864), jumpStopDistance = 0.5, jumpDelaySeconds = 0.25, disableNavmesh = true }, map = { x = 18.9, y = 35.0, z = 2.0 }, desc = "On some grass covered rock, west of Kokkol's Forge" },
        } },
    { expansion = "EW", zoneName = "Thavnair", territoryId = 957, compFlgSetId = 21,
        questCurrents = { { aetherCurrentId = 2818324, questName = "Simple Pleasures" }, { aetherCurrentId = 2818325, questName = " Alchemist or Dancer" }, { aetherCurrentId = 2818326, questName = " Steppe Child" }, { aetherCurrentId = 2818327, questName = " Radiant Patrol" }, { aetherCurrentId = 2818328, questName = " Curing What Ails" } },
        currents = {
            { aetherCurrentId = 2818329, dataId = 2011990, position = Vector3(-176.10437, 21.530457, 537.8346), map = { x = 18.0, y = 32.3, z = 0.2 }, desc = "On ledge next to large rock. Southwest of Akyaali" },
            { aetherCurrentId = 2818330, dataId = 2011991, position = Vector3(-49.271423, 94.0719, -710.7805), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(-78.47051, 99.96379, -711.17303), distance = 29.8 }, map = { x = 20.5, y = 7.3, z = 1.0 }, desc = "On a quarried ledge that is accessed from the Left (Giantsgall Grounds)" },
            { aetherCurrentId = 2818331, dataId = 2011995, position = Vector3(118.45581, 4.92865, -343.89258), map = { x = 23.9, y = 14.6, z = 0.1 }, desc = "After Beyond the Depths of Despair in water at Pavana's Remorse" },
            { aetherCurrentId = 2818332, dataId = 2011996, position = Vector3(550.01135, 25.467285, -159.1059), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(543.0377, 15.147404, -147.8739), distance = 16.8 }, map = { x = 32.5, y = 18.3, z = 0.3 }, desc = "After Beyond the Depths of Despair Southeast of Palaka's Stand on some rocks" },
        } },
    { expansion = "EW", zoneName = "Garlemald", territoryId = 958, compFlgSetId = 22,
        questCurrents = { { aetherCurrentId = 2818339, questName = "Gateway of the Gods" }, { aetherCurrentId = 2818340, questName = " Best Delivered Cold" }, { aetherCurrentId = 2818341, questName = " In Pursuit of Power" }, { aetherCurrentId = 2818342, questName = " Children Are Our Future" }, { aetherCurrentId = 2818343, questName = " Stranded at the Station" } },
        currents = {
            { aetherCurrentId = 2818344, dataId = 2012000, position = Vector3(-184.22223, 31.937134, 423.6056), stopDistance = 5.0, disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(-210.6673, 15.799101, 451.78333), distance = 41.9 }, map = { x = 17.8, y = 30.0, z = 0.5 }, desc = "On top of right rock outcropping east of Camp Broken Glass" },
            { aetherCurrentId = 2818345, dataId = 2012001, position = Vector3(194.81189, -12.863403, 644.28174), map = { x = 25.4, y = 34.4, z = 0.1 }, desc = "In the ravine next to the East of the Tapper's Den" },
            { aetherCurrentId = 2818349, dataId = 2012005, position = Vector3(382.1621, 25.894531, -482.20038), approach = { type = "Interact", position = Vector3(381.64343, 25.986084, -503.19678), distance = 21.0, mount = true, comment = "Map" }, map = { x = 29.2, y = 11.8, z = 0.5 }, desc = "Up the ramp to a Pedestrian sitting area. South-West of Forum Solius" },
            { aetherCurrentId = 2818350, dataId = 2012006, position = Vector3(-602.04474, 34.286987, -325.85645), map = { x = 9.4, y = 15.0, z = 0.5 }, desc = "Behind a tree that is west of Forum Patens" },
        } },
    { expansion = "EW", zoneName = "Mare Lamentorum", territoryId = 959, compFlgSetId = 23,
        questCurrents = { { aetherCurrentId = 2818354, questName = "Heart of the Matter" }, { aetherCurrentId = 2818355, questName = " True Carrot Crimes" }, { aetherCurrentId = 2818356, questName = " Carrots: It's What's for Dinner" }, { aetherCurrentId = 2818357, questName = " Alluring Allag" }, { aetherCurrentId = 2818358, questName = " Name That Way" } },
        currents = {
            { aetherCurrentId = 2818359, dataId = 2012010, position = Vector3(42.58789, 124.01001, -167.04059), map = { x = 22.4, y = 18.2, z = 1.2 }, desc = "Head northwest from Lovingway's Darlings. It is on top of the cavern that leads into Bestways Burrow" },
            { aetherCurrentId = 2818360, dataId = 2012011, position = Vector3(-482.7497, -154.95538, -595.72754), map = { x = 11.8, y = 9.6, z = -1.5 }, desc = "The middle of The Carrotorium on raised platform. Stairs to the west." },
            { aetherCurrentId = 2818361, dataId = 2012012, position = Vector3(316.39575, -154.98596, -595.5444), stopDistance = 3.0, approach = { type = "Jump", position = Vector3(304.50522, -144.0, -558.8681), distance = 40.1, jumpTo = Vector3(315.84082, -156.2339, -577.15063), jumpStopDistance = 5.0 }, map = { x = 27.8, y = 9.6, z = -1.5 }, desc = "Directly on the left and on the middle platform as you enter the Greatest Endsvale" },
            { aetherCurrentId = 2818362, dataId = 2012013, position = Vector3(29.1046, -47.739, -550.4077), map = { x = 22.1, y = 10.5, z = -0.5 }, desc = "Next to the large sphere on the second floor of Bestways Burrow" },
        } },
    { expansion = "EW", zoneName = "Ultima Thule", territoryId = 960, compFlgSetId = 25,
        questCurrents = { { aetherCurrentId = 2818384, questName = "You're Not Alone" }, { aetherCurrentId = 2818385, questName = " Ending as One" }, { aetherCurrentId = 2818386, questName = " A Most Stimulating Discussion" }, { aetherCurrentId = 2818387, questName = " Learn to Love" }, { aetherCurrentId = 2818388, questName = " Combat Evolved" } },
        currents = {
            { aetherCurrentId = 2818389, dataId = 2012030, position = Vector3(-333.547, 270.83228, -361.50153), approach = { type = "WalkTo", position = Vector3(-308.91977, 262.7334, -332.3608), distance = 39.0 }, map = { x = 14.8, y = 14.3, z = 2.3 }, desc = "On a rise north west of Hollow of the Flesh" },
            { aetherCurrentId = 2818390, dataId = 2012031, position = Vector3(13.107483, 275.56262, -756.40497), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(48.215565, 269.00882, -703.63995), distance = 63.7, mount = true }, map = { x = 21.8, y = 6.4, z = 2.3 }, desc = "Beside a rock pillar north of Abode of the Ea" },
            { aetherCurrentId = 2818391, dataId = 2012032, position = Vector3(661.76843, 439.96326, 411.73413), approach = { type = "WalkTo", position = Vector3(674.91565, 440.4633, 404.94272), distance = 14.8 }, map = { x = 34.7, y = 29.7, z = 4.0 }, desc = "It is northeast of Stigma-1 on the edge of the map" },
            { aetherCurrentId = 2818392, dataId = 2012033, position = Vector3(539.26904, 437.9796, 239.39868), approach = { type = "Combat", position = Vector3(490.44006, 439.68872, 191.30237), distance = 68.6 }, map = { x = 32.3, y = 26.3, z = 3.9 }, desc = "Head north from Base Omicron it is in a corner" },
        } },
    { expansion = "EW", zoneName = "Elpis", territoryId = 961, compFlgSetId = 24,
        questCurrents = { { aetherCurrentId = 2818369, questName = "Caging the Messenger" }, { aetherCurrentId = 2818370, questName = " You and the Ailouros" }, { aetherCurrentId = 2818371, questName = " The Perks of Being a Lost Flower " }, { aetherCurrentId = 2818372, questName = " Touring Anagnorisis, Part I" }, { aetherCurrentId = 2818373, questName = " An Expected Guest" } },
        currents = {
            { aetherCurrentId = 2818374, dataId = 2012020, position = Vector3(628.2388, 8.316829, 107.9021), map = { x = 34.1, y = 23.7, z = 1.7 }, desc = "To the south of The Mourning Dew near the edge." },
            { aetherCurrentId = 2818375, dataId = 2012021, position = Vector3(-754.757, -36.02661, 411.12378), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(-734.30804, -28.391644, 432.59787), distance = 30.6, mount = true }, map = { x = 6.4, y = 29.7, z = 1.2 }, desc = "On the middlge rock ledge that is northwest of The Twelve Wonders" },
            { aetherCurrentId = 2818379, dataId = 2012025, position = Vector3(-402.945, 327.7484, -691.3405), map = { x = 13.4, y = 7.7, z = 4.9 }, desc = "On the ledge to the south of Ktisis Hyperboreia" },
            { aetherCurrentId = 2818380, dataId = 2012026, position = Vector3(-555.6268, 158.09863, 172.41162), map = { x = 10.4, y = 25.0, z = 3.2 }, desc = "On a rock near two pillars that is southwest of Southerly Zephyrneus" },
        } },
    { expansion = "DT", zoneName = "Urqopacha", territoryId = 1187, compFlgSetId = 26,
        questCurrents = { { aetherCurrentId = 2818399, questName = "The Feat of Ice" }, { aetherCurrentId = 2818400, questName = " A Traveler to the Rescue" }, { aetherCurrentId = 2818401, questName = " A Crisis of Corruption" }, { aetherCurrentId = 2818402, questName = " An Illuminating Ritual" }, { aetherCurrentId = 2818403, questName = " The Flame Burns No More" } },
        currents = {
            { aetherCurrentId = 2818404, dataId = 2013924, position = Vector3(353.56665, -107.71344, -238.81903), map = { x = 28.6, y = 16.7, z = 1.1 }, desc = "On a boulder near Icuvlo's Inn." },
            { aetherCurrentId = 2818405, dataId = 2013925, position = Vector3(-458.30475, -29.678833, -493.9193), map = { x = 12.3, y = 11.6, z = 1.9 }, desc = "On cliff Northwest of Miplu's Mate Garden" },
            { aetherCurrentId = 2818406, dataId = 2013929, position = Vector3(-198.47418, 23.11737, -56.565247), disableNavmesh = true, approach = { type = "Interact", position = Vector3(-200.39673, 35.298744, -39.292053), distance = 21.2 }, map = { x = 17.5, y = 20.4, z = 2.5 }, desc = "Bottom cliff at Proof" },
            { aetherCurrentId = 2818407, dataId = 2013930, position = Vector3(-812.8939, 57.480713, 105.485596), map = { x = 5.2, y = 23.6, z = 2.8 }, desc = "On boulder at east edge of Worqor Lar Dor" },
            { aetherCurrentId = 2818408, dataId = 2013926, position = Vector3(-202.80768, -72.129456, -199.02344), map = { x = 17.4, y = 17.5, z = 1.5 }, desc = "On a boulder Southwest of Ciblu's Coffee Grounds" },
            { aetherCurrentId = 2818409, dataId = 2013927, position = Vector3(414.7555, -141.03918, -681.0254), approach = { type = "Interact", position = Vector3(391.56165, -161.96266, -690.3945), distance = 32.6 }, map = { x = 29.8, y = 7.9, z = 0.8 }, desc = "East of Agave Jaw" },
            { aetherCurrentId = 2818410, dataId = 2013928, position = Vector3(-134.59985, -93.06476, -582.9404), map = { x = 18.8, y = 9.8, z = 1.3 }, desc = "Northwest of Ciblu's Coffee Grounds, on the top of the slope" },
            { aetherCurrentId = 2818411, dataId = 2013931, position = Vector3(70.17627, 0.6560669, 746.4254), map = { x = 22.9, y = 36.4, z = 2.2 }, desc = "On cliff edge east of Chirwagur Lake" },
            { aetherCurrentId = 2818412, dataId = 2013932, position = Vector3(368.33752, 61.05127, -9.2317505), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(380.3574, 59.728928, -3.9185147), distance = 13.2 }, map = { x = 28.9, y = 21.3, z = 2.8 }, desc = "Northeast of Shades of Grief behind stone tower" },
            { aetherCurrentId = 2818413, dataId = 2013933, position = Vector3(398.79456, 85.9845, 261.3717), map = { x = 29.5, y = 26.7, z = 3.1 }, desc = "Topside edge of cliff North of Worlar's Echo" },
        } },
    { expansion = "DT", zoneName = "Kozama'uka", territoryId = 1188, compFlgSetId = 27,
        questCurrents = { { aetherCurrentId = 2818414, questName = "Sibling Rescue" }, { aetherCurrentId = 2818415, questName = " Ripe for the Offering" }, { aetherCurrentId = 2818416, questName = " Rite of the Wind's Chosen" }, { aetherCurrentId = 2818417, questName = " Divine Inspiration" }, { aetherCurrentId = 2818418, questName = " All Good Potpacts Must Come to an End" } },
        currents = {
            { aetherCurrentId = 2818419, dataId = 2013934, position = Vector3(299.48877, 1.3884888, -688.4413), map = { x = 27.5, y = 7.7, z = 0.0 }, desc = "Northwest of the House of Waters High" },
            { aetherCurrentId = 2818420, dataId = 2013935, position = Vector3(-599.57275, 5.142273, -179.46143), approach = { type = "Interact", position = Vector3(-576.2875, -0.015319824, -140.42883), distance = 45.7 }, map = { x = 9.5, y = 17.9, z = 0.1 }, desc = "Northeast of the Xodune" },
            { aetherCurrentId = 2818421, dataId = 2013939, position = Vector3(-294.20923, 110.73462, 640.00903), map = { x = 15.6, y = 34.3, z = 1.1 }, desc = "Next to wrecked ships North of Shoals of No Return" },
            { aetherCurrentId = 2818422, dataId = 2013940, position = Vector3(48.966187, 111.31445, 287.15955), map = { x = 22.5, y = 27.2, z = 1.1 }, desc = "West of Many Fires Aetheryte" },
            { aetherCurrentId = 2818423, dataId = 2013936, position = Vector3(-638.056, 6.5460815, -486.50342), map = { x = 8.7, y = 11.8, z = 0.1 }, desc = "Under stairs of House of Winds High" },
            { aetherCurrentId = 2818424, dataId = 2013937, position = Vector3(918.15063, 10.116699, -404.10468), map = { x = 39.9, y = 13.4, z = 0.1 }, desc = "Northwest of the Dock Poga" },
            { aetherCurrentId = 2818425, dataId = 2013938, position = Vector3(516.80774, 17.959839, -348.0431), map = { x = 31.8, y = 14.5, z = 0.2 }, desc = "Northwest of the Stride of the Sun" },
            { aetherCurrentId = 2818426, dataId = 2013941, position = Vector3(-754.11615, 138.68921, 122.66724), map = { x = 6.4, y = 24.0, z = 1.4 }, desc = "Cave west of The Imperious" },
            { aetherCurrentId = 2818427, dataId = 2013942, position = Vector3(130.44934, 115.15979, 522.9114), map = { x = 24.1, y = 32.0, z = 1.2 }, desc = "Island in Marsh Ligaka" },
            { aetherCurrentId = 2818428, dataId = 2013943, position = Vector3(485.89294, 121.3855, 831.29626), approach = { type = "WalkTo", position = Vector3(522.3003, 120.81023, 803.62744), distance = 45.7, disableNavmesh = true }, map = { x = 31.2, y = 38.1, z = 1.2 }, desc = "Edge of cliff in The Dewspun Bank" },
        } },
    { expansion = "DT", zoneName = "Yak T'el", territoryId = 1189, compFlgSetId = 28,
        questCurrents = { { aetherCurrentId = 2818429, questName = "Road to the Golden City" }, { aetherCurrentId = 2818430, questName = " Secrets in the Cinderfield" }, { aetherCurrentId = 2818431, questName = " Aiming High" }, { aetherCurrentId = 2818432, questName = " Beast of the Heartland" }, { aetherCurrentId = 2818433, questName = " Lost and Powerless" } },
        currents = {
            { aetherCurrentId = 2818434, dataId = 2013944, position = Vector3(-114.39691, 5.8441772, -527.1229), map = { x = 19.2, y = 10.9, z = 3.1 }, desc = "Along the path to Iq Br'axx from the dirigible landing" },
            { aetherCurrentId = 2818435, dataId = 2013945, position = Vector3(416.06763, 15.518433, -545.0065), map = { x = 29.8, y = 10.6, z = 3.2 }, desc = "Just north of the Village of Ilyon Asoh" },
            { aetherCurrentId = 2818436, dataId = 2013949, position = Vector3(-114.33588, -212.20728, 623.77356), disableNavmesh = true, mount = true, approach = { type = "Interact", position = Vector3(-106.34015, -192.35985, 586.6636), distance = 42.8 }, map = { x = 19.2, y = 34.0, z = 0.9 }, desc = "In the river, at the bottom of a ramp down from the middle of the bridge near Cenote Jayunja" },
            { aetherCurrentId = 2818437, dataId = 2013950, position = Vector3(39.352905, -158.61761, -2.3347168), map = { x = 22.3, y = 21.5, z = 1.4 }, desc = "On a small ridge to the east of Moxutural Zooj" },
            { aetherCurrentId = 2818438, dataId = 2013946, position = Vector3(-550.6218, -4.3793945, -137.68219), map = { x = 10.5, y = 18.7, z = 3.0 }, desc = "On a ridge overlooking Xmun Hojaw as one enters from the west" },
            { aetherCurrentId = 2818439, dataId = 2013947, position = Vector3(-184.74103, 22.934265, -751.6747), map = { x = 17.8, y = 6.5, z = 3.2 }, desc = "Just north of Yak Awak Tsoly" },
            { aetherCurrentId = 2818440, dataId = 2013948, position = Vector3(610.7728, 9.597839, 233.05103), map = { x = 33.7, y = 26.2, z = 3.1 }, desc = "At the top of the ridge overlooking the Ty'iinbek Traverse (do not go down the path southwards)" },
            { aetherCurrentId = 2818441, dataId = 2013951, position = Vector3(-676.5698, -163.98877, 236.16382), map = { x = 8.0, y = 26.2, z = 1.4 }, desc = "At the top of the ridge around Ankledeep" },
            { aetherCurrentId = 2818442, dataId = 2013952, position = Vector3(205.15747, -193.59125, 160.99792), map = { x = 25.6, y = 24.7, z = 1.1 }, desc = "In a wooden arch on the southeast corner of Choliselvaas" },
            { aetherCurrentId = 2818443, dataId = 2013953, position = Vector3(747.18835, -176.4096, 712.64197), map = { x = 36.5, y = 35.8, z = 1.2 }, desc = "Down the path southeast of the Mamook aetheryte" },
        } },
    { expansion = "DT", zoneName = "Shaaloani", territoryId = 1190, compFlgSetId = 29,
        questCurrents = { { aetherCurrentId = 2818444, questName = "A Hot Commodity" }, { aetherCurrentId = 2818445, questName = " Meeting of the Spirits" }, { aetherCurrentId = 2818446, questName = " Rroneek Seeker" }, { aetherCurrentId = 2818447, questName = " When the Bill Comes Due" }, { aetherCurrentId = 2818448, questName = " A Bad Case of the Blue Devils" } },
        currents = {
            { aetherCurrentId = 2818449, dataId = 2013954, position = Vector3(296.0708, 2.3651123, 504.02075), map = { x = 27.4, y = 31.6, z = 0.8 }, desc = "Second floor in the back of first building of town, on the East side" },
            { aetherCurrentId = 2818450, dataId = 2013955, position = Vector3(-709.43774, 33.401978, -80.36932), approach = { type = "WalkTo", position = Vector3(-673.0745, 29.140228, -93.67751), distance = 39.0 }, map = { x = 7.3, y = 19.9, z = 1.1 }, desc = "Mountain on the East side of town" },
            { aetherCurrentId = 2818451, dataId = 2013959, position = Vector3(-63.21814, 18.844849, -174.85315), approach = { type = "Interact", position = Vector3(-83.42114, 16.538801, -235.64508), distance = 64.1 }, map = { x = 20.2, y = 18.0, z = 0.9 }, desc = "South of the train reversing/track switcher at Shaaloani Station" },
            { aetherCurrentId = 2818452, dataId = 2013960, position = Vector3(380.30054, -16.983276, -508.17123), map = { x = 29.1, y = 11.3, z = 0.6 }, desc = "On a small pier by the lake Toari, Southeast from the Aetherite" },
            { aetherCurrentId = 2818453, dataId = 2013956, position = Vector3(-602.92975, 37.735474, -352.3766), map = { x = 9.4, y = 14.4, z = 1.1 }, desc = "Small plateau Northwest from the cemetery" },
            { aetherCurrentId = 2818454, dataId = 2013957, position = Vector3(-192.18744, 36.66736, -53.177734), approach = { type = "WalkTo", position = Vector3(-203.91112, 31.254747, -75.537964), distance = 25.8 }, map = { x = 17.7, y = 20.4, z = 1.1 }, desc = "Boulder on the North side of old mining town" },
            { aetherCurrentId = 2818455, dataId = 2013958, position = Vector3(-620.3861, -9.079163, 323.3844), map = { x = 9.1, y = 28.0, z = 0.7 }, desc = "East end of the canyon, behind a stone pillar" },
            { aetherCurrentId = 2818456, dataId = 2013961, position = Vector3(645.5939, -11.7647705, -417.65472), approach = { type = "WalkTo", position = Vector3(616.9261, -17.458832, -435.18936), distance = 34.1 }, map = { x = 34.4, y = 13.1, z = 0.6 }, desc = "On top of a plateau, in the middle of nowhere" },
            { aetherCurrentId = 2818457, dataId = 2013962, position = Vector3(183.88635, 11.917236, -59.342346), disableNavmesh = true, approach = { type = "WalkTo", position = Vector3(198.9425, 6.210067, -53.1092), distance = 17.3 }, map = { x = 25.2, y = 20.3, z = 0.9 }, desc = "East side of the lake Toari, in a small set of mountains" },
            { aetherCurrentId = 2818458, dataId = 2013963, position = Vector3(658.2893, 21.011597, 82.993774), map = { x = 34.7, y = 23.2, z = 1.0 }, desc = "East side of the map" },
        } },
    { expansion = "DT", zoneName = "Heritage Found", territoryId = 1191, compFlgSetId = 30,
        questCurrents = { { aetherCurrentId = 2818459, questName = "Unto the Summit" }, { aetherCurrentId = 2818460, questName = " Stressed Testing" }, { aetherCurrentId = 2818461, questName = " Phyt for Survival" }, { aetherCurrentId = 2818462, questName = " He Who Remembers" }, { aetherCurrentId = 2818463, questName = " Aunty Knows Best" } },
        currents = {
            { aetherCurrentId = 2818464, dataId = 2013964, position = Vector3(397.8789, 145.34216, 224.2008), map = { x = 29.5, y = 26.0, z = 1.6 }, desc = "West of the Aetherite from Yyasulani Station" },
            { aetherCurrentId = 2818465, dataId = 2013965, position = Vector3(204.57764, 58.182617, -678.49243), map = { x = 25.6, y = 7.9, z = 0.7 }, desc = "Inside the cavern at Earthen Sky" },
            { aetherCurrentId = 2818466, dataId = 2013969, position = Vector3(-585.41235, 20.157104, -469.44385), approach = { type = "Interact", position = Vector3(-603.32654, -2.524255, -488.4871), distance = 34.6 }, map = { x = 9.8, y = 12.1, z = 0.4 }, desc = "Atop the hill South of The Driftdowns" },
            { aetherCurrentId = 2818467, dataId = 2013970, position = Vector3(-600.09155, 2.2124634, 267.4143), map = { x = 9.5, y = 26.9, z = 0.2 }, desc = "Atop of the South plateau, behind a some stones" },
            { aetherCurrentId = 2818468, dataId = 2013966, position = Vector3(77.53113, 93.095215, -144.9455), map = { x = 23.1, y = 18.6, z = 1.1 }, desc = "Atop of a cliff in between Tesh'pyani Village and Vyupne's Halo" },
            { aetherCurrentId = 2818469, dataId = 2013967, position = Vector3(606.83594, 127.55017, -190.3869), map = { x = 33.6, y = 17.7, z = 1.4 }, desc = "Southwest from an energy tower" },
            { aetherCurrentId = 2818470, dataId = 2013968, position = Vector3(685.96924, 139.17749, -516.5637), map = { x = 35.2, y = 11.2, z = 1.5 }, desc = "North of the train tracks" },
            { aetherCurrentId = 2818471, dataId = 2013971, position = Vector3(-286.15247, 59.464355, -263.6302), map = { x = 15.8, y = 16.2, z = 0.7 }, desc = "At the center of an archway bridge West side of Archeo Alexandria" },
            { aetherCurrentId = 2818472, dataId = 2013972, position = Vector3(-29.007446, 71.42737, 335.37793), map = { x = 20.9, y = 28.2, z = 0.9 }, desc = "Atop of a plateau Southeast from the Electrope Strike aetherite" },
            { aetherCurrentId = 2818473, dataId = 2013973, position = Vector3(-457.66388, -13.412781, 693.1105), stopDistance = 4.5, comment = "While counterintuitive, this is the closest aether current/msq quest", approach = { type = "WalkTo", position = Vector3(-457.70477, -14.000011, 697.2411), distance = 4.2 }, map = { x = 12.3, y = 35.4, z = 0.0 }, desc = "Center of Submerged Skyline town" },
        } },
    { expansion = "DT", zoneName = "Living Memory", territoryId = 1192, compFlgSetId = 31,
        questCurrents = { { aetherCurrentId = 2818474, questName = "A Journey Never-ending" }, { aetherCurrentId = 2818475, questName = " Well-wishing at the Wishing Well" }, { aetherCurrentId = 2818476, questName = " Perplexing Puzzles, Endless Fun" }, { aetherCurrentId = 2818477, questName = " Volcanic Disruptions" }, { aetherCurrentId = 2818478, questName = " Blueprint Protocol" } },
        currents = {
            { aetherCurrentId = 2818479, dataId = 2013974, position = Vector3(-698.8785, 0.99176025, 472.00732), approach = { type = "WalkTo", position = Vector3(-674.08075, 0.092562795, 451.85648), distance = 32.0 }, map = { x = 7.5, y = 30.9, z = 0.2 }, desc = "Center of gazebo at the square" },
            { aetherCurrentId = 2818480, dataId = 2013975, position = Vector3(753.3696, 45.09243, 347.0511), approach = { type = "Interact", position = Vector3(699.0615, 40.299072, 377.9812), distance = 62.7 }, map = { x = 36.6, y = 28.4, z = 0.7 }, desc = "Right at the right castle stairs" },
            { aetherCurrentId = 2818481, dataId = 2013979, position = Vector3(509.69702, 36.972534, -648.82886), map = { x = 31.7, y = 8.5, z = 0.6 }, desc = "" },
            { aetherCurrentId = 2818482, dataId = 2013980, position = Vector3(-559.5941, -6.0273438, -508.53745), approach = { type = "Interact", position = Vector3(-528.58777, -10.000336, -466.97186), distance = 52.0, stopDistance = 5.0 }, map = { x = 10.3, y = 11.3, z = 0.1 }, desc = "Top corner of the museum balcony" },
            { aetherCurrentId = 2818483, dataId = 2013976, position = Vector3(-516.6858, 0.045776367, 680.99475), map = { x = 11.2, y = 35.1, z = 0.2 }, desc = "By the gondolas" },
            { aetherCurrentId = 2818484, dataId = 2013977, position = Vector3(232.349, -0.015319824, 544.4877), map = { x = 26.2, y = 32.4, z = 0.2 }, desc = "" },
            { aetherCurrentId = 2818485, dataId = 2013978, position = Vector3(627.5271, 9.048584, 637.72034), map = { x = 34.1, y = 34.3, z = 0.3 }, desc = "Behind the ticketing booth at the Ferris wheel" },
            { aetherCurrentId = 2818486, dataId = 2013981, position = Vector3(315.20557, 43.71704, -539.3302), approach = { type = "Interact", position = Vector3(302.90674, 43.98048, -574.67004), distance = 37.4, stopDistance = 7.0 }, map = { x = 27.8, y = 10.7, z = 0.6 }, desc = "" },
            { aetherCurrentId = 2818487, dataId = 2013982, position = Vector3(169.57349, 29.220947, -308.0644), map = { x = 24.9, y = 15.3, z = 0.5 }, desc = "Near the lave river" },
            { aetherCurrentId = 2818488, dataId = 2013983, position = Vector3(-484.18402, 37.979614, -50.003845), map = { x = 11.8, y = 20.5, z = 0.6 }, desc = "Behind an electrope tree" },
        } },
}
--#endregion Data

--#region Utils

function Log(msg)
    Dalamud.Log("[AETHER] " .. tostring(msg))
end

-- level: "all" = chatty progress, "summary" = important events/report
function Echo(msg, level)
    Log(msg)
    if EchoMode == "None" then return end
    if level == "all" and EchoMode ~= "All" then return end
    yield("/echo [AETHER] " .. tostring(msg))
end

function HasPlugin(name)
    for plugin in luanet.each(Svc.PluginInterface.InstalledPlugins) do
        if plugin.InternalName == name then
            return true
        end
    end
    return false
end

function Trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function SplitCsv(s)
    local list = {}
    if type(s) ~= "string" then return list end
    for part in string.gmatch(s, "[^,]+") do
        local t = Trim(part)
        if t ~= "" then table.insert(list, t) end
    end
    return list
end

function DistanceBetween(a, b)
    return Vector3.Distance(a, b)
end

-- Right after a teleport / zone load the player object is briefly nil (that crashed v1.0.x).
function PlayerReady()
    local ok, ready = pcall(function()
        return Player.Available and Player.Entity ~= nil and Svc.Objects.LocalPlayer ~= nil
    end)
    return ok and ready == true
end

function GetPlayerPosition()
    if Svc.Objects.LocalPlayer == nil then
        WaitUntil(function() return Svc.Objects.LocalPlayer ~= nil end, 15, 0.2)
        if Svc.Objects.LocalPlayer == nil then
            error("player object not loaded")
        end
    end
    return Svc.Objects.LocalPlayer.Position
end

function GetDistanceToPoint(p)
    return DistanceBetween(GetPlayerPosition(), p)
end

function DistanceBetweenFlat(a, b)
    return Vector3.Distance(Vector3(a.X, 0, a.Z), Vector3(b.X, 0, b.Z))
end

function GetDistanceToPointFlat(p)
    return DistanceBetweenFlat(GetPlayerPosition(), p)
end

function GetTargetName()
    if Svc.Targets.Target == nil then return "" end
    return Svc.Targets.Target.Name:GetText()
end

function ClearTarget()
    Svc.Targets.Target = nil
end

function IsMounted()
    return Svc.Condition[CharacterCondition.mounted]
end

function InCombat()
    return Svc.Condition[CharacterCondition.inCombat]
end

-- Ground mounts can't swim: deep water knocks you off and you can't remount until you're out.
function IsSwimming()
    return Svc.Condition[CharacterCondition.swimming] or Svc.Condition[CharacterCondition.diving]
end

function CanTryMount()
    return not IsMounted() and not InCombat() and not IsSwimming() and os.clock() >= MountBlockedUntil
end

function IsMoving()
    return IPC.vnavmesh.PathfindInProgress() or IPC.vnavmesh.IsRunning()
end

function StopMoving()
    if IsMoving() then
        yield("/vnav stop")
    end
end

function FormatMap(cur)
    return string.format("(x:%.1f, y:%.1f, z:%.1f)", cur.map.x, cur.map.y, cur.map.z)
end

function CurrentLabel(zone, cur)
    local label = zone.zoneName .. " #" .. tostring(cur.index) .. " " .. FormatMap(cur)
    if cur.desc ~= nil and cur.desc ~= "" then
        label = label .. " - " .. cur.desc
    end
    return label
end

function SetMapFlag(territoryId, position)
    pcall(function()
        Instances.Map.Flag:SetFlagMapMarker(territoryId, position.X, position.Z)
    end)
end

-- Waits until fn() is true or timeout seconds pass. Returns true if fn() became true.
function WaitUntil(fn, timeout, step)
    local start = os.clock()
    step = step or 0.2
    while not fn() do
        if os.clock() - start > timeout then
            return false
        end
        yield("/wait " .. step)
    end
    return true
end

--#endregion Utils

--#region Attune detection
--[[
  The game keeps one unlock bit per aether current (PlayerState.IsAetherCurrentUnlocked).
  SND has no wrapper for it, so we go through Dalamud's IUnlockState (ECommons Svc.UnlockState),
  which needs a Lumina AetherCurrent row. All of this is wrapped in pcall and self-tested; if it
  doesn't work in your SND build we fall back to session tracking + object targetability.
]]

UnlockCheck = { mode = "fallback", sheet = nil }

function ResolveLuminaType(fullName, assemblyName)
    local t = nil
    pcall(function() luanet.load_assembly(assemblyName) end)
    pcall(function()
        local proxy = luanet.import_type(fullName)
        if proxy ~= nil then t = luanet.ctype(proxy) end
    end)
    if t == nil then
        pcall(function()
            local SystemType = luanet.import_type("System.Type")
            t = SystemType.GetType(fullName .. ", " .. assemblyName)
        end)
    end
    return t
end

function InitUnlockCheck(sampleAetherCurrentId)
    local ok, err = pcall(function()
        local acType = ResolveLuminaType("Lumina.Excel.Sheets.AetherCurrent", "Lumina.Excel")
        if acType == nil then error("AetherCurrent type not found") end
        local sheet = Svc.Data.Excel:GetBaseSheet(acType, nil, nil)
        if sheet == nil then error("GetBaseSheet returned nil") end
        local row = sheet:GetRow(sampleAetherCurrentId)
        local result = Svc.UnlockState:IsAetherCurrentUnlocked(row)
        if type(result) ~= "boolean" then error("IsAetherCurrentUnlocked returned " .. type(result)) end
        UnlockCheck.sheet = sheet
    end)
    if ok then
        UnlockCheck.mode = "unlockstate"
        Log("Attune detection: game unlock state")
    else
        UnlockCheck.mode = "fallback"
        Log("Attune detection unavailable (" .. tostring(err) .. "), using fallback")
    end

    -- the game's per-zone requirement list (AetherCurrentCompFlgSet): which currents a zone needs, and
    -- whether flying is unlocked there. Optional - everything still works without it.
    local okFlg, errFlg = pcall(function()
        local flgType = ResolveLuminaType("Lumina.Excel.Sheets.AetherCurrentCompFlgSet", "Lumina.Excel")
        if flgType == nil then error("AetherCurrentCompFlgSet type not found") end
        UnlockCheck.flgSheet = Svc.Data.Excel:GetBaseSheet(flgType, nil, nil)
    end)
    if not okFlg then
        UnlockCheck.flgSheet = nil
        Log("Zone requirement sheet unavailable (" .. tostring(errFlg) .. ")")
    end
end

-- true / false, or nil when unknown: has the game unlocked flying (all required currents) in this zone?
function GameZoneComplete(zone)
    if UnlockCheck.flgSheet == nil or zone.compFlgSetId == nil then return nil end
    local result = nil
    pcall(function()
        result = Svc.UnlockState:IsAetherCurrentCompFlgSetUnlocked(UnlockCheck.flgSheet:GetRow(zone.compFlgSetId))
    end)
    if type(result) == "boolean" then return result end
    return nil
end

-- Current ids the game says this zone requires (nil when unknown).
function GameRequiredCurrentIds(zone)
    if UnlockCheck.flgSheet == nil or zone.compFlgSetId == nil then return nil end
    local ids = nil
    pcall(function()
        local row = UnlockCheck.flgSheet:GetRow(zone.compFlgSetId)
        local list = {}
        for ref in luanet.each(row.AetherCurrents) do
            local id = tonumber(ref.RowId) or 0
            if id > 0 then table.insert(list, id) end
        end
        ids = list
    end)
    return ids
end

-- returns true / false, or nil when unknown
function GameSaysAttuned(aetherCurrentId)
    if UnlockCheck.mode ~= "unlockstate" then return nil end
    local result = nil
    local ok = pcall(function()
        result = Svc.UnlockState:IsAetherCurrentUnlocked(UnlockCheck.sheet:GetRow(aetherCurrentId))
    end)
    if ok then return result end
    return nil
end

function IsAttuned(cur)
    if cur.status == "attuned" or cur.status == "owned" then
        return true
    end
    return GameSaysAttuned(cur.aetherCurrentId) == true
end

--#endregion Attune detection

--#region Zone selection

function FindZoneByName(name)
    local lname = string.lower(name)
    for _, zone in ipairs(AetherCurrentData) do
        if string.lower(zone.zoneName) == lname then return zone end
    end
    for _, zone in ipairs(AetherCurrentData) do
        if string.find(string.lower(zone.zoneName), lname, 1, true) ~= nil then return zone end
    end
    return nil
end

function FindZoneByTerritory(territoryId)
    for _, zone in ipairs(AetherCurrentData) do
        if zone.territoryId == territoryId then return zone end
    end
    return nil
end

function BuildZoneQueue()
    local queue = {}
    local function add(zone)
        if zone == nil then return end
        for _, z in ipairs(queue) do
            if z == zone then return end
        end
        if #zone.currents == 0 then
            Echo(zone.zoneName .. " has no field aether currents (all come from quests). Skipping.", "summary")
            return
        end
        table.insert(queue, zone)
    end

    local custom = SplitCsv(ZoneListText)
    if #custom > 0 then
        for _, name in ipairs(custom) do
            local zone = FindZoneByName(name)
            if zone == nil then
                Echo("Unknown zone in Zone list: \"" .. name .. "\"", "summary")
            end
            add(zone)
        end
        return queue
    end

    if ZoneChoice == "Current zone" then
        local zone = FindZoneByTerritory(Svc.ClientState.TerritoryType)
        if zone == nil then
            Echo("You are not in a zone with field aether currents.", "summary")
        end
        add(zone)
        return queue
    end

    if ZoneChoice ~= nil and ZoneChoice ~= "" and ZoneChoice ~= "All zones in expansion" then
        add(FindZoneByName(ZoneChoice))
        return queue
    end

    local code = ExpansionCodes[ExpansionChoice]
    for _, zone in ipairs(AetherCurrentData) do
        if ExpansionChoice == "All expansions" or zone.expansion == code then
            add(zone)
        end
    end
    return queue
end

function PrepareZones()
    local teleportOnly = {}
    for _, name in ipairs(SplitCsv(TeleportOnlyZonesText)) do
        local zone = FindZoneByName(name)
        if zone ~= nil then
            teleportOnly[zone] = true
        else
            Echo("Unknown zone in Teleport-only zones: \"" .. name .. "\"", "summary")
        end
    end
    for _, zone in ipairs(ZoneQueue) do
        zone.badAetherytes = {}
        zone.teleportFails = {}
        zone.teleportOnly = teleportOnly[zone] == true
        for i, cur in ipairs(zone.currents) do
            cur.index = i
            cur.zone = zone
            cur.status = "pending"
            if GameSaysAttuned(cur.aetherCurrentId) == true then
                cur.status = "owned"
            end
        end

        -- data drift check: does the game require a current this script has no data for?
        local known = {}
        for _, cur in ipairs(zone.currents) do known[cur.aetherCurrentId] = true end
        for _, q in ipairs(zone.questCurrents or {}) do known[q.aetherCurrentId] = true end
        zone.unknownRequired = {}
        for _, id in ipairs(GameRequiredCurrentIds(zone) or {}) do
            if not known[id] then
                table.insert(zone.unknownRequired, id)
            end
        end
    end
end

-- Field/quest progress of a zone as the game sees it.
function DescribeZone(zone)
    local fieldDone, fieldMissing = 0, {}
    for _, cur in ipairs(zone.currents) do
        if IsAttuned(cur) then
            fieldDone = fieldDone + 1
        else
            table.insert(fieldMissing, cur)
        end
    end
    local questDone, questMissing, questKnown = 0, {}, UnlockCheck.mode == "unlockstate"
    for _, q in ipairs(zone.questCurrents or {}) do
        local s = GameSaysAttuned(q.aetherCurrentId)
        if s == true then
            questDone = questDone + 1
        elseif s == false then
            table.insert(questMissing, q)
        else
            questKnown = false
        end
    end
    return fieldDone, fieldMissing, questDone, questMissing, questKnown
end

-- Prints what every selected zone still needs. Field currents are what this script collects; quest
-- currents come from quests you have to do yourself, but flying needs them too.
function ReportZones(title)
    Echo(title, "summary")
    local exact = UnlockCheck.mode == "unlockstate"
    for _, zone in ipairs(ZoneQueue) do
        local fieldDone, fieldMissing, questDone, questMissing, questKnown = DescribeZone(zone)
        local line = zone.zoneName .. ": field " .. (exact and tostring(fieldDone) or "?") .. "/" .. #zone.currents
        if questKnown then
            line = line .. ", quest " .. questDone .. "/" .. #zone.questCurrents
        end
        local complete = GameZoneComplete(zone)
        if complete == true then
            line = line .. " - flying unlocked"
        elseif complete == false then
            line = line .. " - flying locked"
        end
        Echo(line, "summary")
        if exact then
            for _, cur in ipairs(fieldMissing) do
                local note = ""
                if cur.status == "skipped" then note = " [skipped: " .. tostring(cur.skipReason) .. "]" end
                Echo("   needs field " .. CurrentLabel(zone, cur) .. note, "summary")
            end
        end
        if questKnown and #questMissing > 0 then
            local names = {}
            for _, q in ipairs(questMissing) do table.insert(names, q.questName) end
            Echo("   needs quest currents from: " .. table.concat(names, "; "), "summary")
        end
        if zone.unknownRequired ~= nil and #zone.unknownRequired > 0 then
            local ids = {}
            for _, id in ipairs(zone.unknownRequired) do table.insert(ids, tostring(id)) end
            Echo("   WARNING: the game requires current(s) " .. table.concat(ids, ", ") .. " that this script has no data for - data needs an update.", "summary")
        end
    end
end

function RemainingCurrents(zone)
    local list = {}
    for _, cur in ipairs(zone.currents) do
        if cur.status == "pending" then
            if IsAttuned(cur) then
                cur.status = "owned"
            else
                table.insert(list, cur)
            end
        end
    end
    return list
end

function MarkZoneComplete(zone, reason)
    for _, cur in ipairs(zone.currents) do
        if cur.status == "pending" then
            cur.status = "owned"
        end
    end
    Echo(zone.zoneName .. ": all currents attuned" .. (reason and (" (" .. reason .. ")") or "") .. ".", "summary")
end

--#endregion Zone selection

--#region Travel

function GetAetherytesInZone(territoryId)
    local list = {}
    for _, aetheryte in ipairs(Svc.AetheryteList) do
        if aetheryte.TerritoryId == territoryId then
            local name = ""
            pcall(function() name = aetheryte.AetheryteData.Value.PlaceName.Value.Name:GetText() end)
            local pos = nil
            pcall(function() pos = Instances.Telepo:GetAetherytePosition(aetheryte.AetheryteId) end)
            if name ~= nil and name ~= "" and pos ~= nil then
                table.insert(list, { name = name, position = pos })
            end
        end
    end
    return list
end

function WaitForLifestream(timeout)
    local start = os.clock()
    yield("/wait 0.5")
    while IPC.Lifestream.IsBusy()
        or Svc.Condition[CharacterCondition.casting]
        or Svc.Condition[CharacterCondition.betweenAreas] do
        if os.clock() - start > timeout then
            return false
        end
        yield("/wait 0.5")
    end
    return true
end

function TeleportTo(aetheryteName)
    Log("Teleporting to " .. aetheryteName)
    StopMoving()
    local since = os.clock() - LastTeleportTime
    if since < 5 then
        yield("/wait " .. string.format("%.1f", 5 - since))
    end
    yield("/li tp " .. aetheryteName)
    yield("/wait 1")
    if not WaitForLifestream(120) then
        Echo("Teleport to " .. aetheryteName .. " timed out.", "summary")
        return false
    end
    yield("/wait 1")
    WaitUntil(PlayerReady, 20, 0.2)
    LastTeleportTime = os.clock()
    ClearTarget()
    return true
end

-- Crystarium -> Tessellation style shortcuts copied from Questionable
function UseAethernetShortcut(cur)
    if not TeleportTo(cur.aetheryteShortcut) then return false end
    local shard = cur.aethernetShortcut[#cur.aethernetShortcut]
    shard = shard:gsub("^%[[^%]]*%]%s*", "") -- "[Crystarium] Tessellation (Lakeland)" -> "Tessellation (Lakeland)"
    shard = shard:gsub("%s*%(.*%)$", "")      -- -> "Tessellation"
    Log("Aethernet shortcut: /li " .. shard)
    yield("/li " .. shard)
    yield("/wait 1")
    return WaitForLifestream(60)
end

function Mount()
    if not CanTryMount() then return false end
    if MountToUse == "mount roulette" then
        yield('/gaction "mount roulette"')
    else
        yield('/mount "' .. MountToUse .. '"')
    end
    -- mount roulette has a cast before the mounting animation: wait for the actual mounted flag
    WaitUntil(IsMounted, 6, 0.2)
    if not IsMounted() then
        -- can't mount here (water, no-mount spot...): keep going on foot instead of retrying every tick
        MountBlockedUntil = os.clock() + 10
        Log("Mount failed, continuing on foot for a while")
        return false
    end
    return true
end

function ClosestAetheryteTo(territoryId, position)
    local best, bestDist = nil, math.huge
    for _, a in ipairs(GetAetherytesInZone(territoryId)) do
        local d = DistanceBetween(a.position, position)
        if d < bestDist then
            best, bestDist = a, d
        end
    end
    return best, bestDist
end

function Dismount()
    if not IsMounted() then return end
    yield("/ac dismount")
    WaitUntil(function() return not IsMounted() end, 4)
    yield("/wait 0.3")
end

function PathTo(position)
    local destination = position
    pcall(function()
        local snapped = IPC.vnavmesh.NearestPoint(position, 5, 10)
        if snapped ~= nil then destination = snapped end
    end)
    IPC.vnavmesh.PathfindAndMoveTo(destination, false)
end

-- Straight-line move with no pathfinding (for spots the navmesh doesn't cover).
-- vnavmesh.MoveTo wants a .NET List<Vector3>; the type name needs the assembly of Vector3.
ListTypeNames = {
    "System.Collections.Generic.List`1[[System.Numerics.Vector3, System.Private.CoreLib]]",
    "System.Collections.Generic.List`1[[System.Numerics.Vector3, System.Numerics.Vectors]]",
    "System.Collections.Generic.List`1[System.Numerics.Vector3]",
}
Vector3ListType = nil

function MakeVector3List()
    if Vector3ListType == nil then
        for _, name in ipairs(ListTypeNames) do
            local ok, t = pcall(function() return luanet.import_type(name) end)
            if ok and t ~= nil then
                local made = pcall(function() return t() end)
                if made then
                    Vector3ListType = t
                    Log("Straight-line moves use " .. name)
                    break
                end
            end
        end
        if Vector3ListType == nil then
            Vector3ListType = false
        end
    end
    if Vector3ListType == false then return nil end
    return Vector3ListType()
end

function StraightTo(position)
    local ok = pcall(function()
        local list = MakeVector3List()
        if list == nil then error("no List<Vector3>") end
        list:Add(position)
        IPC.vnavmesh.MoveTo(list, false)
    end)
    if not ok then
        Log("Straight-line move unavailable, falling back to /vnav moveto")
        yield(string.format("/vnav moveto %.3f %.3f %.3f", position.X, position.Y, position.Z))
    end
end

function DoJump(approach)
    Log("Jumping towards " .. tostring(approach.jumpTo))
    Dismount()
    StraightTo(approach.jumpTo)
    yield("/wait " .. tostring(approach.jumpDelaySeconds or 0.5))
    yield('/gaction "jump"')
    yield("/wait 1.5")
    WaitUntil(function()
        return not IsMoving() or GetDistanceToPoint(approach.jumpTo) <= (approach.jumpStopDistance or 1.0)
    end, 4)
    StopMoving()
end

--#endregion Travel

--#region Combat

function SetMaxDistance()
    if Player.Job.IsMeleeDPS or Player.Job.IsTank then
        MaxDistance = 3
    else
        MaxDistance = 20
    end
end

function TurnOnCombatMods()
    if CombatModsOn then return end
    CombatModsOn = true
    if RotationPlugin == "RSR" then
        yield("/rotation auto on")
    elseif RotationPlugin == "Wrath" then
        yield("/wrath auto on")
    elseif RotationPlugin == "BMR" or RotationPlugin == "VBM" then
        if BossModPreset ~= "" then
            IPC.BossMod.SetActive(BossModPreset)
        elseif not WarnedNoPreset then
            WarnedNoPreset = true
            Echo("BossMod is your rotation plugin but 'BossMod preset' is empty - you may not attack back.", "summary")
        end
    end

    SetMaxDistance()
    if DodgingPlugin == "BMR" then
        yield("/bmrai on")
        yield("/bmrai followtarget on")
        yield("/bmrai followcombat on")
        yield("/bmrai maxdistancetarget " .. MaxDistance)
    elseif DodgingPlugin == "VBM" then
        yield("/vbm ai on")
    end
end

-- Hard reset of every installed rotation / AI plugin. Auto-rotation left running (from a crashed run or
-- your own settings) attacks mobs while you ride, and using an action dismounts you and kills the
-- vnavmesh path. Called at start, after errors and at the end.
function DisableCombatPlugins()
    if Installed.Wrath then yield("/wrath auto off") end
    if Installed.RotationSolver then yield("/rotation off") end
    if Installed.BossModReborn then
        yield("/bmrai off")
        yield("/bmrai followtarget off")
        yield("/bmrai followcombat off")
        yield("/bmrai followoutofcombat off")
    end
    if Installed.BossMod then
        yield("/vbm ai off")
    end
    if Installed.BossModReborn or Installed.BossMod then
        pcall(function() IPC.BossMod.ClearActive() end)
    end
    CombatModsOn = false
end

function TurnOffCombatMods()
    if not CombatModsOn then return end
    CombatModsOn = false
    if RotationPlugin == "RSR" then
        yield("/rotation off")
    elseif RotationPlugin == "Wrath" then
        yield("/wrath auto off")
    elseif RotationPlugin == "BMR" or RotationPlugin == "VBM" then
        pcall(function() IPC.BossMod.ClearActive() end)
    end
    if DodgingPlugin == "BMR" then
        yield("/bmrai followtarget off")
        yield("/bmrai followcombat off")
        yield("/bmrai off")
    elseif DodgingPlugin == "VBM" then
        yield("/vbm ai off")
    end
end

--#endregion Combat

--#region States

-- Closest usable (not marked bad) aetheryte of the zone to a point.
function NearestUsableAetheryte(zone, aetherytes, position)
    local best, bestDist = nil, math.huge
    for _, a in ipairs(aetherytes) do
        if not zone.badAetherytes[a.name] then
            local d = DistanceBetween(a.position, position)
            if d < bestDist then
                best, bestDist = a, d
            end
        end
    end
    return best, bestDist
end

-- Gated zones (Living Memory): a "section" is approximated by the nearest aetheryte. We only walk
-- when the player and the current share a section; otherwise we teleport to the current's aetheryte.
function PickNextCurrentTeleportOnly(zone, remaining, inZone, aetherytes)
    local playerSection = nil
    if inZone then
        playerSection = NearestUsableAetheryte(zone, aetherytes, GetPlayerPosition())
    end
    -- finish everything in the section we're standing in before teleporting anywhere (saves gil)
    local bestWalk, bestTeleport = nil, nil
    for _, cur in ipairs(remaining) do
        local a, aDist = NearestUsableAetheryte(zone, aetherytes, cur.position)
        if a ~= nil and playerSection ~= nil and a.name == playerSection.name then
            local cost = GetDistanceToPoint(cur.position)
            if bestWalk == nil or cost < bestWalk.cost then
                bestWalk = { current = cur, cost = cost, travel = "walk", aetheryte = a }
            end
        elseif a ~= nil then
            local cost = aDist + TeleportPenalty
            if bestTeleport == nil or cost < bestTeleport.cost then
                bestTeleport = { current = cur, cost = cost, travel = "teleport", aetheryte = a }
            end
        end
    end
    if bestWalk ~= nil then return bestWalk end
    if bestTeleport ~= nil then return bestTeleport end
    -- no usable aetheryte at all: let Ready() report it
    return { current = remaining[1], cost = math.huge, travel = "walk", aetheryte = nil }
end

function PickNextCurrent(zone, remaining)
    local inZone = Svc.ClientState.TerritoryType == zone.territoryId
    local aetherytes = GetAetherytesInZone(zone.territoryId)
    if zone.teleportOnly then
        return PickNextCurrentTeleportOnly(zone, remaining, inZone, aetherytes)
    end
    local best = nil
    for _, cur in ipairs(remaining) do
        local direct = math.huge
        if inZone then
            direct = GetDistanceToPoint(cur.position)
        end
        local viaAetheryte, aetheryte = math.huge, nil
        if UseTeleports or not inZone then
            for _, a in ipairs(aetherytes) do
                if not zone.badAetherytes[a.name] then
                    local d = DistanceBetween(a.position, cur.position) + TeleportPenalty
                    if d < viaAetheryte then
                        viaAetheryte, aetheryte = d, a
                    end
                end
            end
        end
        local viaShortcut = math.huge
        if UseTeleports and cur.aethernetShortcut ~= nil and not cur.shortcutFailed then
            viaShortcut = TeleportPenalty * 2
        end
        local cost = math.min(direct, viaAetheryte, viaShortcut)
        if best == nil or cost < best.cost then
            local travel = "walk"
            if cost == viaShortcut and viaShortcut < direct then
                travel = "shortcut"
            elseif cost == viaAetheryte and viaAetheryte < direct then
                travel = "teleport"
            end
            best = { current = cur, cost = cost, travel = travel, aetheryte = aetheryte }
        end
    end
    return best
end

function Ready()
    if not Player.Available then return end

    local zone = ZoneQueue[ZoneIndex]
    if zone == nil then
        State = CharacterState.finished
        return
    end

    local remaining = RemainingCurrents(zone)
    if #remaining == 0 then
        if not zone.announced then
            zone.announced = true
            local _, _, questDone, questMissing, questKnown = DescribeZone(zone)
            if GameZoneComplete(zone) == true then
                Echo(zone.zoneName .. ": done - flying unlocked.", "summary")
            elseif questKnown and #questMissing > 0 then
                local names = {}
                for _, q in ipairs(questMissing) do table.insert(names, q.questName) end
                Echo(zone.zoneName .. ": all field currents done. Flying still needs " .. #questMissing ..
                    " quest current(s): " .. table.concat(names, "; "), "summary")
            else
                Echo(zone.zoneName .. ": all field currents done.", "summary")
            end
        end
        ZoneIndex = ZoneIndex + 1
        return
    end

    -- Player.CanFly is only true while mounted in a zone whose currents are complete
    if Svc.ClientState.TerritoryType == zone.territoryId and IsMounted() and Player.CanFly then
        MarkZoneComplete(zone, "flying is unlocked")
        return
    end

    if not zone.started then
        zone.started = true
        Echo(zone.zoneName .. ": " .. #remaining .. "/" .. #zone.currents .. " field currents to attune.", "summary")
    end

    local choice = PickNextCurrent(zone, remaining)
    if choice == nil then return end

    if Svc.ClientState.TerritoryType ~= zone.territoryId and choice.travel == "walk" then
        -- not in the zone and no attuned aetheryte there
        Echo("No attuned aetheryte in " .. zone.zoneName .. ". Attune one and run again. Skipping zone.", "summary")
        for _, cur in ipairs(remaining) do
            cur.status = "skipped"
            cur.skipReason = "no attuned aetheryte in zone"
        end
        return
    end

    -- every teleport is checked: did we land in the zone, next to that aetheryte? A route that keeps
    -- failing is dropped instead of being retried (and paid for) forever.
    if choice.travel == "teleport" then
        local a = choice.aetheryte
        local ok = TeleportTo(a.name)
        if InCombat() then
            -- aggro interrupted the cast: not the aetheryte's fault. Fight first, then try again.
            Log("Teleport interrupted by combat")
            return
        end
        if not ok or Svc.ClientState.TerritoryType ~= zone.territoryId or GetDistanceToPoint(a.position) > 60 then
            zone.teleportFails[a.name] = (zone.teleportFails[a.name] or 0) + 1
            if zone.teleportFails[a.name] >= 2 then
                zone.badAetherytes[a.name] = true
                Echo("Teleporting to " .. a.name .. " isn't working - not using it again.", "summary")
            else
                Echo("Teleport to " .. a.name .. " didn't land where expected, retrying once.", "summary")
            end
            return
        end
    elseif choice.travel == "shortcut" then
        local ok = UseAethernetShortcut(choice.current)
        if InCombat() then
            Log("Aethernet shortcut interrupted by combat")
            return
        end
        if not ok or Svc.ClientState.TerritoryType ~= zone.territoryId then
            choice.current.shortcutFailed = true
            Echo("Aethernet shortcut (" .. choice.current.aetheryteShortcut .. ") didn't work - going the normal way.", "summary")
            return
        end
    end

    local cur = choice.current
    if Target == nil or Target.current ~= cur then
        Target = {
            current = cur,
            startTime = os.clock(),
            pathAttempts = 0,
            interruptions = 0,
            pathStart = nil,
            stuckCount = 0,
            interactAttempts = 0,
            missingChecks = 0,
            phase = "final"
        }
        local a = cur.approach
        if a ~= nil and (a.type == "Jump" or cur.disableNavmesh) then
            Target.phase = "approach"
        end
        Echo("Heading to " .. CurrentLabel(zone, cur), "all")
    end
    SetMapFlag(zone.territoryId, cur.position)
    LastStuckCheckTime = os.clock()
    LastStuckCheckPosition = GetPlayerPosition()
    State = CharacterState.moveToCurrent
    Log("State Change: MoveToCurrent")
end

function SkipCurrent(reason)
    local cur = Target.current
    if cur.zone.teleportOnly then
        reason = reason .. "; gated zone - check the aetheryte of that section is attuned"
    end
    cur.status = "skipped"
    cur.skipReason = reason
    Echo("Skipping " .. CurrentLabel(cur.zone, cur) .. " - " .. reason, "summary")
    StopMoving()
    Target = nil
    State = CharacterState.ready
end

function MoveToCurrent()
    if Target == nil then
        State = CharacterState.ready
        return
    end
    local cur = Target.current

    if Svc.ClientState.TerritoryType ~= cur.zone.territoryId then
        State = CharacterState.ready
        return
    end

    if IsAttuned(cur) then
        cur.status = "owned"
        StopMoving()
        Target = nil
        State = CharacterState.ready
        return
    end

    if os.clock() - Target.startTime > SkipAfterSeconds then
        SkipCurrent("timed out (story-locked or unreachable?)")
        return
    end

    local stopDistance = cur.stopDistance or 3.0
    local dist = GetDistanceToPoint(cur.position)

    if Target.phase == "final" and dist <= stopDistance then
        StopMoving()
        State = CharacterState.attune
        Log("State Change: Attune")
        return
    end

    -- swimming: the mount is gone and vnavmesh is slow in water. After a few seconds of it,
    -- teleport to the aetheryte closest to the current if that puts us nearer (once per current).
    if IsSwimming() then
        if Target.swimStart == nil then
            Target.swimStart = os.clock()
            Log("Swimming")
        end
        if UseTeleports and not Target.waterTeleportTried and os.clock() - Target.swimStart > WaterTeleportDelay then
            Target.waterTeleportTried = true
            local aetheryte, aetheryteDist = ClosestAetheryteTo(cur.zone.territoryId, cur.position)
            if aetheryte ~= nil and aetheryteDist + 30 < dist then
                Echo("In the water - teleporting to " .. aetheryte.name .. " instead of swimming.", "all")
                local before = GetPlayerPosition()
                TeleportTo(aetheryte.name)
                if GetDistanceToPoint(before) < 20 then
                    Log("Teleport didn't happen while swimming, swimming on")
                end
                Target.swimStart = nil
                Target.pathAttempts = 0
                return
            end
        end
    else
        Target.swimStart = nil
    end

    -- ride when it's far, walk the last bit
    if dist > 30 and CanTryMount() then
        StopMoving()
        Mount()
        return
    end

    if Target.phase == "approach" then
        local a = cur.approach
        if GetDistanceToPoint(a.position) <= (a.stopDistance or 1.5) then
            StopMoving()
            if a.type == "Jump" then
                DoJump(a)
            end
            Target.phase = "final"
            Target.pathAttempts = 0
            return
        end
        if not IsMoving() then
            if PathEndedWithoutProgress() then
                Target.pathAttempts = Target.pathAttempts + 1
            end
            if Target.pathAttempts > 6 then
                Log("Approach point unreachable, going straight for the current")
                Target.phase = "final"
                Target.pathAttempts = 0
                return
            end
            Target.pathStart = GetPlayerPosition()
            if a.disableNavmesh and GetDistanceToPoint(a.position) < 25 then
                StraightTo(a.position)
            else
                PathTo(a.position)
            end
            yield("/wait 0.5")
        end
    elseif not IsMoving() then
        if PathEndedWithoutProgress() then
            Target.pathAttempts = Target.pathAttempts + 1
        end
        if Target.pathAttempts + Target.interruptions > 1 and dist <= 8 then
            -- the path ended next to the current but not within stopDistance; good enough to interact
            State = CharacterState.attune
            Log("State Change: Attune (close enough)")
            return
        end
        if Target.pathAttempts > 8 then
            SkipCurrent("could not path there")
            return
        end
        Target.pathStart = GetPlayerPosition()
        if (cur.disableNavmesh and dist < 30) or (Target.pathAttempts > 3 and dist < 20) then
            StraightTo(cur.position)
        else
            PathTo(cur.position)
        end
        yield("/wait 0.5")
    end

    -- anti-stuck: only measured while vnavmesh is actually driving us (mount casts, teleports and
    -- path recalculation used to count as "stuck")
    local now = os.clock()
    if not IsMoving() then
        LastStuckCheckTime = now
        LastStuckCheckPosition = GetPlayerPosition()
    elseif now - LastStuckCheckTime > 8 then
        if GetDistanceToPoint(LastStuckCheckPosition) < 2 then
            Target.stuckCount = Target.stuckCount + 1
            Log("Stuck (" .. Target.stuckCount .. "), detouring")
            if Target.stuckCount > 5 then
                SkipCurrent("stuck")
                return
            end
            Unstick()
            Target.pathAttempts = 0
        end
        LastStuckCheckTime = os.clock()
        LastStuckCheckPosition = GetPlayerPosition()
    end
end

-- vnavmesh stopped. If we had covered real ground since that path started, something interrupted it
-- (mob aggro, a knock-back, a dismount) - re-path without counting it as a failed attempt.
-- Returns true when it really was a path that went nowhere.
function PathEndedWithoutProgress()
    if Target.pathStart == nil then return true end
    local moved = GetDistanceToPoint(Target.pathStart)
    Target.pathStart = nil
    if moved > 10 then
        Target.interruptions = Target.interruptions + 1
        Log(string.format("Path interrupted after %.0f y, re-pathing", moved))
        return false
    end
    return true
end

-- Jump, then walk to a random reachable spot 8-15 y away so the next path starts somewhere else.
function Unstick()
    StopMoving()
    yield('/gaction "jump"')
    yield("/wait 0.8")
    local here = GetPlayerPosition()
    local angle = math.random() * 2 * math.pi
    local radius = 8 + math.random() * 7
    local probe = Vector3(here.X + math.cos(angle) * radius, here.Y, here.Z + math.sin(angle) * radius)
    local spot = nil
    pcall(function() spot = IPC.vnavmesh.NearestPoint(probe, 5, 10) end)
    if spot == nil then return end
    IPC.vnavmesh.PathfindAndMoveTo(spot, false)
    WaitUntil(function() return GetDistanceToPoint(spot) < 2 end, 5, 0.25)
    StopMoving()
end

function FindCurrentObject(dataId)
    for i = 0, Svc.Objects.Length - 1 do
        local obj = Svc.Objects[i]
        if obj ~= nil then
            local id = nil
            pcall(function() id = obj.BaseId end)
            if id == nil then
                pcall(function() id = obj.DataId end)
            end
            if id == dataId then
                return obj
            end
        end
    end
    return nil
end

function MarkAttuned(cur)
    cur.status = "attuned"
    AttunedThisRun = AttunedThisRun + 1
    Echo("Attuned " .. CurrentLabel(cur.zone, cur), "all")
    Target = nil
    State = CharacterState.ready
    Log("State Change: Ready")
end

function AttuneCurrent()
    if Target == nil then
        State = CharacterState.ready
        return
    end
    local cur = Target.current

    if IsAttuned(cur) then
        MarkAttuned(cur)
        return
    end

    if os.clock() - Target.startTime > SkipAfterSeconds then
        SkipCurrent("timed out while attuning")
        return
    end

    local obj = FindCurrentObject(cur.dataId)
    if obj == nil then
        Target.missingChecks = Target.missingChecks + 1
        if Target.missingChecks >= 6 then
            if UnlockCheck.mode == "fallback" then
                cur.status = "owned"
                Echo("No current object at " .. CurrentLabel(cur.zone, cur) .. " - assuming already attuned.", "all")
                Target = nil
                State = CharacterState.ready
            else
                SkipCurrent("current not present (story-locked?)")
            end
            return
        end
        yield("/wait 0.5")
        return
    end

    if not obj.IsTargetable then
        if UnlockCheck.mode == "fallback" then
            cur.status = "owned"
            Echo("Current at " .. CurrentLabel(cur.zone, cur) .. " is not targetable - assuming already attuned.", "all")
            Target = nil
            State = CharacterState.ready
        else
            SkipCurrent("current not targetable (story-locked?)")
        end
        return
    end

    if GetDistanceToPoint(obj.Position) > 4.5 then
        -- interact range is short; close the gap on foot
        Dismount()
        if not IsMoving() then
            if Target.interactAttempts >= 2 then
                StraightTo(obj.Position)
            else
                PathTo(obj.Position)
            end
            Target.interactAttempts = Target.interactAttempts + 1
        end
        WaitUntil(function() return GetDistanceToPoint(obj.Position) <= 3 or not IsMoving() end, 10)
        StopMoving()
        if Target.interactAttempts > 4 and GetDistanceToPoint(obj.Position) > 6 then
            SkipCurrent("can't get within interact range")
        end
        return
    end

    Dismount()
    StopMoving()
    Svc.Targets.Target = obj
    yield("/wait 0.3")
    yield("/interact")
    Target.interactAttempts = Target.interactAttempts + 1

    local attuned = WaitUntil(function()
        return GameSaysAttuned(cur.aetherCurrentId) == true
    end, 6, 0.3)

    if attuned then
        MarkAttuned(cur)
        return
    end

    if UnlockCheck.mode == "fallback" then
        -- no unlock flag to read: wait out the animation, then trust the interaction
        -- (interact once more if the current is still targetable, in case the first one didn't register)
        WaitUntil(function()
            return not Svc.Condition[CharacterCondition.occupied] and not Svc.Condition[CharacterCondition.casting]
        end, 5)
        local stillThere = false
        pcall(function() stillThere = obj.IsTargetable end)
        if not stillThere or Target.interactAttempts >= 2 then
            MarkAttuned(cur)
        end
        return
    end

    if Target.interactAttempts >= 4 then
        SkipCurrent("interaction did not attune (story-locked?)")
    end
end

-- The nearest living hostile that is targeting us (the mob that aggroed), or nil.
function FindAggressor()
    local me = Svc.Objects.LocalPlayer
    if me == nil then return nil end
    local myId = nil
    pcall(function() myId = me.GameObjectId end)
    local best, bestDist = nil, math.huge
    for i = 0, Svc.Objects.Length - 1 do
        local obj = Svc.Objects[i]
        if obj ~= nil then
            local ok, isAggressor = pcall(function()
                return obj.IsTargetable and not obj.IsDead and obj:IsHostile()
                    and (myId == nil or obj.TargetObjectId == myId)
            end)
            if ok and isAggressor then
                local d = GetDistanceToPoint(obj.Position)
                if d < 50 and d < bestDist then
                    best, bestDist = obj, d
                end
            end
        end
    end
    return best
end

function EndCombat(reason)
    StopMoving()
    TurnOffCombatMods()
    ClearTarget()
    if Target ~= nil and CombatStartTime ~= nil then
        Target.startTime = Target.startTime + (os.clock() - CombatStartTime) -- don't count the fight against the skip timer
    end
    CombatStartTime = nil
    CombatNoTargetSince = nil
    yield("/wait 1")
    State = CharacterState.ready
    Log("State Change: Ready (" .. reason .. ")")
end

-- Aggro: dismount if needed, kill whatever is attacking us, then Ready() resumes the same current
-- (MoveToCurrent remounts once we're out of combat).
function HandleCombat()
    if not InCombat() or IsSwimming() then
        EndCombat("combat over")
        if Target ~= nil then
            Echo("Fight over, resuming " .. CurrentLabel(Target.current.zone, Target.current), "all")
        end
        return
    end

    local now = os.clock()
    if CombatStartTime == nil then
        CombatStartTime = now
        StopMoving()
        Echo("Aggro! " .. (IsMounted() and "Dismounting to fight." or "Fighting back."), "all")
    end

    if IsMounted() then
        StopMoving()
        Dismount()
        return
    end

    TurnOnCombatMods()

    local t = Svc.Targets.Target
    local needTarget = t == nil
    if not needTarget then
        pcall(function() needTarget = t.IsDead or not t.IsTargetable end)
    end
    if needTarget then
        local enemy = FindAggressor()
        if enemy ~= nil then
            Svc.Targets.Target = enemy
        else
            yield("/battletarget")
        end
    end

    -- can't find anything to hit (aggro from out of reach / an unattackable mob) or the fight drags on:
    -- give up for a while and keep travelling instead of standing here forever
    if Svc.Targets.Target == nil then
        CombatNoTargetSince = CombatNoTargetSince or now
    else
        CombatNoTargetSince = nil
    end
    if (CombatNoTargetSince ~= nil and now - CombatNoTargetSince > 15) or now - CombatStartTime > MaxFightSeconds then
        Echo("Can't finish this fight - moving on and ignoring combat for " .. CombatIgnoreSeconds .. "s.", "summary")
        CombatIgnoreUntil = now + CombatIgnoreSeconds
        EndCombat("gave up fighting")
        return
    end

    -- without BMR following the target, close the distance ourselves
    if DodgingPlugin ~= "BMR" and Svc.Targets.Target ~= nil then
        local t = Svc.Targets.Target
        local reach = MaxDistance + t.HitboxRadius + Svc.Objects.LocalPlayer.HitboxRadius
        if GetDistanceToPointFlat(t.Position) > reach then
            if not IsMoving() then
                yield("/vnav movetarget")
            end
        else
            StopMoving()
        end
    end
    yield("/wait 0.5")
end

function HandleDeath()
    StopMoving()
    TurnOffCombatMods()
    CombatStartTime = nil
    if Svc.Condition[CharacterCondition.dead] then
        if not DeathAnnounced then
            DeathAnnounced = true
            Echo("You died.", "summary")
        end
        if Addons.GetAddon("SelectYesno").Ready then
            local text = ""
            pcall(function() text = Addons.GetAddon("SelectYesno"):GetNode(1, 2).Text end)
            local lower = string.lower(text or "")
            if lower:find("raise") or lower:find("resurrect") or ReturnOnDeath then
                yield("/callback SelectYesno true 0")
            end
        end
        yield("/wait 1")
    else
        DeathAnnounced = false
        State = CharacterState.ready
        Log("State Change: Ready (alive)")
    end
end

function Finished()
    StopScript = true
end

-- One main-loop tick: dead/combat detection, then the current state's step.
function Tick()
    if not IPC.vnavmesh.IsReady() then
        Log("Waiting for vnavmesh to build...")
        WaitUntil(function() return IPC.vnavmesh.IsReady() end, 600, 1)
    end

    if Svc.Condition[CharacterCondition.dead] then
        if State ~= CharacterState.dead then
            State = CharacterState.dead
            Log("State Change: Dead")
        end
        State()
        return
    end

    -- loading screens / just after a teleport: the player object may not exist yet
    if not PlayerReady() then
        return
    end

    -- aggro (mounted or not): stop, dismount, kill it, then resume. Not while swimming (no actions work
    -- in water) or right after giving up on an unwinnable fight.
    if CanFight and State ~= CharacterState.combat and State ~= CharacterState.dead
        and InCombat() and not IsSwimming() and os.clock() >= CombatIgnoreUntil then
        State = CharacterState.combat
        Log("State Change: Combat")
    end

    if Player.Entity.IsCasting
        or Svc.Condition[CharacterCondition.betweenAreas]
        or Svc.Condition[CharacterCondition.betweenAreasForDuty]
        or Svc.Condition[CharacterCondition.jumping48]
        or Svc.Condition[CharacterCondition.jumping61]
        or Svc.Condition[CharacterCondition.mounting57]
        or Svc.Condition[CharacterCondition.mounting64]
        or Svc.Condition[CharacterCondition.beingMoved]
        or IPC.Lifestream.IsBusy() then
        return
    end

    State()
end

-- SND only says "Error executing Lua function" without the line. Run each tick protected: the real
-- error + stack trace goes to chat and /xllog, the script resets to Ready and carries on. It only
-- stops if errors keep happening (5 within a minute).
function RunTick()
    if not CanCatchErrors then
        Tick()
        return
    end
    local traceback = (debug ~= nil and debug.traceback) or function(e) return tostring(e) end
    local ok, err = xpcall(Tick, traceback)
    if ok then return end

    local text = tostring(err)
    Dalamud.Log("[AETHER] SCRIPT ERROR: " .. text)
    yield("/echo [AETHER] Script error (full trace in /xllog):")
    local shown = 0
    for line in string.gmatch(text, "[^\n]+") do
        if shown < 4 then
            yield("/echo   " .. line)
            shown = shown + 1
        end
    end

    local now = os.clock()
    table.insert(RecentErrors, now)
    while #RecentErrors > 0 and now - RecentErrors[1] > 60 do
        table.remove(RecentErrors, 1)
    end
    if #RecentErrors >= 5 then
        yield("/echo [AETHER] Too many errors in a minute, stopping.")
        StopScript = true
        return
    end
    pcall(StopMoving)
    pcall(DisableCombatPlugins)
    CombatStartTime = nil
    State = CharacterState.ready
    yield("/wait 2")
end

CharacterState = {
    ready = Ready,
    moveToCurrent = MoveToCurrent,
    attune = AttuneCurrent,
    combat = HandleCombat,
    dead = HandleDeath,
    finished = Finished
}

--#endregion States

--#region Main

-- Config
ExpansionChoice = Config.Get("Expansion")
ZoneChoice = Config.Get("Zone")
ZoneListText = Config.Get("Zone list")
MountToUse = Config.Get("Mount")
if MountToUse == nil or MountToUse == "" then MountToUse = "mount roulette" end
FightBack = Config.Get("Fight back when attacked?")
BossModPreset = Config.Get("BossMod preset") or ""
UseTeleports = Config.Get("Use aetheryte teleports?")
TeleportOnlyZonesText = Config.Get("Teleport-only zones")
ReturnOnDeath = Config.Get("Return on death?")
SkipAfterSeconds = tonumber(Config.Get("Seconds before skipping a current")) or 180
EchoMode = Config.Get("Echo logs")

-- Tunables
TeleportPenalty = 150   -- yalms of riding a teleport is "worth" (cast + load screen)
WaterTeleportDelay = 4  -- seconds of swimming before trying to teleport out of the water
MaxFightSeconds = 120   -- give up on a fight that lasts longer than this
CombatIgnoreSeconds = 20 -- after giving up, keep travelling (no fighting) for this long

-- Runtime state
StopScript = false
State = CharacterState.ready
Target = nil
ZoneIndex = 1
AttunedThisRun = 0
CombatModsOn = false
CombatStartTime = nil
CombatNoTargetSince = nil
CombatIgnoreUntil = 0
DeathAnnounced = false
WarnedNoPreset = false
LastTeleportTime = 0
MountBlockedUntil = 0
RecentErrors = {}
LastStuckCheckTime = os.clock()
LastStuckCheckPosition = GetPlayerPosition()
MaxDistance = 3

if not HasPlugin("vnavmesh") then
    yield("/echo [AETHER] vnavmesh is not installed. Stopping.")
    return
end
if not HasPlugin("Lifestream") then
    yield("/echo [AETHER] Lifestream is not installed. Stopping.")
    return
end
if HasPlugin("TextAdvance") then
    yield("/at y") -- auto-advance any dialog (death prompts, NPC chatter)
end

Installed = {
    Wrath = HasPlugin("WrathCombo") or HasPlugin("Wrath"),
    RotationSolver = HasPlugin("RotationSolver"),
    BossModReborn = HasPlugin("BossModReborn"),
    BossMod = HasPlugin("BossMod"),
}
-- nothing may auto-attack (and so dismount us) while we travel; combat mode turns them back on
DisableCombatPlugins()

-- Rotation plugin
local rotationConfig = Config.Get("Rotation Plugin")
RotationPlugin = "None"
if FightBack then
    local hasWrath = HasPlugin("WrathCombo") or HasPlugin("Wrath")
    if (rotationConfig == "Any" or rotationConfig == "Wrath") and hasWrath then
        RotationPlugin = "Wrath"
    elseif (rotationConfig == "Any" or rotationConfig == "RotationSolver") and HasPlugin("RotationSolver") then
        RotationPlugin = "RSR"
    elseif (rotationConfig == "Any" or rotationConfig == "BossModReborn") and HasPlugin("BossModReborn") then
        RotationPlugin = "BMR"
    elseif (rotationConfig == "Any" or rotationConfig == "BossMod") and HasPlugin("BossMod") then
        RotationPlugin = "VBM"
    end
    if RotationPlugin == "None" and rotationConfig ~= "None" then
        Echo("No rotation plugin found - you won't attack back when mobs aggro you.", "summary")
    end
end

-- Dodging plugin
local dodgeConfig = Config.Get("Dodging Plugin")
DodgingPlugin = "None"
if FightBack then
    if (dodgeConfig == "Any" or dodgeConfig == "BossModReborn") and HasPlugin("BossModReborn") then
        DodgingPlugin = "BMR"
    elseif (dodgeConfig == "Any" or dodgeConfig == "BossMod") and HasPlugin("BossMod") then
        DodgingPlugin = "VBM"
    end
end
Log("Rotation: " .. RotationPlugin .. ", Dodging: " .. DodgingPlugin)

-- dismounting only makes sense if something will actually kill the mob
CanFight = FightBack and RotationPlugin ~= "None"
if FightBack and not CanFight then
    Echo("Fight back is on but no rotation plugin is available - mobs will be ignored (you'll keep riding).", "summary")
end

-- Error catching needs yield() to work inside xpcall (Lua 5.4 allows it; probe in case this host doesn't).
CanCatchErrors = pcall(function() yield("/wait 0.01") end)
Log("Error catching: " .. tostring(CanCatchErrors))

ZoneQueue = BuildZoneQueue()
if #ZoneQueue == 0 then
    Echo("Nothing to do - check the Expansion / Zone settings.", "summary")
    return
end

InitUnlockCheck(ZoneQueue[1].currents[1].aetherCurrentId)
PrepareZones()

local total, owned = 0, 0
for _, zone in ipairs(ZoneQueue) do
    for _, cur in ipairs(zone.currents) do
        total = total + 1
        if cur.status == "owned" then owned = owned + 1 end
    end
end
if UnlockCheck.mode == "unlockstate" then
    Echo(#ZoneQueue .. " zone(s), " .. total .. " field currents, " .. owned .. " already attuned, " .. (total - owned) .. " to collect.", "summary")
else
    Echo(#ZoneQueue .. " zone(s), " .. total .. " field currents. Can't read your attuned list in this SND build - visiting all of them (owned ones are skipped on sight).", "summary")
end
ReportZones("Status before starting:")

while not StopScript do
    RunTick()
    yield("/wait 0.1")
end

StopMoving()
DisableCombatPlugins()

-- Final report
ReportZones("Status after this run:")
local attunedCount, ownedCount, skipped = 0, 0, {}
for _, zone in ipairs(ZoneQueue) do
    for _, cur in ipairs(zone.currents) do
        if cur.status == "attuned" then
            attunedCount = attunedCount + 1
        elseif cur.status == "owned" then
            ownedCount = ownedCount + 1
        elseif cur.status == "skipped" then
            table.insert(skipped, cur)
        end
    end
end
Echo("Finished. Attuned " .. attunedCount .. " this run, " .. ownedCount .. " already had, " .. #skipped .. " skipped.", "summary")
if UnlockCheck.mode ~= "unlockstate" then
    -- without the game's unlock list ReportZones can't name the missing ones, so list the skips here
    for _, cur in ipairs(skipped) do
        Echo("  Skipped: " .. CurrentLabel(cur.zone, cur) .. " [" .. tostring(cur.skipReason) .. "]", "summary")
    end
end

--#endregion Main
