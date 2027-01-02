-- ============================================================================
-- Group Finder, file 2 of 6: chat. The network channel, group posts read from
-- chat, whispers, and what is sent: posts to channels and ready-made whispers.
-- The file list and the rules are at the top of GroupFinderData.lua.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local C_Timer = OxedHub.Profiler and OxedHub.Profiler:TimerProxy() or C_Timer
local GF = OxedHub.GroupFinder
local Private = GF._private

local DEFAULTS, K, ROLES, DUNGEONS = Private.DEFAULTS, Private.K, Private.ROLES, Private.DUNGEONS
local DISCORD = Private.DISCORD
local IsSecret, Call, Number, Say = Private.IsSecret, Private.Call, Private.Number, Private.Say
local MyLevel, MyClass, ClassOfGUID = Private.MyLevel, Private.MyClass, Private.ClassOfGUID
local ShortName, InGroup, InRaid, GroupSize = Private.ShortName, Private.InGroup, Private.InRaid, Private.GroupSize
local IsRunning, Tell = Private.IsRunning, Private.Tell
local PickedIn, NameList = Private.PickedIn, Private.NameList
local MyRoles, RoleWords = Private.MyRoles, Private.RoleWords

local settings
Private.OnSettings(function(s) settings = s end)

-- ── The network channel ─────────────────────────────────────────────────────
-- What it is for: see NET_CHANNEL in GroupFinderData.lua.

local netTicker, netFiltered

local function NetChannelId()
    local id = Number(Call(GetChannelName, K.NET_CHANNEL))
    return (id and id > 0) and id or nil
end

local function IsNetChannel(baseName)
    if IsSecret(baseName) or type(baseName) ~= "string" then return false end
    return baseName:lower() == K.NET_CHANNEL:lower()
end

-- Ours goes to the end of the list, one place at a time, so General keeps the
-- number everyone is used to typing.
local function MoveNetLast()
    local id = NetChannelId()
    if not (id and C_ChatInfo and C_ChatInfo.SwapChatChannelsByChannelIndex) then return end
    local last = id
    for i = id + 1, 20 do
        local other = Number(Call(GetChannelName, i))
        if other and other > 0 then last = i end
    end
    for i = id, last - 1 do
        pcall(C_ChatInfo.SwapChatChannelsByChannelIndex, i, i + 1)
    end
end

local function JoinNet()
    if not IsRunning() or not settings.network or NetChannelId() then return end
    local join = JoinTemporaryChannel or JoinChannelByName
    if not join then return end
    pcall(join, K.NET_CHANNEL)
    C_Timer.After(2, function()
        if IsRunning() and settings.network then MoveNetLast() end
        Tell("channels")
    end)
end

local function LeaveNet()
    if NetChannelId() and LeaveChannelByName then pcall(LeaveChannelByName, K.NET_CHANNEL) end
end

local function ApplyNet()
    if IsRunning() and settings.network then JoinNet() else LeaveNet() end
    Tell("channels")
end

-- A chat filter: called once per chat window, on values that may be secret.
-- It only ever answers for our own channel, and false on any doubt.
local function HideNetChannel(_, _, _, _, _, _, _, _, _, _, baseName)
    if not IsRunning() then return false end
    return IsNetChannel(baseName)
end

local function FilterNetChannel()
    if netFiltered then return end
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if not add then return end
    netFiltered = true
    for _, event in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER",
        "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
        pcall(add, event, HideNetChannel)
    end
end

local function StartNet()
    FilterNetChannel()
    C_Timer.After(K.NET_JOIN_DELAY, JoinNet)
    if not netTicker and C_Timer.NewTicker then netTicker = C_Timer.NewTicker(K.NET_CHECK, JoinNet) end
end

local function StopNet()
    if netTicker then
        netTicker:Cancel()
        netTicker = nil
    end
    LeaveNet()
end

-- ── Reading a line of chat ──────────────────────────────────────────────────

