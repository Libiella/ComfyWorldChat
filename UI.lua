-- ComfyWorldChat UI: Control bar, custom Filtered Chat window, keyword editor, and options (Vanilla 1.12.1)

local CWC = ComfyWorldChat

local BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true,
  tileSize = 16,
  edgeSize = 12,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local function ApplyDarkBackdrop(frame, alpha)
  frame:SetBackdrop(BACKDROP)
  frame:SetBackdropColor(0.08, 0.08, 0.10, alpha or 0.92)
  frame:SetBackdropBorderColor(0.35, 0.35, 0.40, 1)
end

local function CreateStyledButton(name, parent, width, height, text)
  local btn = CreateFrame("Button", name, parent)
  btn:SetWidth(width)
  btn:SetHeight(height)
  ApplyDarkBackdrop(btn, 0.85)

  local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
  fs:SetText(text)
  btn.label = fs

  btn:SetScript("OnEnter", function()
    if not this.isActive then
      this:SetBackdropBorderColor(0.2, 1, 0.8, 1)
    end
  end)
  btn:SetScript("OnLeave", function()
    if not this.isActive then
      this:SetBackdropBorderColor(0.35, 0.35, 0.40, 1)
    end
  end)

  return btn
end

-- ============================================================================
-- 1. Floating Single Toggle Button: Filtered (N of TOTAL = P%)
-- ============================================================================
local controlBar
local btnLog

local function CreateControlBar()
  controlBar = CreateFrame("Frame", "ComfyWorldChatBar", UIParent)
  controlBar:SetWidth(170)
  controlBar:SetHeight(22)
  controlBar:SetFrameStrata("MEDIUM")
  controlBar:SetMovable(true)
  controlBar:EnableMouse(true)

  if ComfyWorldChatDB.barPos then
    local p = ComfyWorldChatDB.barPos
    controlBar:SetPoint(p.point, UIParent, p.relativePoint, p.x, p.y)
  else
    controlBar:SetPoint("BOTTOMLEFT", ChatFrame1, "TOPLEFT", 0, 26)
  end

  local L = CWC.L
  btnLog = CreateStyledButton("CWC_BtnLog", controlBar, 170, 20, string.format(L.FMT_FILTERED_BTN, 0, 0, 0))
  btnLog:SetPoint("LEFT", controlBar, "LEFT", 0, 0)
  btnLog:RegisterForDrag("LeftButton")
  btnLog:SetScript("OnDragStart", function()
    controlBar:StartMoving()
  end)
  btnLog:SetScript("OnDragStop", function()
    controlBar:StopMovingOrSizing()
    local point, _, relativePoint, x, y = controlBar:GetPoint()
    ComfyWorldChatDB.barPos = {
      point = point,
      relativePoint = relativePoint,
      x = x,
      y = y,
    }
  end)
  btnLog:SetScript("OnClick", function()
    CWC:ToggleLogWindow()
  end)
end

-- ============================================================================
-- 2. Custom Toggleable Filtered Chat Window (All / LFG / Guild / Dupes)
-- ============================================================================
local logWindow
local activeFilter = "ALL"
local tabButtons = {}
local function GetTabBaseLabel(key)
  local L = CWC.L
  if key == "ALL" then return L.TAB_ALL end
  if key == "LFG" then return L.TAB_LFG end
  if key == "GUILD" then return L.TAB_GUILD end
  if key == "TRADE" then return L.TAB_TRADE end
  if key == "BAIT" then return L.TAB_BAIT end
  if key == "DUPE" then return L.TAB_DUPE end
  return key
end

function CWC:UpdateCounters()
  local L = CWC.L
  local stats = CWC.stats or { TOTAL = 0, ALL = 0, LFG = 0, GUILD = 0, TRADE = 0, BAIT = 0, DUPE = 0 }
  local filtered = stats.ALL or 0
  local total = stats.TOTAL or 0
  local pct = (total > 0) and math.floor((filtered / total) * 100 + 0.5) or 0

  if btnLog and btnLog.label then
    btnLog.label:SetText(string.format(L.FMT_FILTERED_BTN, filtered, total, pct))
    local w = math.max(150, (btnLog.label:GetStringWidth() or 130) + 18)
    btnLog:SetWidth(w)
    if controlBar then
      controlBar:SetWidth(w)
    end
  end
  for key, btn in pairs(tabButtons) do
    if btn.label then
      btn.label:SetText(GetTabBaseLabel(key) .. " (" .. tostring(stats[key] or 0) .. ")")
    end
  end
