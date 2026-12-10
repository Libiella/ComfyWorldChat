-- ComfyWorldChat: World channel spam router & duplicate filter for Vanilla 1.12.1 (Lua 5.0)

ComfyWorldChat = {}
local CWC = ComfyWorldChat

-- Default configuration
local DEFAULTS = {
  lfgKeywords = {
    "lfm",
    "lfg",
    "dps",
    "heal",
    "tank",
    "summon",
    "LF1M",
    "LF2M",
    "LF3M",
    "LF1",
    "LF2",
    "LF3",
    "T_A_X_I",
    "arena",
    "2v2",
    "3v3",
    "5v5",
    "que_",
    "bwl",
    "mc",
    "dmw",
    "dme",
    "dmn",
    "tribute",
    "brd",
    "ubrs",
    "lbrs",
    "onyxia",
    "attune",
    "escort",
    "ZG",
  },
  guildKeywords = {
    "Secret_Hideout",
    "Fika",
    "Solstice",
    "Frostwolf_Clan",
    "Albores",
    "Skull_Emoji",
    "GTD",
    "Bananenrepublik",
    "The_Cult",
    "The_Gathering",
    "Ostatni_Bastion",
    "Oktagon",
    "Smokey_Tokers",
    "MEGAPANZAS",
    "LIONHEART",
    "Caminantes",
    "Nerds_Of_A_Feather",
    "Polska",
    "BRUTAL",
    "Die_Gilde",
    "Griefers_Inc",
    "CuHuu_TrakTop",
    "CUHUU_TPAKTOP",
    "The_Ashen_Banner",
    "Beastmaster",
    "Império_BR",
    "Continuum",
    "The_Spinning_Wheel",
    "Bastión_de_Guerra",
    "Avalon",
    "EL_AZOTE",
  },
  tradeKeywords = {
    "wts",
    "wtb",
    "wtt",
    "selling",
    "buying",
    "enchant",
    "craft",
    "0g",
    "1g",
    "2g",
    "3g",
    "4g",
    "5g",
    "6g",
    "7g",
    "8g",
    "9g",
    "gold",
    "engineer",
    "JC",
    "smith",
  },
  baitKeywords = {
    "forever",
    "_mom",
    "mom_",
    "dad",
    "_unc",
    "unc_",
    "Ollie",
    "Ollietwist",
  },
  duplicateWindow = 1200, -- 20 minutes in seconds
  bypassSelf = true,
  bypassFriends = true,
  bypassGuild = true,
}

local MAX_LOG_ENTRIES = 250

-- Runtime state
local dupeMemory = {}      -- dupeMemory[senderLower][normalizedMsg] = timestamp
local friendSet = {}       -- friendSet[nameLower] = true
local guildSet = {}        -- guildSet[nameLower] = true
CWC.logs = { ALL = {}, LFG = {}, GUILD = {}, TRADE = {}, BAIT = {}, DUPE = {} }
CWC.stats = { TOTAL = 0, ALL = 0, LFG = 0, GUILD = 0, TRADE = 0, BAIT = 0, DUPE = 0 }

-- Per-event deduplication across multiple ChatFrames in the same tick
local lastEventTime = 0
local lastEventSender = nil
local lastEventMsg = nil
local lastEventResult = nil
local lastEventKeyword = nil
local lastEventRouted = false

-- Helper: print addon message to DEFAULT_CHAT_FRAME
function CWC:Print(msg)
  if DEFAULT_CHAT_FRAME then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffcc[ComfyWorldChat]|r " .. tostring(msg))
  end
end

-- Helper: trim leading/trailing whitespace
local function Trim(s)
  if not s then return "" end
  return string.gsub(s, "^%s*(.-)%s*$", "%1")
end

-- Helper: strip WoW color/link escape codes for cleaner matching/duplicate checks
local function StripLinks(text)
  if not text then return "" end
  text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
  text = string.gsub(text, "|r", "")
  text = string.gsub(text, "|H.-|h(.-)|h", "%1")
  return text
end

