Author: Byrth

Version: 3.34 (AB patched 1: bug fixes and performance, see CHANGES-AB.md)

Date: 20/9/15 (original). Docs refreshed to match the code.

Battlemod, packet version

Abbreviation: //bm

Commands:

Toggles:  
* simplify - Condenses battle text using custom messages (Default: True)
* condensetargets - Collapse similar messages with multiple targets (Default: True)
    * targetnumber - Toggle condensed target number display (Default: True)
    * condensetargetname - Toggle target name condensation (Default: False)
    * oxford - Toggle use of oxford comma (Default: True)
    * commamode - Toggle comma-only mode (Default: False)
* condensedamage - Collapses similar damage messages with the same target (Default: True)
    * swingnumber - Toggle condensed damage number display (Default: True)
    * sumdamage - Sums condensed damage if true, comma-separated if false (Default: True)
    * condensecrits - Condenses critical hits and normal hits together (Default: False)
* cancelmulti - Cancels multiple consecutive identical lines (Default: True)
* showownernames - Shows the name of the owner on pet messages (Default: False)
* crafting - Toggle early display of crafting results (Default: True)
* showblocks - Shows if a hit was blocked with a shield (Default: True)
* showguards - Shows if a hit was guarded (Default: True)
* showcritws - Shows if a weapon skill or mob ability was a critical hit (Default: False)
* showrollinfo - Shows lucky/unlucky corsair rolls (Default: False)

Utilities:  
* colortest - Shows the possible colors (1-508) for use with the settings file
* reload - Reloads the settings file
* unload - unloads Battlemod
* help - shows a menu of these commands in game

Purpose: To allow chat log customization.

Settings Files:  
The settings files for battlemod are composed of 3 to 25 xml files (depending on how much you like unique filters). XML files can be opened with Notepad, edited, and saved safely. If you are going to "Save As..." an xml from Notepad, be sure to change "Text Documents (.txt)" to "All Files" file type and make sure the file ends in ".xml"  

* data/settings.xml         - contains basic flags that control the features of the program.  
* data/colors.xml           - contains all the color codes relevant to the program, which can be adjusted using colors from the colortext command.  
* filters/filters.xml       - contains the chat filter settings and is explained more thoroughly therein.  
* filters/filters-<job>.xml - Several examples are provided, but these are specific filter files that will load for your individual jobs. You can use this to, for instance, make sure your healing jobs can always see damage taken (by unfiltering the <monsters></monsters> section or make sure your zerg jobs don't have to see the entire alliance's damage spam. The filter file is organized by actor, so if you wanted to filter by target you would have to go through each class of actor and change the setting that affected the given target.  
