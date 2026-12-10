# ComfyWorldChat

A lightweight World channel spam filter for **World of Warcraft 1.12.1 (Vanilla)**, designed to work cleanly alongside **pfUI** or the default Blizzard UI without touching your 7 Blizzard chat tabs.

**Author:** Libiella  
**Version:** 0.9 beta

## Features

* **Toggleable Filtered Chat Window**: Keeps your World chat clean while moving filtered messages into a standalone, movable, resizable window with live counters (`Filtered (N of TOTAL = P%)`).
* **5 Filter Categories**:
  * **Duplicates (20-minute rolling window)**: Catches repeated messages per player (normalized for case, extra spaces, and trailing punctuation).
  * **Rage Bait**: Filter by **player name** or annoying keywords.
  * **Guild Spam**: Filter guild recruitment macros.
  * **Trade**: Filter `WTS`/`WTB`/`WTT`, gold prices, enchanting, and crafting spam.
  * **LFG**: Filter group/raid/dungeon/summon spam.
* **Trigger-Word Highlighting**: Color-codes the exact word or player name that triggered a filter so you always know why a message was moved.
* **Editable Keyword Lists with `#` Comments**: Edit any category in-game (one entry per line); lines starting with `#` are ignored and preserved as comments.
* **Bypass Toggles**: Optionally never filter your own messages, Friends, or Guildmates.
* **pfUI Compatible**: Hooks `ChatFrame_OnEvent` before `AddMessage`, preserving pfUI's URL copy, class colors, timestamps, and styling.

## Installation

1. Click **Code → Download ZIP** (or clone this repository).
2. Extract the folder into your WoW AddOns directory:
   ```
   <WoW Folder>\Interface\AddOns\ComfyWorldChat\
   ```
   Make sure the folder is named **`ComfyWorldChat`** (remove `-main` if downloaded as a ZIP) and contains `ComfyWorldChat.toc` directly inside it.
3. Enable **ComfyWorldChat** in the character select AddOns menu.

## Usage & Slash Commands

* Click the floating **`Filtered (N of TOTAL = P%)`** button to toggle the Filtered Chat window (drag it anywhere on screen).
* Use the bottom toolbar inside the window to edit **LFG Keys**, **Guild Spam**, **Trade Keys**, **Rage Bait**, **Options**, or **Clear** the log & counters.

| Command | Description |
| --- | --- |
| `/cwc show` | Toggle the Filtered Chat window |
| `/cwc lfg [keyword]` | Open LFG editor or quick-add a keyword |
| `/cwc guild [keyword]` | Open Guild Spam editor or quick-add a keyword |
| `/cwc trade [keyword]` | Open Trade editor or quick-add a keyword |
| `/cwc bait [entry]` | Open Rage Bait editor or quick-add a keyword or player name |
| `/cwc opt` | Open Options window |
| `/cwc clear` | Clear Filtered Chat log, counters, and duplicate memory |