-- Normalize message for duplicate detection:
-- lowercase, strip links/colors, collapse whitespace, strip trailing punctuation
local function NormalizeForDupe(msg)
  local s = StripLinks(msg)
  s = string.lower(s)
  s = string.gsub(s, "%s+", " ")
  s = Trim(s)
  s = string.gsub(s, "[%.!,%?%-%_~%*]+$", "")
  s = Trim(s)
  return s
end

-- Highlight all plain-text occurrences of keyword in msg without breaking |H...|h links
local function HighlightKeyword(msg, keyword, hlColor, baseColor)
  if not msg or not keyword or keyword == "" then
    return msg or ""
  end

  local lowerKw = string.gsub(string.lower(keyword), "_", " ")
  local kwLen = string.len(lowerKw)
  if kwLen == 0 then return msg end

  local out = ""
  local pos = 1
  local msgLen = string.len(msg)

  while pos <= msgLen do
    -- Skip over hyperlinks |cxxxxxxxx|H...|h[...]|h|r or |H...|h[...]|h
    local linkStart, linkEnd = string.find(msg, "|c%x%x%x%x%x%x%x%x|H.-|h.-|h|r", pos)
    if not linkStart then
      linkStart, linkEnd = string.find(msg, "|H.-|h.-|h", pos)
    end

    local segEnd = msgLen
    if linkStart and linkStart == pos then
      out = out .. string.sub(msg, linkStart, linkEnd)
      pos = linkEnd + 1
    else
      if linkStart then
        segEnd = linkStart - 1
      end
      local segment = string.sub(msg, pos, segEnd)
      local lowerSeg = string.lower(segment)
      local segPos = 1
      local sLen = string.len(segment)

      while segPos <= sLen do
        local mStart, mEnd = string.find(lowerSeg, lowerKw, segPos, true)
        if mStart then
          out = out .. string.sub(segment, segPos, mStart - 1)
          out = out .. hlColor .. string.sub(segment, mStart, mEnd) .. baseColor
          segPos = mEnd + 1
        else
          out = out .. string.sub(segment, segPos, sLen)
          break
        end
      end

      pos = segEnd + 1
    end
  end

  return out
end

-- Merge any newly added default keywords into an existing user's list without
-- overwriting their edits or re-adding defaults they intentionally removed.
local function MergeDefaultKeywords(catKey, userList, defaultList)
  if not ComfyWorldChatDB.seenDefaults then
    ComfyWorldChatDB.seenDefaults = {}
  end
  if not ComfyWorldChatDB.seenDefaults[catKey] then
    ComfyWorldChatDB.seenDefaults[catKey] = {}
  end
  local seen = ComfyWorldChatDB.seenDefaults[catKey]

  -- Index user's current list (normalizing spaces to _ for duplicate detection)
  local existing = {}
  for i = 1, table.getn(userList) do
    local entry = userList[i]
    if entry and entry ~= "" and string.sub(Trim(entry), 1, 1) ~= "#" then
      local norm = string.gsub(string.lower(entry), " ", "_")
      existing[norm] = true
    end
  end

  local added = 0
  for i = 1, table.getn(defaultList) do
    local kw = defaultList[i]
    local norm = string.gsub(string.lower(kw), " ", "_")
    if not seen[norm] then
      seen[norm] = true
      if not existing[norm] then
        table.insert(userList, kw)
        existing[norm] = true
        added = added + 1
      end
    end
  end
  return added
end