end

local function UpdateTabStyles()
  for key, btn in pairs(tabButtons) do
    if key == activeFilter then
      btn.isActive = true
      btn:SetBackdropBorderColor(0.2, 1, 0.8, 1)
      btn.label:SetTextColor(0.2, 1, 0.8)
    else
      btn.isActive = false
      btn:SetBackdropBorderColor(0.35, 0.35, 0.40, 1)
      btn.label:SetTextColor(0.85, 0.85, 0.85)
    end
  end
end

function CWC:RefreshLogWindow()
  if not logWindow or not logWindow.msgFrame then return end
  local mf = logWindow.msgFrame
  mf:Clear()

  local list = (CWC.logs and CWC.logs[activeFilter]) or {}
  for i = 1, table.getn(list) do
    mf:AddMessage(CWC:FormatFilteredEntry(list[i]))
  end
end

function CWC:OnFilteredMessage(entry)
  if not logWindow or not logWindow.msgFrame then return end
  if activeFilter == "ALL" or entry.category == activeFilter then
    logWindow.msgFrame:AddMessage(CWC:FormatFilteredEntry(entry))
  end
end

local function CreateLogWindow()
  logWindow = CreateFrame("Frame", "ComfyWorldChatWindow", UIParent)
  logWindow:SetWidth(590)
  logWindow:SetHeight(240)
  logWindow:SetMinResize(520, 140)
  logWindow:SetMaxResize(800, 600)
  logWindow:SetFrameStrata("MEDIUM")
  logWindow:SetMovable(true)
  logWindow:SetResizable(true)
  logWindow:EnableMouse(true)
  logWindow:RegisterForDrag("LeftButton")
  ApplyDarkBackdrop(logWindow, 0.90)
  logWindow:Hide()

  if ComfyWorldChatDB.winPos then
    local p = ComfyWorldChatDB.winPos
    logWindow:SetPoint(p.point, UIParent, p.relativePoint, p.x, p.y)
    if p.w and p.h then
      logWindow:SetWidth(p.w)
      logWindow:SetHeight(p.h)
    end
  else
    logWindow:SetPoint("CENTER", UIParent, "CENTER", 0, -60)
  end

  local function SaveWindowPos()
    local point, _, relativePoint, x, y = logWindow:GetPoint()
    ComfyWorldChatDB.winPos = {
      point = point,
      relativePoint = relativePoint,
      x = x,
      y = y,
      w = logWindow:GetWidth(),
      h = logWindow:GetHeight(),
    }
  end

  logWindow:SetScript("OnDragStart", function() this:StartMoving() end)
  logWindow:SetScript("OnDragStop", function()
    this:StopMovingOrSizing()
    SaveWindowPos()
  end)

  -- Filter tabs at top-left
  local tabs = {
    { key = "ALL",   label = "All (0)",   w = 58 },
    { key = "LFG",   label = "LFG (0)",   w = 62 },
    { key = "GUILD", label = "Guild (0)", w = 68 },
    { key = "TRADE", label = "Trade (0)", w = 70 },
    { key = "BAIT",  label = "Bait (0)",  w = 64 },
    { key = "DUPE",  label = "Dupes (0)", w = 72 },
  }

  local prevBtn = nil
  for i = 1, table.getn(tabs) do
    local t = tabs[i]
    local btn = CreateStyledButton("CWC_Tab_" .. t.key, logWindow, t.w, 20, t.label)
    if prevBtn then
      btn:SetPoint("LEFT", prevBtn, "RIGHT", 4, 0)
    else
      btn:SetPoint("TOPLEFT", logWindow, "TOPLEFT", 8, -8)
    end
    local filterKey = t.key
    btn:SetScript("OnClick", function()
      activeFilter = filterKey
      UpdateTabStyles()
      CWC:RefreshLogWindow()
    end)
    tabButtons[t.key] = btn
    prevBtn = btn
  end

  -- Close button at top-right
  local btnClose = CreateStyledButton("CWC_WinClose", logWindow, 22, 20, "X")
  btnClose:SetPoint("TOPRIGHT", logWindow, "TOPRIGHT", -8, -8)
  btnClose:SetScript("OnClick", function()
    logWindow:Hide()
  end)

  -- ScrollingMessageFrame for filtered chat
  local msgFrame = CreateFrame("ScrollingMessageFrame", "CWC_MessageFrame", logWindow)
  msgFrame:SetPoint("TOPLEFT", logWindow, "TOPLEFT", 10, -34)
  msgFrame:SetPoint("BOTTOMRIGHT", logWindow, "BOTTOMRIGHT", -10, 34)
  msgFrame:SetFontObject(ChatFontNormal)
  msgFrame:SetJustifyH("LEFT")
  msgFrame:SetFading(false)
  msgFrame:SetMaxLines(250)
  msgFrame:EnableMouseWheel(true)
  msgFrame:SetScript("OnMouseWheel", function()
    if arg1 > 0 then
      if IsShiftKeyDown() then
        this:ScrollToTop()
      else
        this:ScrollUp()
        this:ScrollUp()
      end
    elseif arg1 < 0 then
      if IsShiftKeyDown() then
        this:ScrollToBottom()
      else
        this:ScrollDown()
        this:ScrollDown()
      end
    end
  end)
  msgFrame:SetScript("OnHyperlinkClick", function()
    ChatFrame_OnHyperlinkShow(arg1, arg2, arg3)
  end)
  logWindow.msgFrame = msgFrame

  -- Bottom toolbar inside Filtered window
  local L = CWC.L
  local btnLFG = CreateStyledButton("CWC_BtnLFG", logWindow, 74, 20, L.BTN_LFG_KEYS)
  btnLFG:SetPoint("BOTTOMLEFT", logWindow, "BOTTOMLEFT", 8, 8)
  btnLFG:SetScript("OnClick", function()
    CWC:OpenKeywordEditor("lfg")
  end)

  local btnGuild = CreateStyledButton("CWC_BtnGuild", logWindow, 84, 20, L.BTN_GUILD_SPAM)
  btnGuild:SetPoint("LEFT", btnLFG, "RIGHT", 4, 0)
  btnGuild:SetScript("OnClick", function()
    CWC:OpenKeywordEditor("guild")
  end)

  local btnTrade = CreateStyledButton("CWC_BtnTrade", logWindow, 78, 20, L.BTN_TRADE_KEYS)
  btnTrade:SetPoint("LEFT", btnGuild, "RIGHT", 4, 0)
  btnTrade:SetScript("OnClick", function()
    CWC:OpenKeywordEditor("trade")
  end)

  local btnBait = CreateStyledButton("CWC_BtnBait", logWindow, 74, 20, L.BTN_RAGE_BAIT)
  btnBait:SetPoint("LEFT", btnTrade, "RIGHT", 4, 0)
  btnBait:SetScript("OnClick", function()
    CWC:OpenKeywordEditor("bait")
  end)

  local btnOpt = CreateStyledButton("CWC_BtnOpt", logWindow, 62, 20, L.BTN_OPTIONS)
  btnOpt:SetPoint("LEFT", btnBait, "RIGHT", 4, 0)
  btnOpt:SetScript("OnClick", function()
    CWC:ToggleOptionsFrame()
  end)

  local btnClear = CreateStyledButton("CWC_WinClear", logWindow, 54, 20, L.BTN_CLEAR)
  btnClear:SetPoint("LEFT", btnOpt, "RIGHT", 4, 0)
  btnClear:SetScript("OnClick", function()
    CWC:ClearFilteredLog()
  end)

  -- Resize handle in bottom-right corner
  local resizeBtn = CreateFrame("Button", "CWC_WinResize", logWindow)
  resizeBtn:SetWidth(14)
  resizeBtn:SetHeight(14)
  resizeBtn:SetPoint("BOTTOMRIGHT", logWindow, "BOTTOMRIGHT", -2, 2)
  resizeBtn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  resizeBtn:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  resizeBtn:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  resizeBtn:SetScript("OnMouseDown", function()
    logWindow:StartSizing("BOTTOMRIGHT")
  end)
  resizeBtn:SetScript("OnMouseUp", function()
    logWindow:StopMovingOrSizing()
    SaveWindowPos()
  end)

  UpdateTabStyles()
  CWC:UpdateCounters()
  CWC:RefreshLogWindow()