local function StripCodes(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
    text = text:gsub("|cn[^:|]*:", "")       -- a colour by its name, in item links
    text = text:gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("|T.-|t", "")
    text = text:gsub("|A.-|a", "")
    text = text:gsub("{.-}", "")
    return text
end

-- lower() knows only the Latin letters. Here are the Russian capitals, and yo,
-- which is read as ye.
local RU_LOWER = { ["Ё"] = "е", ["ё"] = "е" }
for i = 144, 159 do RU_LOWER["\208" .. string.char(i)] = "\208" .. string.char(i + 32) end
for i = 160, 175 do RU_LOWER["\208" .. string.char(i)] = "\209" .. string.char(i - 32) end

local function Lower(text)
    return (text:lower():gsub("[\208\209][\128-\191]", RU_LOWER))
end

-- Text ready for whole-word matching: " word word word ".
local function Words(text)
    text = text:gsub("'", "")
    text = text:gsub("\226\128\153", "")      -- the curly apostrophe
    text = Lower(text)
    text = text:gsub("[%p%c]", " ")
    text = text:gsub("%s+", " ")
    return " " .. text .. " "
end

local function Strip(text)
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local keywords = {}          -- { pattern = " sfk ", dungeon = <entry> }, longest first
local knownWords = {}        -- pattern -> true
local deadmines, direMaul

local function AddKeyword(word, dungeon)
    local pattern = Words(word)
    if knownWords[pattern] then return end
    knownWords[pattern] = true
    keywords[#keywords + 1] = { pattern = pattern, dungeon = dungeon }
end

local function SortKeywords()
    table.sort(keywords, function(a, b)
        if #a.pattern ~= #b.pattern then return #a.pattern > #b.pattern end
        return a.pattern < b.pattern
    end)
end

for _, dungeon in ipairs(DUNGEONS) do
    if dungeon.name == "The Deadmines" then deadmines = dungeon end
    if dungeon.name == "Dire Maul" then direMaul = dungeon end
    AddKeyword(dungeon.name, dungeon)
    for _, word in ipairs(dungeon.words) do AddKeyword(word, dungeon) end
    for _, word in ipairs(dungeon.ru or {}) do AddKeyword(word, dungeon) end
end
SortKeywords()

-- What this client calls them, for posts in its own language. The game may
-- have no list yet when the first line arrives, so it is tried again.
local learned, nextTry = false, 0

local function LearnNames()
    if learned or GetTime() < nextTry then return end
    nextTry = GetTime() + 60
    for _, category in ipairs(Private.GetCategories()) do
        for _, activity in ipairs(Private.GetActivities(category.id)) do
            learned = true
            local about = Private.DungeonsOf(activity.id)
            if #about == 1 then AddKeyword(activity.name, about[1]) end
        end
    end
    SortKeywords()
end

-- The dungeons a line of chat names, each once.
local function FindDungeons(words)
    local found, has = {}, {}
    for _, keyword in ipairs(keywords) do
        local s, e = words:find(keyword.pattern, 1, true)
        while s do
            if not has[keyword.dungeon] then
                has[keyword.dungeon] = true
                found[#found + 1] = keyword.dungeon
            end
            -- Take the matched words out, keeping one space where they stood.
            words = words:sub(1, s) .. words:sub(e + 1)
            s, e = words:find(keyword.pattern, 1, true)
        end
    end
    -- A bare "dm" is the Deadmines or Dire Maul, by the reader's own level.
    if words:find(" dm ", 1, true) then
        local dungeon = (MyLevel() < 40) and deadmines or direMaul
        if dungeon and not has[dungeon] then found[#found + 1] = dungeon end
    end
    return found
end

local function HasAny(words, list)
    for _, word in ipairs(list) do
        if words:find(word, 1, true) then return true end
    end
    return false
end

-- The words as a set: Set("tank heal") -> { tank = true, heal = true }.
local function Set(text)
    local set = {}
    for word in text:gmatch("%S+") do set[word] = true end
    return set
end

-- "wts boost" -> { " wts ", " boost " }, and whole phrases as they are.
local function List(singles, ...)
    local list = { ... }
    for i, phrase in ipairs(list) do list[i] = " " .. phrase .. " " end
    for word in singles:gmatch("%S+") do list[#list + 1] = " " .. word .. " " end
    return list
end

local NOT_A_GROUP = List("wts wtb wtt boost boosts boosting recruiting recruit selling buying продам куплю буст набирает набираем")
local PLAYER_WORDS = List("lfg лфг", "looking for group", "looking for a group", "need group", "need a group",
    "ищу группу", "ищу пати", "ищу пачку", "ищет группу", "нужна группа")
local GROUP_WORDS = List("lf need needs needed лфм лф нужен нужны нужна собираю собираем соберу ищем ищу",
    "looking for", "last spot")
local TANK_WORDS = List("tank tanks танк танка танки")
local HEAL_WORDS = List("heal healer healers heals healz хил хила хилл хилла хилы лекарь лекаря")
local DPS_WORDS = List("dps dd damage дд дпс дамагер")
local HAVE_WORDS = List("have has got есть")
-- What the filters ask of a group. "disc" alone is a priest more often.
local VOICE_WORDS = List("discord voice дискорд дискорде")
local NO_VOICE_WORDS = List("", "no discord", "no voice", "without discord", "without voice")
local NEWBIE_WORDS = List("newbie newbies noob noobs beginner beginners новичок новички новичков новичкам",
    "new player", "new players", "first timer", "first timers")
-- What a post that names no dungeon is about.
local PVP_WORDS = List("wsg warsong ab arathi av bg bgs premade battleground battlegrounds pvp бг")
local QUEST_WORDS = List("quest quests questing elite elites help escort квест квесты квеста элитка элитку помощь помогите помочь")
local COMPANY_WORDS = List("lfm lfg group party grp лфм лфг группа группу группы пати пачку")

-- What may stand after "LF". "LF healer" is a group, "healer LF SFK" and "LF
-- group" are a player, "LF enchanter" is neither.
local FILLER = Set("a an any one 1 some another good")
local LF_GROUP = Set("tank tanks heal healer healers heals healz dps dd damage more m members last all everyone rdps mdps")
local LF_PLAYER = Set("group groups grp party team dungeon dungeons dung raid run runs")
local LF_SERVICE = Set("guild enchanter enchant enchants blacksmith bs tailor alchemist alch leatherworker lw engineer portal portals port ports lockpick lockpicker summon taxi crafter duel")

-- What the words after "LF" say: "player", "group", "none", or nil when they
-- say nothing plain.
local function AfterLF(words)
    local s, e = words:find(" lf ", 1, true)
    while s do
        local rest = words:sub(e)          -- keeps the space: " healer for sfk "
        local word = rest:match("^ (%S+)")
        while word and FILLER[word] do
            rest = rest:sub(#word + 2)
            word = rest:match("^ (%S+)")
        end
        if word then
            if LF_GROUP[word] or word:find("^%d+m?$") then return "group" end
            if LF_PLAYER[word] then return "player" end
            if LF_SERVICE[word] then return "none" end
            for _, keyword in ipairs(keywords) do
                if rest:sub(1, #keyword.pattern) == keyword.pattern then
                    -- "LF SFK" is a player, "LF SFK tank" a group short of one.
                    local after = rest:sub(#keyword.pattern):match("^ (%S+)")
                    return (after and LF_GROUP[after]) and "group" or "player"
                end
            end
        end
        s, e = words:find(" lf ", e, true)
    end
    return nil
end

-- "player", "group", or nil for a line that is not about a group at all.
local function PostKind(words)
    if HasAny(words, NOT_A_GROUP) then return nil end
    if words:find(" lf%d*m ") or words:find(" lf%d+ ") then return "group" end
    if HasAny(words, PLAYER_WORDS) then return "player" end
    local after = AfterLF(words)
    if after == "none" then return nil end
    if after then return after end
    if HasAny(words, GROUP_WORDS) then return "group" end
    return nil
end

local function RolesIn(words)
    local roles = {
        TANK = HasAny(words, TANK_WORDS),
        HEALER = HasAny(words, HEAL_WORDS),
        DAMAGER = HasAny(words, DPS_WORDS),
    }
    if roles.TANK or roles.HEALER or roles.DAMAGER then return roles end
    return nil
end

-- The roles a group asks for: those named after its last "need" or "LFM", so
-- "have tank, need healer" asks for a healer only.
local function NeedsIn(words)
    local from
    for _, mark in ipairs({ " need ", " needs ", " lf ", " lf%d*m ", " lf%d+ ", " лфм ", " нужен ", " нужны ", " нужна ", " ищем " }) do
        local s, e = words:find(mark)
        while s do
            if not from or e > from then from = e end
            s, e = words:find(mark, e)
        end
    end
    local asked, have = from and words:sub(from) or words, nil
    for _, word in ipairs(HAVE_WORDS) do
        local s = asked:find(word, 1, true)
        if s and (not have or s < have) then have = s end
    end
    -- "LFM WC have tank and heal": what follows is not wanted any more.
    if have then return RolesIn(asked:sub(1, have)) end
    return RolesIn(asked) or RolesIn(words)
end

-- What a post without a dungeon is about: "pvp", "quests", "any" for a group
-- with no more said, or nil for a line that is about no group at all, like
-- "need Linen Cloth".
local function TopicOf(words)
    if HasAny(words, PVP_WORDS) then return "pvp" end
    if HasAny(words, QUEST_WORDS) then return "quests" end
    if HasAny(words, COMPANY_WORDS) or words:find(" lf%d+m? ") or RolesIn(words) then return "any" end
    return nil
end

-- A player's level, when the line says one: "lvl 24", or a lone 10 to 60.
local function LevelIn(words)
    local level = tonumber(words:match(" lvl (%d+) ") or words:match(" level (%d+) ") or words:match(" lvl(%d+) "))
    if not level then
        for number in words:gmatch("%f[%w](%d%d)%f[%W]") do
            level = tonumber(number)
            if level >= 10 and level <= 60 then break end
            level = nil
        end
    end
    if level and level >= 1 and level <= 60 then return level end
    return nil
end

-- ── Group posts from chat ───────────────────────────────────────────────────

local posts = {}             -- author -> group post seen in chat
local lines = 0              -- how many were read

-- How long a post stays, in seconds.
local function KeepFor()
    return (tonumber(settings.chatMinutes) or DEFAULTS.chatMinutes) * 60
end

local function PruneChat()
    local limit, now = KeepFor(), GetTime()
    for author, entry in pairs(posts) do
        if now - entry.last > limit then posts[author] = nil end
    end
end

-- The same wish said again, or a new one: another dungeon, or a player who has
-- a group now and looks for more?
local function SameOffer(old, entry)
    if old.isSolo ~= entry.isSolo or #old.dungeons ~= #entry.dungeons then return false end
    local named = {}
    for _, dungeon in ipairs(old.dungeons) do named[dungeon] = true end
    for _, dungeon in ipairs(entry.dungeons) do
        if not named[dungeon] then return false end
    end
    return true
end

local function OnChatLine(text, author, channel, guid)
    if IsSecret(text) or IsSecret(author) then return end
    if type(text) ~= "string" or type(author) ~= "string" or author == "" then return end
    local me = Call(UnitName, "player")
    if type(me) == "string" and not IsSecret(me) and ShortName(author) == me then return end
    if settings.hidden[ShortName(author)] then return end

    local clean = StripCodes(text)
    local words = Words(clean)
    local kind = PostKind(words)
    if not kind then return end
    LearnNames()
    local dungeons = FindDungeons(words)
    local topic = #dungeons == 0 and TopicOf(words) or nil
    if #dungeons == 0 and not topic then return end

    local now = GetTime()
    local old = posts[author]
    if old and now - old.last > KeepFor() then old = nil end
    local entry = {
        source = "chat",
        name = author,
        isSolo = (kind == "player"),
        comment = Strip(clean),
        dungeons = dungeons,
        topic = topic,
        first = old and old.first or now,
        last = now,
        channel = (not IsSecret(channel) and type(channel) == "string") and channel or nil,
        classFile = ClassOfGUID(guid) or (old and old.classFile) or nil,
        voice = HasAny(words, VOICE_WORDS) and not HasAny(words, NO_VOICE_WORDS) and DISCORD or nil,
        newbie = HasAny(words, NEWBIE_WORDS),
    }
    -- Through the network only: a post also seen in a channel here is a local one.
    entry.remote = IsNetChannel(channel) and (old == nil or old.remote == true)
    for _, dungeon in ipairs(entry.dungeons) do
        entry.min = math.min(entry.min or dungeon.min, dungeon.min)
        entry.max = math.max(entry.max or dungeon.max, dungeon.max)
    end
    if entry.isSolo then
        entry.roles = RolesIn(words)
        entry.level = LevelIn(words)
    else
        entry.needs = NeedsIn(words)
    end

    posts[author] = entry
    lines = lines + 1
    if lines % 50 == 0 then PruneChat() end      -- the window may stay closed for hours
    if not old or not SameOffer(old, entry) then Tell("newpost", entry) end
    Tell("list")
end

-- Every post still fresh: author -> entry.
local function EachPost()
    PruneChat()
    return posts
end

-- By name, whichever way it is written.
local function PostBy(name)
    if posts[name] then return posts[name] end
    local short = ShortName(name)
    for author, entry in pairs(posts) do
        if ShortName(author) == short then return entry end
    end
    return nil
end

local function ForgetPost(name) posts[name] = nil end

-- ── Whispers ────────────────────────────────────────────────────────────────
-- The whispers of this session, newest first: the answers to a post arrive
-- here. Kept in memory only, never saved.

local whispers = {}
local unseen = 0
local whisperedBy = {}       -- short name -> time of their last whisper, lights their row

local function OnWhisper(text, author, guid)
    if IsSecret(text) or IsSecret(author) then return end
    if type(text) ~= "string" or type(author) ~= "string" or author == "" then return end
    local item = { name = author, text = StripCodes(text), at = GetTime(), isNew = true, classFile = ClassOfGUID(guid) }
    whisperedBy[ShortName(author)] = item.at
    table.insert(whispers, 1, item)
    while #whispers > K.MAX_WHISPERS do table.remove(whispers) end
    unseen = unseen + 1
    Private.PlaySoundSetting(settings.whisperSound)
    Tell("whispers", author)
    Tell("list")
end

local function Whispers() return whispers, unseen end

-- Opened the page: the count goes, the light on each goes with SawWhispers.
local function ReadWhispers() unseen = 0 end

local function SawWhispers()
    for _, item in ipairs(whispers) do item.isNew = nil end
end

local function DropWhispers(name)
    for i = #whispers, 1, -1 do
        if whispers[i].name == name then table.remove(whispers, i) end
    end
    whisperedBy[ShortName(name)] = nil
end

-- True while their last whisper is recent: their row in the list is lit.
local function WhisperedLately(name)
    local at = name and whisperedBy[ShortName(name)]
    return at ~= nil and GetTime() - at < K.WHISPER_GLOW
end

-- ── Sending ─────────────────────────────────────────────────────────────────

local lastSend, lastSent = nil, nil

local function ChannelList()
    local list = {}
    if not GetChannelList then return list end
    local raw = { GetChannelList() }
    local step = (type(raw[3]) == "boolean") and 3 or 2
    for i = 1, #raw, step do
        local id, name = raw[i], raw[i + 1]
        if type(id) == "number" and type(name) == "string" and not IsSecret(name) then
            list[#list + 1] = { id = id, name = name, net = IsNetChannel(name) }
        end
    end
    return list
end

-- The game's own channel for group posts, in the languages it comes in. It is
-- ticked until the player says otherwise, like the network.
local LFG_CHANNELS = List("lookingforgroup suchenachgruppe recherchedegroupe buscargrupo procurandogrupo поискспутников")

-- Does a post go to this channel of the list?
local function PostsTo(channel)
    local chosen = settings.postChannels[channel.name]
    if chosen == nil then return channel.net or HasAny(Words(channel.name), LFG_CHANNELS) end
    return chosen
end

-- The channels a post goes to, for the player to read, or nil.
local function PostTargets()
    local names = {}
    for _, channel in ipairs(ChannelList()) do
        if PostsTo(channel) then names[#names + 1] = channel.net and L["Group Finder network"] or channel.name end
    end
    return #names > 0 and table.concat(names, ", ") or nil
end

local function SendLine(text, kind, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    return (pcall(send, text, kind, nil, target))
end

-- What the game takes in one line: no |, and 255 bytes at most, never cut in
-- the middle of a letter (a Russian one is two bytes). One byte is kept free
-- for the space SendPost may add.
local function Clean(text)
    text = Strip((text or ""):gsub("|", "/"))
    if #text <= 254 then return text end
    local cut = text:sub(1, 254)
    local after = text:byte(255)
    if after >= 128 and after < 192 then cut = cut:gsub("[\192-\255][\128-\191]*$", "") end
    return Strip(cut)
end

-- To every ticked channel. ⚠ Needs a click, like every word said in a channel.
local function SendPost(text)
    text = Clean(text)
    if text == "" then
        Say(L["Write the post first."])
        return false
    end
    local now = GetTime()
    if lastSend and now - lastSend < K.SEND_GAP then
        Say(L["Wait a few seconds between posts."])
        return false
    end
    -- The same line twice in a row is dropped by the game's repeat filter, so
    -- every other one has a space at its end.
    local out = (lastSent == text) and (text .. " ") or text
    local sent = 0
    for _, channel in ipairs(ChannelList()) do
        if PostsTo(channel) and SendLine(out, "CHANNEL", channel.id) then sent = sent + 1 end
    end
    if sent == 0 then
        Say(L["Tick at least one channel to post to."])
        return false
    end
    lastSend, lastSent = now, out
    Say(L["Posted to %s: %s"]:format(PostTargets() or "?", text))
    Tell("listing")
    return true
end

-- How many seconds ago I last posted, or nil.
local function PostedAgo() return lastSend and GetTime() - lastSend or nil end

local POST_ROLE = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS" }

-- A post made from the ticked dungeons and my roles. Alone: "LFG <dungeons>
-- <my roles>, level 24". In a party: "LF2M <dungeons> need <roles missing>".
-- The second answer is whether any dungeon is ticked at all.
local function PostText()
    local ids = PickedIn()
    local where = #ids > 0 and NameList(ids, 3, " / ") or nil
    if InGroup() then
        local room = 5 - GroupSize()
        local text = (not InRaid() and room > 0) and ("LF" .. room .. "M") or "LFM"
        if where then text = text .. " " .. where end
        local need = RoleWords(Private.MissingRoles(), ", ", POST_ROLE)
        if need then text = text .. " need " .. need end
        return text, where ~= nil
    end
    local text = "LFG" .. (where and (" " .. where) or "")
    local roles = RoleWords(MyRoles(), "/", POST_ROLE)
    if roles then text = text .. " " .. roles end
    return text .. ", level " .. MyLevel(), where ~= nil
end

-- The whisper that asks a group for a place, from the player's own wording.
-- A part that is not known is left out together with the comma before it.
local function AskText(entry)
    local className = MyClass()
    local where
    if entry.source == "chat" and entry.dungeons[1] then
        where = entry.dungeons[1].name
    elseif entry.activityIDs and #entry.activityIDs > 0 then
        where = NameList({ entry.activityIDs[1] }, 1)
    end
    local words = {
        level = tostring(MyLevel()),
        class = className or "",
        role = RoleWords(MyRoles(), "/", POST_ROLE) or "",
        dungeon = where or "your group",
    }
    local text = settings.askText
    if type(text) ~= "string" or Strip(text) == "" then text = DEFAULTS.askText end
    text = text:gsub("{(%a+)}", words)
    text = text:gsub("%s*,%s*([%.%?!,])", "%1"):gsub("%s+,", ","):gsub("%s+", " ")
    return Clean(text)
end

-- Sending a whisper needs no click, unlike channels.
local function SendWhisper(name, text)
    if IsSecret(name) or not name then return false end
    return SendLine(Clean(text), "WHISPER", name)
end

-- Opens the chat box on a whisper to them, with the text already in it.
local function OpenWhisper(name, text)
    if not name then return end
    if text and ChatFrameUtil and ChatFrameUtil.SendTellWithMessage then
        ChatFrameUtil.SendTellWithMessage(name, text)
    elseif ChatFrameUtil and ChatFrameUtil.SendTell then
        ChatFrameUtil.SendTell(name)
    elseif ChatFrame_SendTell then
        ChatFrame_SendTell(name)
    end
end

local function DeclineText()
    local text = Clean(settings.declineText)
    return text ~= "" and text or DEFAULTS.declineText
end

local function ForgetChat()
    wipe(posts)
    wipe(whispers)
    wipe(whisperedBy)
    unseen = 0
end

-- ── Handed to the files after this one ──────────────────────────────────────

Private.ApplyNet, Private.StartNet, Private.StopNet = ApplyNet, StartNet, StopNet
Private.OnChatLine, Private.EachPost, Private.PostBy, Private.ForgetPost = OnChatLine, EachPost, PostBy, ForgetPost
Private.OnWhisper, Private.Whispers, Private.ReadWhispers = OnWhisper, Whispers, ReadWhispers
Private.SawWhispers, Private.DropWhispers, Private.WhisperedLately = SawWhispers, DropWhispers, WhisperedLately
Private.ChannelList, Private.SendPost, Private.PostText, Private.PostedAgo = ChannelList, SendPost, PostText, PostedAgo
Private.PostsTo, Private.PostTargets, Private.Lower = PostsTo, PostTargets, Lower
Private.Words, Private.FindDungeons = Words, FindDungeons
Private.AskText, Private.SendWhisper, Private.OpenWhisper = AskText, SendWhisper, OpenWhisper
Private.DeclineText, Private.Strip, Private.ForgetChat = DeclineText, Strip, ForgetChat