-- Initialize SavedVariables with defaults and merge any new defaults on addon updates
local function InitDB()
  if not ComfyWorldChatDB then
    ComfyWorldChatDB = {}
  end

  local isFresh = (not ComfyWorldChatDB.lfgKeywords)
  if not ComfyWorldChatDB.lfgKeywords then ComfyWorldChatDB.lfgKeywords = {} end
  if not ComfyWorldChatDB.guildKeywords then ComfyWorldChatDB.guildKeywords = {} end
  if not ComfyWorldChatDB.tradeKeywords then ComfyWorldChatDB.tradeKeywords = {} end
  if not ComfyWorldChatDB.baitKeywords then ComfyWorldChatDB.baitKeywords = {} end

  local totalAdded = 0
  totalAdded = totalAdded + MergeDefaultKeywords("lfg", ComfyWorldChatDB.lfgKeywords, DEFAULTS.lfgKeywords)
  totalAdded = totalAdded + MergeDefaultKeywords("guild", ComfyWorldChatDB.guildKeywords, DEFAULTS.guildKeywords)
  totalAdded = totalAdded + MergeDefaultKeywords("trade", ComfyWorldChatDB.tradeKeywords, DEFAULTS.tradeKeywords)
  totalAdded = totalAdded + MergeDefaultKeywords("bait", ComfyWorldChatDB.baitKeywords, DEFAULTS.baitKeywords)

  if not isFresh and totalAdded > 0 then
    CWC:Print("Added " .. totalAdded .. " new default keyword(s) from update.")
  end

  if ComfyWorldChatDB.duplicateWindow == nil then
    ComfyWorldChatDB.duplicateWindow = DEFAULTS.duplicateWindow
  end
  if ComfyWorldChatDB.bypassSelf == nil then
    ComfyWorldChatDB.bypassSelf = DEFAULTS.bypassSelf
  end
  if ComfyWorldChatDB.bypassFriends == nil then
    ComfyWorldChatDB.bypassFriends = DEFAULTS.bypassFriends
  end
  if ComfyWorldChatDB.bypassGuild == nil then
    ComfyWorldChatDB.bypassGuild = DEFAULTS.bypassGuild
  end
end

-- Refresh cached friend list
local function RefreshFriends()
  friendSet = {}
  local num = GetNumFriends() or 0
  for i = 1, num do
    local name = GetFriendInfo(i)
    if name then
      friendSet[string.lower(name)] = true
    end
  end
end

-- Refresh cached guild roster
local function RefreshGuild()
  guildSet = {}
  if not IsInGuild() then return end
  local num = GetNumGuildMembers(true) or 0
  for i = 1, num do
    local name = GetGuildRosterInfo(i)
    if name then
      guildSet[string.lower(name)] = true
    end
  end
end

-- Check if sender should bypass filtering
local function ShouldBypass(sender)
  if not sender or sender == "" then return false end
  local lowerSender = string.lower(sender)

  if ComfyWorldChatDB.bypassSelf then
    local playerName = UnitName("player")
    if playerName and lowerSender == string.lower(playerName) then
      return true
    end
  end

  if ComfyWorldChatDB.bypassFriends and friendSet[lowerSender] then
    return true
  end

  if ComfyWorldChatDB.bypassGuild and guildSet[lowerSender] then
    return true
  end

  return false
end

-- Check if message is a duplicate within the rolling window (and record it)
local function IsDuplicate(sender, msg)
  local now = GetTime()
  local window = ComfyWorldChatDB.duplicateWindow or 1200
  local senderKey = string.lower(sender or "")
  local norm = NormalizeForDupe(msg)
  if norm == "" then return false end

  local entry = dupeMemory[senderKey]
  if not entry then
    entry = {}
    dupeMemory[senderKey] = entry
  else
    for k, ts in pairs(entry) do
      if (now - ts) > window then
        entry[k] = nil
      end
    end
  end

  local prevTs = entry[norm]
  if prevTs and (now - prevTs) <= window then
    -- Ignore sub-second duplicate calls from multiple ChatFrames handling the same event
    if (now - prevTs) < 0.5 then
      return false
    end
    entry[norm] = now
    return true
  end

  entry[norm] = now
  return false
end

-- Check if message (or optionally sender name) matches any keyword in a list;
-- skips comment lines starting with '#'. Returns (matchedKeyword, isSenderMatch) or (nil, false).
local function MatchesKeywordList(msg, list, sender)
  if not list then return nil, false end
  local count = table.getn(list)
  if count == 0 then return nil, false end

  local lowerMsg = string.lower(StripLinks(msg))
  local lowerSender = sender and string.lower(sender) or nil

  for i = 1, count do
    local kw = list[i]
    if kw and kw ~= "" and string.sub(kw, 1, 1) ~= "#" then
      local lowerKw = string.gsub(string.lower(kw), "_", " ")
      if lowerSender and lowerSender == lowerKw then
        return kw, true
      end
      if string.find(lowerMsg, lowerKw, 1, true) then
        return kw, false
      end
    end
  end
  return nil, false