end

function CWC:ToggleLogWindow()
  if not logWindow then CreateLogWindow() end
  if logWindow:IsShown() then
    logWindow:Hide()
  else
    logWindow:Show()
    CWC:RefreshLogWindow()
  end
end

-- ============================================================================
-- 3. Keyword List Editor Window (Multi-line EditBox)
-- ============================================================================
local editorFrame
local editorMode = "lfg"

local function CreateKeywordEditor()
  editorFrame = CreateFrame("Frame", "ComfyWorldChatEditor", UIParent)
  editorFrame:SetWidth(320)
  editorFrame:SetHeight(340)
  editorFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  editorFrame:SetFrameStrata("DIALOG")
  editorFrame:SetMovable(true)
  editorFrame:EnableMouse(true)
  editorFrame:RegisterForDrag("LeftButton")
  editorFrame:SetScript("OnDragStart", function() this:StartMoving() end)
  editorFrame:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
  ApplyDarkBackdrop(editorFrame, 0.95)
  editorFrame:Hide()

  table.insert(UISpecialFrames, "ComfyWorldChatEditor")

  local title = editorFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", editorFrame, "TOPLEFT", 14, -12)
  title:SetTextColor(0.2, 1, 0.8)
  editorFrame.title = title

  local L = CWC.L
  local hint = editorFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  hint:SetText(L.EDITOR_HINT)

  local scrollBg = CreateFrame("Frame", nil, editorFrame)
  scrollBg:SetPoint("TOPLEFT", editorFrame, "TOPLEFT", 12, -46)
  scrollBg:SetPoint("BOTTOMRIGHT", editorFrame, "BOTTOMRIGHT", -12, 44)
  ApplyDarkBackdrop(scrollBg, 0.8)

  local scrollFrame = CreateFrame("ScrollFrame", "CWC_EditorScrollFrame", scrollBg, "UIPanelScrollFrameTemplate")
  scrollFrame:SetPoint("TOPLEFT", scrollBg, "TOPLEFT", 6, -6)
  scrollFrame:SetPoint("BOTTOMRIGHT", scrollBg, "BOTTOMRIGHT", -28, 6)

  local editBox = CreateFrame("EditBox", "CWC_EditorEditBox", scrollFrame)
  editBox:SetWidth(256)
  editBox:SetHeight(240)
  editBox:SetMultiLine(true)
  editBox:SetAutoFocus(false)
  editBox:SetFontObject(ChatFontNormal)
  editBox:SetScript("OnEscapePressed", function()
    editorFrame:Hide()
  end)
  editBox:SetScript("OnTextChanged", function()
    local scrollBar = getglobal("CWC_EditorScrollFrameScrollBar")
    if scrollBar then
      scrollFrame:UpdateScrollChildRect()
    end
  end)

  scrollFrame:SetScrollChild(editBox)
  editorFrame.editBox = editBox

  scrollBg:EnableMouse(true)
  scrollBg:SetScript("OnMouseDown", function()
    editBox:SetFocus()
  end)

  local saveBtn = CreateStyledButton("CWC_EditorSave", editorFrame, 90, 24, L.BTN_SAVE)
  saveBtn:SetPoint("BOTTOMRIGHT", editorFrame, "BOTTOMRIGHT", -12, 12)
  saveBtn:SetScript("OnClick", function()
    CWC:SetKeywordsFromText(editorMode, editBox:GetText())
    editorFrame:Hide()
  end)

  local cancelBtn = CreateStyledButton("CWC_EditorCancel", editorFrame, 90, 24, L.BTN_CANCEL)
  cancelBtn:SetPoint("RIGHT", saveBtn, "LEFT", -8, 0)
  cancelBtn:SetScript("OnClick", function()
    editorFrame:Hide()
  end)
