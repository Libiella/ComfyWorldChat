-- ComfyWorldChat: World channel spam router & duplicate filter for Vanilla 1.12.1 (Lua 5.0)

ComfyWorldChat = {}
local CWC = ComfyWorldChat
CWC.L = ComfyWorldChat_GetLocaleTable("en")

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
  channels = { "world" },
  bypassSelf = true,
  bypassFriends = true,
  bypassGuild = true,
  hideCyrillic = false,
  hideChinese = false,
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

-- UTF-8 Cyrillic uppercase -> lowercase map (Lua 5.0 string.lower is ASCII-only)
local CYRILLIC_LOWER = {
  ["\208\129"] = "\209\145", -- Ё -> ё
  ["\208\144"] = "\208\176", ["\208\145"] = "\208\177", ["\208\146"] = "\208\178",
  ["\208\147"] = "\208\179", ["\208\148"] = "\208\180", ["\208\149"] = "\208\181",
  ["\208\150"] = "\208\182", ["\208\151"] = "\208\183", ["\208\152"] = "\208\184",
  ["\208\153"] = "\208\185", ["\208\154"] = "\208\186", ["\208\155"] = "\208\187",
  ["\208\156"] = "\208\188", ["\208\157"] = "\208\189", ["\208\158"] = "\208\190",
  ["\208\159"] = "\208\191", ["\208\160"] = "\209\128", ["\208\161"] = "\209\129",
  ["\208\162"] = "\209\130", ["\208\163"] = "\209\131", ["\208\164"] = "\209\132",
  ["\208\165"] = "\209\133", ["\208\166"] = "\209\134", ["\208\167"] = "\209\135",
  ["\208\168"] = "\209\136", ["\208\169"] = "\209\137", ["\208\170"] = "\209\138",
  ["\208\171"] = "\209\139", ["\208\172"] = "\209\140", ["\208\173"] = "\209\141",
  ["\208\174"] = "\209\142", ["\208\175"] = "\209\143",
}

local function Utf8Lower(s)
  if not s then return "" end
  s = string.lower(s)
  return (string.gsub(s, "(\208[\129\144-\175])", function(c)
    return CYRILLIC_LOWER[c] or c
  end))
end

-- Script detection helpers (UTF-8 byte ranges)
local function HasCyrillic(s)
  if not s then return false end
  return string.find(s, "[\208\209][\128-\191]") ~= nil
end

local function HasChinese(s)
  if not s then return false end
  -- CJK Unified Ideographs (U+4E00..U+9FFF -> UTF-8 \228..\233)
  return string.find(s, "[\228-\233][\128-\191][\128-\191]") ~= nil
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
  s = Utf8Lower(s)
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

  local lowerKw = string.gsub(Utf8Lower(keyword), "_", " ")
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
      local lowerSeg = Utf8Lower(segment)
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
      local norm = string.gsub(Utf8Lower(entry), " ", "_")
      existing[norm] = true
    end
  end

  local added = 0
  for i = 1, table.getn(defaultList) do
    local kw = defaultList[i]
    local norm = string.gsub(Utf8Lower(kw), " ", "_")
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

-- Sync localized # header comments in a keyword list (updates in-place on language change)
local HEADER_KEYS = { "COMMENT_HASH", "COMMENT_LINE", "COMMENT_SPACE", "COMMENT_BAIT_NAME" }

local function SyncHeaderComments(userList, isBait)
  local L = CWC.L
  -- Map any locale's header comment string -> its key
  local allHeaders = {}
  for _, locTbl in pairs(ComfyWorldChat_Locales) do
    for i = 1, table.getn(HEADER_KEYS) do
      local k = HEADER_KEYS[i]
      if locTbl[k] then
        allHeaders[locTbl[k]] = k
      end
    end
  end

  local foundAny = false
  for i = 1, table.getn(userList) do
    local key = allHeaders[userList[i]]
    if key and L[key] then
      userList[i] = L[key]
      foundAny = true
    end
  end

  if not foundAny and not ComfyWorldChatDB.headersInitialized then
    -- Prepend localized header comments once on first run / upgrade
    if isBait then
      table.insert(userList, 1, L.COMMENT_BAIT_NAME)
    end
    table.insert(userList, 1, L.COMMENT_SPACE)
    table.insert(userList, 1, L.COMMENT_LINE)
    table.insert(userList, 1, L.COMMENT_HASH)
  end