end

-- Format a filtered log entry for display in the custom window
function CWC:FormatFilteredEntry(entry)
  local tag, hlColor
  local baseColor = "|cffe8c8c8"

  if entry.category == "LFG" then
    tag = "|cff33ccff[LFG]|r"
    hlColor = "|cffffff00" -- bright yellow for LFG trigger word
  elseif entry.category == "GUILD" then
    tag = "|cffff8844[Guild]|r"
    hlColor = "|cffff4444" -- bright red for Guild Spam trigger word
  elseif entry.category == "TRADE" then
    tag = "|cff44ff88[Trade]|r"
    hlColor = "|cff44ff44" -- bright green for Trade trigger word
  elseif entry.category == "BAIT" then
    tag = "|cffff66cc[Bait]|r"
    hlColor = "|cffff33ff" -- bright magenta for Rage Bait trigger word/player
  else
    tag = "|cff999999[Dupe]|r"
    hlColor = "|cffffffff"
    baseColor = "|cffaaaaaa"
  end

  local displayMsg = entry.msg or ""
  if entry.keyword and entry.keyword ~= "" and not entry.isSenderMatch then
    displayMsg = HighlightKeyword(displayMsg, entry.keyword, hlColor, baseColor)
  end

  local timePrefix = "|cff888888[" .. (entry.timeStr or "00:00") .. "]|r "
  local senderColor = entry.isSenderMatch and hlColor or "|cffffffff"
  local senderLink = senderColor .. "|Hplayer:" .. entry.sender .. "|h[" .. entry.sender .. "]|h|r: "

  return timePrefix .. tag .. " " .. senderLink .. baseColor .. displayMsg .. "|r"
end

-- Record and route a filtered World message into our custom window
local function RouteMessage(category, keyword, isSenderMatch, msg, sender, chanNum, chanName)
  CWC.stats.ALL = (CWC.stats.ALL or 0) + 1
  if CWC.stats[category] ~= nil then
    CWC.stats[category] = CWC.stats[category] + 1
  end

  local entry = {
    category = category,
    keyword = keyword,
    isSenderMatch = isSenderMatch,
    msg = msg or "",
    sender = sender or "",
    chanNum = chanNum or 0,
    chanName = chanName or "World",
    timeStr = date("%H:%M"),
  }

  table.insert(CWC.logs.ALL, entry)
  if table.getn(CWC.logs.ALL) > MAX_LOG_ENTRIES then
    table.remove(CWC.logs.ALL, 1)
  end

  if CWC.logs[category] then
    table.insert(CWC.logs[category], entry)
    if table.getn(CWC.logs[category]) > MAX_LOG_ENTRIES then
      table.remove(CWC.logs[category], 1)
    end
  end

  if CWC.OnFilteredMessage then
    CWC:OnFilteredMessage(entry)
  end
  if CWC.UpdateCounters then
    CWC:UpdateCounters()
  end
end

-- Classify a World channel message; returns (category, matchedKeyword, isSenderMatch)
local function ClassifyWorldMessage(sender, msg)
  if ShouldBypass(sender) then
    return "PASS", nil, false
  end

  -- 1. Duplicate check first
  if IsDuplicate(sender, msg) then
    return "DUPE", nil, false
  end

  -- 2. Rage Bait (matches player names OR message keywords)
  local baitKw, isSender = MatchesKeywordList(msg, ComfyWorldChatDB.baitKeywords, sender)
  if baitKw then
    return "BAIT", baitKw, isSender
  end

  -- 3. Guild recruitment spam
  local guildKw = MatchesKeywordList(msg, ComfyWorldChatDB.guildKeywords)
  if guildKw then
    return "GUILD", guildKw, false
  end

  -- 4. Trade spam
  local tradeKw = MatchesKeywordList(msg, ComfyWorldChatDB.tradeKeywords)
  if tradeKw then
    return "TRADE", tradeKw, false
  end

  -- 5. LFG spam
  local lfgKw = MatchesKeywordList(msg, ComfyWorldChatDB.lfgKeywords)
  if lfgKw then
    return "LFG", lfgKw, false
  end

  return "PASS", nil, false