end

function CWC:OpenKeywordEditor(mode)
  if not editorFrame then CreateKeywordEditor() end
  editorMode = mode or "lfg"
  local L = CWC.L

  if editorMode == "guild" then
    editorFrame.title:SetText(L.TITLE_GUILD)
  elseif editorMode == "trade" then
    editorFrame.title:SetText(L.TITLE_TRADE)
  elseif editorMode == "bait" then
    editorFrame.title:SetText(L.TITLE_BAIT)
  else
    editorFrame.title:SetText(L.TITLE_LFG)
  end

  editorFrame.editBox:SetText(self:GetKeywordsAsText(editorMode))
  editorFrame:Show()
  editorFrame.editBox:SetFocus()
end

-- ============================================================================
-- 4. Options Popup Window
-- ============================================================================
local optionsFrame

local function CreateCheckbox(name, parent, labelText, onClick)
  local cb = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
  cb:SetWidth(22)
  cb:SetHeight(22)
  local text = getglobal(name .. "Text")
  if text then
    text:SetText(labelText)
    text:SetFontObject(GameFontHighlightSmall)
  end
  cb:SetScript("OnClick", onClick)
  return cb
end

local function CreateOptionsFrame()
  local L = CWC.L
  optionsFrame = CreateFrame("Frame", "ComfyWorldChatOptions", UIParent)
  optionsFrame:SetWidth(330)
  optionsFrame:SetHeight(320)
  optionsFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  optionsFrame:SetFrameStrata("DIALOG")
  optionsFrame:SetMovable(true)
  optionsFrame:EnableMouse(true)
  optionsFrame:RegisterForDrag("LeftButton")
  optionsFrame:SetScript("OnDragStart", function() this:StartMoving() end)
  optionsFrame:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
  ApplyDarkBackdrop(optionsFrame, 0.95)
  optionsFrame:Hide()

  table.insert(UISpecialFrames, "ComfyWorldChatOptions")

  local title = optionsFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", optionsFrame, "TOPLEFT", 14, -12)
  title:SetTextColor(0.2, 1, 0.8)
  title:SetText(L.TITLE_OPTIONS)

  local cbSelf = CreateCheckbox("CWC_OptBypassSelf", optionsFrame, L.OPT_BYPASS_SELF, function()
    ComfyWorldChatDB.bypassSelf = (this:GetChecked() == 1)
  end)
  cbSelf:SetPoint("TOPLEFT", optionsFrame, "TOPLEFT", 12, -38)
  optionsFrame.cbSelf = cbSelf

  local cbFriends = CreateCheckbox("CWC_OptBypassFriends", optionsFrame, L.OPT_BYPASS_FRIENDS, function()
    ComfyWorldChatDB.bypassFriends = (this:GetChecked() == 1)
  end)
  cbFriends:SetPoint("TOPLEFT", cbSelf, "BOTTOMLEFT", 0, -4)
  optionsFrame.cbFriends = cbFriends

  local cbGuild = CreateCheckbox("CWC_OptBypassGuild", optionsFrame, L.OPT_BYPASS_GUILD, function()
    ComfyWorldChatDB.bypassGuild = (this:GetChecked() == 1)
  end)
  cbGuild:SetPoint("TOPLEFT", cbFriends, "BOTTOMLEFT", 0, -4)
  optionsFrame.cbGuild = cbGuild

  local cbCyrillic = CreateCheckbox("CWC_OptHideCyrillic", optionsFrame, L.OPT_HIDE_CYRILLIC, function()
    ComfyWorldChatDB.hideCyrillic = (this:GetChecked() == 1)
  end)
  cbCyrillic:SetPoint("TOPLEFT", cbGuild, "BOTTOMLEFT", 0, -10)
  optionsFrame.cbCyrillic = cbCyrillic

  local cbChinese = CreateCheckbox("CWC_OptHideChinese", optionsFrame, L.OPT_HIDE_CHINESE, function()
    ComfyWorldChatDB.hideChinese = (this:GetChecked() == 1)
  end)
  cbChinese:SetPoint("TOPLEFT", cbCyrillic, "BOTTOMLEFT", 0, -4)
  optionsFrame.cbChinese = cbChinese

  -- Monitored channels input box (comma-separated)
  local chanLabel = optionsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  chanLabel:SetPoint("TOPLEFT", cbChinese, "BOTTOMLEFT", 4, -12)
  chanLabel:SetText(L.OPT_CHANNELS)

  local chanBg = CreateFrame("Frame", nil, optionsFrame)
  chanBg:SetWidth(302)
  chanBg:SetHeight(24)
  chanBg:SetPoint("TOPLEFT", chanLabel, "BOTTOMLEFT", 0, -4)
  ApplyDarkBackdrop(chanBg, 0.85)

  local chanEdit = CreateFrame("EditBox", "CWC_OptChannelsEdit", chanBg)
  chanEdit:SetPoint("TOPLEFT", chanBg, "TOPLEFT", 6, -2)
  chanEdit:SetPoint("BOTTOMRIGHT", chanBg, "BOTTOMRIGHT", -6, 2)
  chanEdit:SetAutoFocus(false)
  chanEdit:SetFontObject(ChatFontNormal)
  chanEdit:SetScript("OnEnterPressed", function()
    CWC:SetChannelsFromText(this:GetText())
    this:SetText(CWC:GetChannelsAsText())
    this:ClearFocus()
  end)
  chanEdit:SetScript("OnEscapePressed", function()
    this:SetText(CWC:GetChannelsAsText())
    this:ClearFocus()
  end)
  chanEdit:SetScript("OnEditFocusLost", function()
    CWC:SetChannelsFromText(this:GetText())
    this:SetText(CWC:GetChannelsAsText())
  end)
  optionsFrame.chanEdit = chanEdit

  -- Language selector row (triggers ReloadUI on change)
  local langLabel = optionsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  langLabel:SetPoint("TOPLEFT", chanBg, "BOTTOMLEFT", 0, -12)
  langLabel:SetText(L.OPT_LANGUAGE)

  local langs = {
    { code = "en", label = "EN" },
    { code = "es", label = "ES" },
    { code = "de", label = "DE" },
    { code = "ru", label = "RU" },
    { code = "zh", label = "ZH" },
  }
  optionsFrame.langButtons = {}
  local prevLangBtn = nil
  for i = 1, table.getn(langs) do
    local langCode = langs[i].code
    local btn = CreateStyledButton("CWC_Lang_" .. langCode, optionsFrame, 36, 20, langs[i].label)
    if prevLangBtn then
      btn:SetPoint("LEFT", prevLangBtn, "RIGHT", 4, 0)
    else
      btn:SetPoint("TOPLEFT", langLabel, "BOTTOMLEFT", 0, -6)
    end
    btn:SetScript("OnClick", function()
      if ComfyWorldChatDB.language ~= langCode then
        ComfyWorldChatDB.language = langCode
        ReloadUI()
      end
    end)
    optionsFrame.langButtons[langCode] = btn
    prevLangBtn = btn
  end

  local btnClose = CreateStyledButton("CWC_OptClose", optionsFrame, 80, 22, L.BTN_CLOSE)
  btnClose:SetPoint("BOTTOMRIGHT", optionsFrame, "BOTTOMRIGHT", -12, 12)
  btnClose:SetScript("OnClick", function()
    if optionsFrame.chanEdit then
      CWC:SetChannelsFromText(optionsFrame.chanEdit:GetText())
    end
    optionsFrame:Hide()
  end)
