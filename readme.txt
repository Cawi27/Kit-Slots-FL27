==========================================================================
 KIT SLOTS - Dynamic kit slots for SP Football Life 2027        v1.3.1
 Sider Lua module (kit_slots.lua)
==========================================================================

WHAT IT DOES
------------
In the kit selection screen, the game shows a fixed number of kit slots
per team. When a team has fewer kitserver kits than slots, the extra slots
show empty / default (blue or white) kits. When it has more kits than
slots, the extra kits have no slot.

This module adjusts the number of player kit slots of each team
AUTOMATICALLY, based on the kits you have in the kitserver:

  - Teams listed in content\kits\map.txt get exactly as many player slots
    as they have CURRENT SEASON kits (minimum 2, maximum 9).
  - Teams that are NOT in map.txt keep the game's default number of slots.
  - The goalkeeper slot is not changed.
  - NEW in v1.3 (optional, OFF by default): support for the few teams
    that use GENERIC kits in the FL27 data (team ids 0, 199, 200, 899,
    1386) when you license them in Teams.bin, see "GENERIC TEAMS" below.

You do NOT need any "unlock more kit slots" mod with it (no CPK to install).


WHICH KITS ARE COUNTED
----------------------
By default (COUNT_MODE = "current"), the module reads the order.ini file of
each team and only counts the lines that:
  - start with "p" (p1, p2, p3, p1x1, p1-alt...), and
  - are NOT in a subfolder.

Example of order.ini:

    p1                    <- counted
    p1x1                  <- counted
    p2                    <- counted
    p3                    <- counted
    2024-25/p1            <- ignored (old season)
    [uefa]
    uefa/p1-uefa          <- ignored (competition kit)
    [betclic]
    betclic/p1-betclic    <- ignored (competition kit)

=> 4 player slots for this team.

Goalkeeper kits (g1, g2... in gk_order.ini) are never counted.
A line is only counted if its folder contains a config.txt (same rule as
the kitserver).


REQUIREMENTS
------------
  - SP Football Life 2027 with Sider 7.x (SiderAddons folder)
  - The SP kitserver (modules\common\kits.lua) with its kits in
    SiderAddons\content\kits\ (map.txt + one folder per team with order.ini)
  - In sider.ini: livecpk.enabled = 1 and lua.enabled = 1 (default in FL27)


INSTALLATION
------------
1. Copy kit_slots.lua into:

       <FL27 folder>\SiderAddons\modules\

   (example: E:\SP Football Life 2027\SiderAddons\modules\kit_slots.lua)

2. Open <FL27 folder>\SiderAddons\sider.ini with Notepad and add this line
   just AFTER the kitserver line  lua.module = "common\kits.lua" :

       lua.module = "kit_slots.lua"

   It must look like this:

       lua.module = "common\kits.lua"
       lua.module = "kit_slots.lua"

3. Start the game ONCE, then close it.
   During this first launch, the module saves a copy of the original game
   files (UniColor.bin and UniformParameter.bin) into content\kits\.
   Nothing changes in the game yet.

4. Start the game again: the kit slots now follow your kitserver kits.


HOW IT WORKS (TECHNICAL)
------------------------
The number of kit slots of a team comes from UniColor.bin, and the kit
parameters of every slot come from UniformParameter.bin.

  - First launch: the module catches both files when the game loads them
    and saves them as:
        content\kits\kit_slots_UniColor_base.bin
        content\kits\kit_slots_UniformParameter_base.bin
  - Every next launch: it reads map.txt and every order.ini, then builds:
        content\kits\kit_slots_UniColor.bin
            -> number of player slots per team
        content\kits\kit_slots_UniformParameter.bin
            -> adds the missing 3rd...9th kit entries (copied from the 1st
               kit; the kitserver replaces them with your real kits)
    and gives these two files to the game instead of the original ones
    (Sider livecpk). The original game files are never modified.
  - For the extra slots, the module also serves the kitserver's dummy.bin
    for the *_DEF_3rd..9th_realUni.bin files, like the kitserver does for
    the 1st/2nd kits.