end

-- Hook ChatFrame_OnEvent to intercept World channel messages before AddMessage
local lastEventIsSender = false
local Orig_ChatFrame_OnEvent = ChatFrame_OnEvent
function ChatFrame_OnEvent(event)
  if event == "CHAT_MSG_CHANNEL" and arg9 and string.lower(arg9) == "world" then
    local msg = arg1 or ""
    local sender = arg2 or ""
    local chanNum = arg8 or 0
    local chanName = arg9 or "World"

    local now = GetTime()
    local sameEvent = (sender == lastEventSender and msg == lastEventMsg and (now - lastEventTime) < 0.25)
    if not sameEvent then
      lastEventTime = now
      lastEventSender = sender
      lastEventMsg = msg
      CWC.stats.TOTAL = (CWC.stats.TOTAL or 0) + 1
      lastEventResult, lastEventKeyword, lastEventIsSender = ClassifyWorldMessage(sender, msg)
      lastEventRouted = false
      if lastEventResult == "PASS" and CWC.UpdateCounters then
        CWC:UpdateCounters()
      end
    end

    if lastEventResult ~= "PASS" then
      if not lastEventRouted then
        lastEventRouted = true
        RouteMessage(lastEventResult, lastEventKeyword, lastEventIsSender, msg, sender, chanNum, chanName)
      end
      -- Suppress from the normal World chat frame
      return
    end
  end

  return Orig_ChatFrame_OnEvent(event)
end

-- Public helpers for adding/replacing keywords
local function GetKeywordList(listName)
  if listName == "guild" then
    return ComfyWorldChatDB.guildKeywords
  elseif listName == "trade" then
    return ComfyWorldChatDB.tradeKeywords
  elseif listName == "bait" then
    return ComfyWorldChatDB.baitKeywords
  end
  return ComfyWorldChatDB.lfgKeywords
end

function CWC:AddKeyword(listName, keyword)
  keyword = string.gsub(keyword or "", "\r", "")
  if Trim(keyword) == "" then return false end
  keyword = string.gsub(keyword, " ", "_")

  local list = GetKeywordList(listName)
  local lowerKw = string.lower(keyword)
  for i = 1, table.getn(list) do
    if string.lower(list[i]) == lowerKw then
      self:Print("Keyword '" .. keyword .. "' is already in the " .. string.upper(listName) .. " list.")
      return false
    end
  end

  table.insert(list, keyword)
  self:Print("Added '" .. keyword .. "' to " .. string.upper(listName) .. " keywords.")
  return true
end

function CWC:SetKeywordsFromText(listName, text)
  local newList = {}
  local seen = {}
  local activeCount = 0
  text = text or ""
  for line in string.gfind(text .. "\n", "(.-)\n") do
    local kw = string.gsub(line, "\r", "")
    local trimmed = Trim(kw)
    if trimmed ~= "" then
      if string.sub(trimmed, 1, 1) == "#" then
        -- Preserve # comment lines verbatim
        table.insert(newList, kw)
      else
        -- Convert spaces to _ so spaces are always clearly visible in the editor
        kw = string.gsub(kw, " ", "_")
        local lowerKw = string.lower(kw)
        if not seen[lowerKw] then
          seen[lowerKw] = true
          table.insert(newList, kw)
          activeCount = activeCount + 1
        end
      end
    end
  end

  if listName == "guild" then
    ComfyWorldChatDB.guildKeywords = newList
  elseif listName == "trade" then
    ComfyWorldChatDB.tradeKeywords = newList
  elseif listName == "bait" then
    ComfyWorldChatDB.baitKeywords = newList
  else
    ComfyWorldChatDB.lfgKeywords = newList
  end
  self:Print("Saved " .. activeCount .. " " .. string.upper(listName) .. " keywords.")