end

function CWC:RefreshOptionsUI()
  if not optionsFrame then return end
  optionsFrame.cbSelf:SetChecked(ComfyWorldChatDB.bypassSelf and 1 or nil)
  optionsFrame.cbFriends:SetChecked(ComfyWorldChatDB.bypassFriends and 1 or nil)
  optionsFrame.cbGuild:SetChecked(ComfyWorldChatDB.bypassGuild and 1 or nil)
  optionsFrame.cbCyrillic:SetChecked(ComfyWorldChatDB.hideCyrillic and 1 or nil)
  optionsFrame.cbChinese:SetChecked(ComfyWorldChatDB.hideChinese and 1 or nil)
  if optionsFrame.chanEdit then
    optionsFrame.chanEdit:SetText(CWC:GetChannelsAsText())
  end

  local curLang = ComfyWorldChatDB.language or "en"
  for code, btn in pairs(optionsFrame.langButtons) do
    if code == curLang then
      btn.isActive = true
      btn:SetBackdropBorderColor(0.2, 1, 0.8, 1)
      btn.label:SetTextColor(0.2, 1, 0.8)
    else
      btn.isActive = false
      btn:SetBackdropBorderColor(0.35, 0.35, 0.40, 1)
      btn.label:SetTextColor(0.85, 0.85, 0.85)
    end
  end
end

function CWC:ToggleOptionsFrame()
  if not optionsFrame then CreateOptionsFrame() end
  if optionsFrame:IsShown() then
    optionsFrame:Hide()
  else
    self:RefreshOptionsUI()
    optionsFrame:Show()
  end
end

function CWC:InitUI()
  CreateControlBar()
  CreateLogWindow()
end