GENERIC TEAMS (v1.3, experimental)
-----------------------------------
A few FL27 teams (ids 0, 199, 200, 899, 1386) use generic kits in the game
data: their entries are named NNN_DEF_1st.bin instead of
NNN_DEF_1st_realUni.bin, and they have no record in UniColor.bin.
Licensing the team in Teams.bin does NOT change that: the kit slots come
from UniColor.bin and UniformParameter.bin, not from Teams.bin.
v1.2 skipped these teams ("no 1st entry, skipped" in sider.log).

The team must be LICENSED in your Teams.bin (otherwise the game ignores
the real kit entries and the kits do not load). OFF by default.
With GENERIC_TEAMS = true, when such a team has more than 2
current season kits, the module:
  - adds a record for the team in UniColor.bin (only if
    ADD_UNICOLOR_RECORDS = true),
  - adds the real kit entries NNN_DEF_1st..Nth_realUni.bin and
    NNN_DEF_GK1st_realUni.bin (parameters copied from another team, then
    replaced by the kitserver with your kits),
  - serves dummy.bin for all these real kit files.
In sider.log you will see for example:
    [kit_slots.lua] UniColor team 199: new record, 7 player slots
    [kit_slots.lua] UniformParameter team 199: generic kits -> +8 real kit entry(ies) (1st to 7th + GK)
Make sure the team has a goalkeeper kit in the kitserver (g1), otherwise
the GK kit of the template team may show. 

The module writes its messages in SiderAddons\sider.log, lines starting with
[kit_slots.lua], for example:
    [kit_slots.lua] UniColor team 1944: 3 -> 4 player slots
    [kit_slots.lua] UniformParameter team 1944: +1 entry(ies) (up to 4th)


GOOD TO KNOW
------------
  - The number of slots is set when the game starts. If you add or remove
    kits, restart the game.
  - After a patch update (new teams or new kit data), delete the two
    kit_slots_*_base.bin files in content\kits\ and do steps 3 and 4 again.
  - Max 9 player slots per team (limit of the game's UniColor format).
    Other kits (old seasons, competitions) are still available with the
    kitserver keys, as before.
  - In exhibition, the kitserver fills the slots in the order of order.ini,
    so put your current season kits (p1, p2...) at the top of the file.


SETTINGS (top of kit_slots.lua, open with Notepad)
-------------------------------------------------
  COUNT_MODE       = "current"  only current season kits (default, see above)
                     "all"      every kit of order.ini (all sections)
                     "default"  only the kits before the first [section]
  CURRENT_PREFIX   = "p"        prefix of the player kits in "current" mode
  MIN_PLAYER_SLOTS = 2          minimum player slots (home + away)
  MAX_PLAYER_SLOTS = 9          maximum player slots
  GENERIC_TEAMS    = false      skip the generic teams (default, v1.2 behaviour)
                     true       handle them (team licensed in Teams.bin)
  ADD_UNICOLOR_RECORDS = false  never change the size of UniColor.bin (default)
                     true       add a record for teams that have none
                                (experimental: kits may not load)


UNINSTALL
---------
  1. Remove the line  lua.module = "kit_slots.lua"  from sider.ini.
  2. Delete kit_slots.lua from SiderAddons\modules\.
  3. Delete the kit_slots_*.bin files from SiderAddons\content\kits\.
     (dummy.bin belongs to the kitserver: do NOT delete it.)


TROUBLESHOOTING
---------------
  - Extra slots show a blue/white default kit:
      check sider.log for "[kit_slots.lua]" lines. If you see
      "no cache yet", restart the game once more.
  - A team keeps its default slots:
      check that the team is in content\kits\map.txt and that its kits
      have a config.txt.
  - "no 1st entry, skipped" in sider.log:
      the team has no kit entry at all in UniformParameter.bin, or
      GENERIC_TEAMS = false.
  - The game was updated and kits look wrong:
      delete content\kits\kit_slots_*_base.bin and restart twice.


CREDITS
-------
  - Sider and the original kitserver: juce
  - SP Football Life kitserver (kits.lua): juce and zlac
  - All Makers for the original idea
  - Kit slots module: made for the SP Football Life 2027 community
==========================================================================