end

function CWC:GetKeywordsAsText(listName)
  local list = GetKeywordList(listName)
  return table.concat(list or {}, "\n")
end

function CWC:ClearDuplicateMemory()
  dupeMemory = {}
  self:Print("Duplicate message memory cleared.")
end

function CWC:ClearFilteredLog()
  CWC.logs = { ALL = {}, LFG = {}, GUILD = {}, TRADE = {}, BAIT = {}, DUPE = {} }
  dupeMemory = {}
  CWC.stats = { TOTAL = 0, ALL = 0, LFG = 0, GUILD = 0, TRADE = 0, BAIT = 0, DUPE = 0 }
  if CWC.RefreshLogWindow then
    CWC:RefreshLogWindow()
  end
  if CWC.UpdateCounters then
    CWC:UpdateCounters()
  end
end

-- Slash commands
SLASH_COMFYWORLDCHAT1 = "/cwc"
SLASH_COMFYWORLDCHAT2 = "/comfyworldchat"
SlashCmdList["COMFYWORLDCHAT"] = function(msg)
  msg = Trim(msg or "")
  local _, _, cmd, rest = string.find(msg, "^(%S+)%s*(.*)$")
  cmd = cmd and string.lower(cmd) or ""
  rest = Trim(rest or "")

  if cmd == "show" or cmd == "log" then
    if CWC.ToggleLogWindow then CWC:ToggleLogWindow() end
  elseif cmd == "lfg" then
    if rest ~= "" then
      CWC:AddKeyword("lfg", rest)
    elseif CWC.OpenKeywordEditor then
      CWC:OpenKeywordEditor("lfg")
    end
  elseif cmd == "guild" then
    if rest ~= "" then
      CWC:AddKeyword("guild", rest)
    elseif CWC.OpenKeywordEditor then
      CWC:OpenKeywordEditor("guild")
    end
  elseif cmd == "trade" then
    if rest ~= "" then
      CWC:AddKeyword("trade", rest)
    elseif CWC.OpenKeywordEditor then
      CWC:OpenKeywordEditor("trade")
    end
  elseif cmd == "bait" then
    if rest ~= "" then
      CWC:AddKeyword("bait", rest)
    elseif CWC.OpenKeywordEditor then
      CWC:OpenKeywordEditor("bait")
    end
  elseif cmd == "clear" then
    CWC:ClearFilteredLog()
  elseif cmd == "reset" then
    CWC:ClearDuplicateMemory()
  elseif cmd == "opt" or cmd == "options" then
    if CWC.ToggleOptionsFrame then CWC:ToggleOptionsFrame() end
  else
    CWC:Print("ComfyWorldChat v0.9 beta (by Libiella) - Commands:")
    CWC:Print("  /cwc show            - Toggle the Filtered Chat window")
    CWC:Print("  /cwc lfg [keyword]   - Open LFG editor or quick-add keyword")
    CWC:Print("  /cwc guild [keyword] - Open Guild Spam editor or quick-add keyword")
    CWC:Print("  /cwc trade [keyword] - Open Trade editor or quick-add keyword")
    CWC:Print("  /cwc bait [entry]    - Open Rage Bait editor or quick-add keyword/player")
    CWC:Print("  /cwc opt             - Open options window")
    CWC:Print("  /cwc clear           - Clear Filtered Chat log, counters & dupe memory")
  end
end

-- Event driver for initialization and friend/guild caching
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("FRIENDLIST_UPDATE")
eventFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
eventFrame:SetScript("OnEvent", function()
  if event == "ADDON_LOADED" and arg1 == "ComfyWorldChat" then
    InitDB()
    if CWC.InitUI then
      CWC:InitUI()
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    RefreshFriends()
    if IsInGuild() then
      GuildRoster()
    end
    RefreshGuild()
  elseif event == "FRIENDLIST_UPDATE" then
    RefreshFriends()
  elseif event == "GUILD_ROSTER_UPDATE" then
    RefreshGuild()
  end
end)