end

-- Initialize SavedVariables with defaults and merge any new defaults on addon updates
local function InitDB()
  if not ComfyWorldChatDB then
    ComfyWorldChatDB = {}
  end

  if not ComfyWorldChatDB.language then
    ComfyWorldChatDB.language = ComfyWorldChat_DetectLanguage()
  end
  CWC.L = ComfyWorldChat_GetLocaleTable(ComfyWorldChatDB.language)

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

  SyncHeaderComments(ComfyWorldChatDB.lfgKeywords, false)
  SyncHeaderComments(ComfyWorldChatDB.guildKeywords, false)
  SyncHeaderComments(ComfyWorldChatDB.tradeKeywords, false)
  SyncHeaderComments(ComfyWorldChatDB.baitKeywords, true)
  ComfyWorldChatDB.headersInitialized = true

  if not isFresh and totalAdded > 0 then
    CWC:Print(string.format(CWC.L.MSG_UPDATE_DEFAULTS, totalAdded))
  end

  if ComfyWorldChatDB.duplicateWindow == nil then
    ComfyWorldChatDB.duplicateWindow = DEFAULTS.duplicateWindow
  end
  if not ComfyWorldChatDB.channels then
    ComfyWorldChatDB.channels = { "world" }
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
  if ComfyWorldChatDB.hideCyrillic == nil then
    ComfyWorldChatDB.hideCyrillic = DEFAULTS.hideCyrillic
  end
  if ComfyWorldChatDB.hideChinese == nil then
    ComfyWorldChatDB.hideChinese = DEFAULTS.hideChinese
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

  local lowerMsg = Utf8Lower(StripLinks(msg))
  local lowerSender = sender and Utf8Lower(sender) or nil

  for i = 1, count do
    local kw = list[i]
    if kw and kw ~= "" and string.sub(kw, 1, 1) ~= "#" then
      local lowerKw = string.gsub(Utf8Lower(kw), "_", " ")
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

  -- 0. Script-level hide filters (Cyrillic / Chinese)
  if ComfyWorldChatDB.hideCyrillic and HasCyrillic(msg) then
    return "HIDE", nil, false
  end
  if ComfyWorldChatDB.hideChinese and HasChinese(msg) then
    return "HIDE", nil, false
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

-- Check if a channel name is in the user's monitored channels list
local function IsMonitoredChannel(chanName)
  if not chanName or chanName == "" then return false end
  local list = (ComfyWorldChatDB and ComfyWorldChatDB.channels) or DEFAULTS.channels
  local lowerChan = Utf8Lower(chanName)
  for i = 1, table.getn(list) do
    local entry = Utf8Lower(Trim(list[i]))
    if entry ~= "" then
      if lowerChan == entry or string.find(lowerChan, entry .. " - ", 1, true) == 1 then
        return true
      end
    end
  end
  return false
end

function CWC:GetChannelsAsText()
  local list = (ComfyWorldChatDB and ComfyWorldChatDB.channels) or DEFAULTS.channels
  return table.concat(list, ", ")
end

function CWC:SetChannelsFromText(text)
  local newList = {}
  local seen = {}
  text = text or ""
  for part in string.gfind(text .. ",", "(.-),") do
    local name = Trim(part)
    if name ~= "" then
      local lowerName = Utf8Lower(name)
      if not seen[lowerName] then
        seen[lowerName] = true
        table.insert(newList, name)
      end
    end
  end
  if table.getn(newList) == 0 then
    newList = { "world" }
  end
  ComfyWorldChatDB.channels = newList
end

-- Hook ChatFrame_OnEvent to intercept monitored channel messages before AddMessage
local lastEventIsSender = false
local Orig_ChatFrame_OnEvent = ChatFrame_OnEvent
function ChatFrame_OnEvent(event)
  if event == "CHAT_MSG_CHANNEL" and arg9 and IsMonitoredChannel(arg9) then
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
        if lastEventResult == "HIDE" then
          CWC.stats.ALL = (CWC.stats.ALL or 0) + 1
          if CWC.UpdateCounters then CWC:UpdateCounters() end
        else
          RouteMessage(lastEventResult, lastEventKeyword, lastEventIsSender, msg, sender, chanNum, chanName)
        end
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
