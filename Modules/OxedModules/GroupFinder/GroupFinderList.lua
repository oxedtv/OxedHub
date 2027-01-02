-- ============================================================================
-- Group Finder, file 3 of 6: what the list shows and in which order, what can
-- be done with a row, and the player's own listing. Nothing is drawn here.
-- The file list and the rules are at the top of GroupFinderData.lua.
--
-- The page looks for one thing at a time: groups (alone) or players (in a
-- group). Roles decide what suits: mine when I look for a group, the ones my
-- group lacks when I look for players. What suits comes first; the rest
-- follows, or is hidden when settings.suitsOnly is on.
-- ============================================================================

local addonName, OxedHub = ...
local L = OxedHub.L
local GF = OxedHub.GroupFinder
local Private = GF._private

local DEFAULTS, K, ROLES = Private.DEFAULTS, Private.K, Private.ROLES
local EXPECTED, DISCORD = Private.EXPECTED, Private.DISCORD
local IsSecret, Call, Ask, Number, Say = Private.IsSecret, Private.Call, Private.Ask, Private.Number, Private.Say
local On, Tell = Private.On, Private.Tell
local MyLevel, ShortName = Private.MyLevel, Private.ShortName
local InGroup, InRaid, CanInvite, CanList = Private.InGroup, Private.InRaid, Private.CanInvite, Private.CanList
local GroupSize, GroupIsFull = Private.GroupSize, Private.GroupIsFull
local GetActivities, ActivityInfo, ActivityName = Private.GetActivities, Private.ActivityInfo, Private.ActivityName
local ActivityLevels, ActivitySize, DungeonsOf = Private.ActivityLevels, Private.ActivitySize, Private.DungeonsOf
local Fit, IsPicked, SetPicked, PickedIn, NameList = Private.Fit, Private.IsPicked, Private.SetPicked, Private.PickedIn, Private.NameList
local MyRoles, CategoryKind, EnsureCategory = Private.MyRoles, Private.CategoryKind, Private.EnsureCategory

local settings
Private.OnSettings(function(s) settings = s end)

-- ── What is looked for, and for which roles ─────────────────────────────────

local mode                   -- "groups" or "players"; nil: worked out from my own group
local wanted                 -- the roles ticked by hand for players; nil: what my group lacks
local wasInGroup

-- Alone I look for a group, in a group for players.
local function Mode()
    return mode or (InGroup() and "players" or "groups")
end

local function SetMode(to) mode = to end

-- Joining or leaving a group turns round what is looked for, and a new member
-- changes what is missing.
local function GroupChanged()
    local now = InGroup()
    if now ~= wasInGroup then mode = nil end
    wasInGroup = now
    wanted = nil
end

-- The roles my group still lacks. Alone: what a group of five around my own
-- role would. Nil when that cannot be said (a raid) or nothing is missing.
local function MissingRoles()
    if InRaid() then return nil end
    local have = { TANK = 0, HEALER = 0, DAMAGER = 0 }
    if InGroup() then
        local units = { "player" }
        for i = 1, Number(Call(GetNumSubgroupMembers)) or 0 do units[#units + 1] = "party" .. i end
        for _, unit in ipairs(units) do
            local role = Call(UnitGroupRolesAssigned, unit)
            if not IsSecret(role) and have[role] then have[role] = have[role] + 1 end
        end
    else
        local mine = MyRoles()
        if mine then
            local count, only = 0, nil
            for _, role in ipairs(ROLES) do
                if mine[role] then count, only = count + 1, role end
            end
            if count == 1 then have[only] = 1 end
        end
    end
    local need, any = {}, false
    for _, role in ipairs(ROLES) do
        need[role] = have[role] < EXPECTED[role]
        any = any or need[role]
    end
    return any and need or nil
end

-- The roles looked for in players, and whether they were ticked by hand.
local function NeededRoles()
    if wanted then return wanted, true end
    return MissingRoles() or { TANK = true, HEALER = true, DAMAGER = true }, false
end

-- on is nil to go back to what the group lacks.
local function SetNeeded(role, on)
    if role == nil then
        wanted = nil
        return
    end
    local now, roles = NeededRoles(), {}
    for _, each in ipairs(ROLES) do roles[each] = now[each] and true or false end
    roles[role] = on and true or false
    wanted = roles
end

-- ── Does it suit? ───────────────────────────────────────────────────────────

-- True when the roles say it suits, false when they say it does not, nil when
-- nobody can tell. mine are my roles, need the ones looked for in players.
local function RoleFit(entry, mine, need)
    if entry.isSolo then
        if not (need and entry.roles) then return nil end
        for _, role in ipairs(ROLES) do
            if need[role] and entry.roles[role] then return true end
        end
        return false
    end
    if entry.full then return false end
    if not mine then return nil end
    if entry.source == "chat" then
        if not entry.needs then return nil end
        for _, role in ipairs(ROLES) do
            if mine[role] and entry.needs[role] then return true end
        end
        return false
    end
    if not (entry.usesRoles and entry.remaining) then return nil end
    local known = false
    for _, role in ipairs(ROLES) do
        local left = mine[role] and entry.remaining[role]
        if left then
            known = true
            if left > 0 then return true end
        end
    end
    if known then return false end
    return nil
end

-- The levels a row is about: a player's own, a group's dungeons'. Whichever is
-- known where the right one is not.
local function LevelsOf(entry)
    if entry.isSolo and entry.level then return entry.level, entry.level end
    local low, high = entry.min, entry.max
    for _, id in ipairs(entry.activityIDs or {}) do
        local a, b = ActivityLevels(id)
        if a then low, high = math.min(low or a, a), math.max(high or b, b) end
    end
    if low then return low, high end
    return entry.level, entry.level
end

-- How a group's dungeons stand to my level: "fits", "near", "easy", "low", or
-- nil. Of several the best, since one I can go to is enough.
local FIT_RANK = { fits = 4, near = 3, easy = 2, low = 1 }

local function LevelFit(entry)
    local best
    local function Add(low, high)
        local fit = Fit(low, high)
        if fit and (not best or FIT_RANK[fit] > FIT_RANK[best]) then best = fit end
    end
    if entry.source == "chat" then
        for _, dungeon in ipairs(entry.dungeons) do Add(dungeon.min, dungeon.max) end
    else
        for _, id in ipairs(entry.activityIDs) do Add(ActivityLevels(id)) end
    end
    return best
end

-- ── Filters ─────────────────────────────────────────────────────────────────

-- Search text: words separated by spaces must all match, "a|b" matches either,
-- and "!word" must not be there.
local function PassesText(entry, query)
    if not query or query == "" then return true end
    local where = {}
    for _, id in ipairs(entry.activityIDs or {}) do where[#where + 1] = ActivityName(id) end
    for _, dungeon in ipairs(entry.dungeons or {}) do where[#where + 1] = dungeon.name end
    if entry.classFile then
        where[#where + 1] = entry.classFile
        where[#where + 1] = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[entry.classFile] or nil
    end
    if entry.said then where[#where + 1] = entry.said.comment end
    local hay = Private.Lower((entry.name or "") .. " " .. (entry.comment or "") .. " " .. table.concat(where, " "))
    for token in Private.Lower(query):gmatch("%S+") do
        local exclude = token:sub(1, 1) == "!"
        if exclude then token = token:sub(2) end
        if token ~= "" then
            local hit = false
            for part in token:gmatch("[^|]+") do
                if hay:find(part, 1, true) then hit = true end
            end
            if exclude == hit then return false end
        end
    end
    return true
end

local function PassesLevel(entry, level)
    if settings.levelMode ~= "near" and settings.levelMode ~= "range" then return true end
    local low, high = LevelsOf(entry)
    if not low then return true end
    if settings.levelMode == "near" then
        local near = tonumber(settings.levelNear) or DEFAULTS.levelNear
        return level >= low - near and level <= high + near
    end
    local from, to = tonumber(settings.levelMin) or 0, tonumber(settings.levelMax) or 0
    return not ((from > 0 and high < from) or (to > 0 and low > to))
end

-- What I did with a player or a group this session.
local asked = {}             -- leader name -> time I asked to join
local invited = {}           -- player name -> time I invited them
local declined = {}          -- leader name -> true, they turned me down
local declinedByMe = {}      -- short name -> true, I turned them down

-- Is this role still missing there? A chat post says so by asking for it.
local function Lacks(entry, role)
    if entry.have and entry.have[role] then return entry.have[role] < 1 end
    return entry.needs ~= nil and entry.needs[role] == true
end

-- Someone listed in the game's finder who writes in chat as well is one row,
-- not two: the listing, with their words from chat under it. Their post about
-- a dungeon the listing does not have, or about a quest, stays its own row.
local function SameWish(listing, post)
    if listing.delisted or listing.isSolo ~= post.isSolo then return false end
    if #post.dungeons == 0 and post.topic ~= "any" then return false end
    local has = {}
    for _, id in ipairs(listing.activityIDs) do
        for _, dungeon in ipairs(DungeonsOf(id)) do has[dungeon] = true end
    end
    for _, dungeon in ipairs(post.dungeons) do
        if not has[dungeon] then return false end
    end
    return true
end

-- Everything but the ticked dungeons and the groups / players choice.
local function Passes(entry, ctx)
    if entry.hasSelf then return true end
    if settings.suitsOnly and entry.fit == false then return false end
    if settings.hideDeclined and entry.name and declined[entry.name] then return false end
    if entry.isSolo and entry.classFile and settings.hiddenClasses[entry.classFile] then return false end
    if not PassesLevel(entry, ctx.level) then return false end
    if not entry.isSolo then
        local said = entry.said
        if settings.hasTank and Lacks(entry, "TANK") then return false end
        if settings.hasHealer and Lacks(entry, "HEALER") then return false end
        if settings.discordOnly and entry.voice ~= DISCORD and not (said and said.voice == DISCORD) then return false end
        if settings.newbieOnly and not entry.newbie and not (said and said.newbie) then return false end
    end
    if type(entry.playstyle) == "number" and settings.hiddenStyles[entry.playstyle] then return false end
    return PassesText(entry, ctx.query)
end

-- Where a row belongs at all: in the category on the page, not hidden by
-- name, not taken down. What fails here is not counted as hidden by filters.
local function Belongs(entry, ctx)
    if entry.name and settings.hidden[ShortName(entry.name)] then return false end
    -- Nobody can join a full group.
    if entry.full and not entry.hasSelf then return false end
    if entry.source == "native" then
        if entry.delisted and settings.hideDelisted then return false end
        if entry.hasSelf then return true end
        local info = ActivityInfo(entry.activityIDs[1])
        local category = info and Number(info.categoryID)
        return category == nil or category == ctx.category
    end
    -- A chat post has no category: raids go under raids, the other dungeons
    -- under dungeons, and one that names neither goes by its topic.
    local raid, other = false, false
    for _, dungeon in ipairs(entry.dungeons) do
        if dungeon.raid then raid = true else other = true end
    end
    if ctx.kind == "raids" then return raid end
    if ctx.kind == "dungeons" then return other or entry.topic == "any" end
    if raid or other then return false end
    return ctx.kind == "custom" or entry.topic == ctx.kind
end

-- Is it about one of the ticked dungeons? Everything is when none is ticked.
local function PassesPicks(entry, ctx)
    if not ctx.picked then return true end
    if entry.source == "native" then
        for _, id in ipairs(entry.activityIDs) do
            if ctx.picked[id] then return true end
        end
        return entry.hasSelf == true
    end
    for _, dungeon in ipairs(entry.dungeons) do
        if ctx.pickedDungeons[dungeon] then return true end
    end
    return false
end

-- How high in the list: what wants me now, what suits me, what is close to
-- starting, then the freshest.
local LEVEL_SCORE = { fits = 30, near = 15, easy = -60, low = -60 }

local function Score(entry, ctx)
    if entry.hasSelf then return 10000 end
    local score = 0
    if entry.delisted then score = score - 1000 end
    if entry.tooHigh then score = score - 600 end
    if entry.fit == true then score = score + 400 elseif entry.fit == false then score = score - 400 end
    if Private.WhisperedLately(entry.name) then score = score + 300 end
    if (entry.friends or 0) > 0 or (entry.guildmates or 0) > 0 then score = score + 100 end
    if entry.isSolo then
        -- A player near my level, when they say which they are.
        if entry.level then score = score + math.max(0, 30 - 5 * math.abs(entry.level - ctx.level)) end
    else
        score = score + (LEVEL_SCORE[entry.levelFit] or 0)
        -- Four of five is a run about to start; a raid counts the same way.
        local size = entry.size or 5
        score = score + math.floor(20 * math.min(1, (entry.numMembers or 1) / size))
    end
    -- A post that names no dungeon says little.
    if entry.source == "chat" and #entry.dungeons == 0 then score = score - 60 end
    return score
end

local function ByScore(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.seconds ~= b.seconds then return a.seconds < b.seconds end
    return tostring(a.name) < tostring(b.name)
end

-- How long ago it was listed or last posted, in seconds.
local function AgeOf(entry)
    if entry.source == "chat" then return GetTime() - entry.last end
    return entry.age and entry.age + (GetTime() - entry.ageAt) or nil
end

-- Builds what the page shows. Returns a table:
--   rows      headers ({ header = text }) and entries, in order
--   shown     how many entries are in it
--   suits     how many of them suit: they need me, or I need them
--   hidden    how many the filters keep out
--   groups, players   how many pass, for the two buttons that switch between them
--   perActivity       activity id -> how many pass, for the dungeon list
--   total             how many pass whatever is ticked, for its "All" row
local function BuildList(query)
    EnsureCategory()
    local looking = Mode()
    local category = settings.categoryID
    local ctx = { level = MyLevel(), query = query, category = category, kind = CategoryKind() }
    local mine, need = MyRoles(), (NeededRoles())

    local activities = GetActivities(category)
    local about = {}         -- dungeon -> the activities on the page about it
    for _, activity in ipairs(activities) do
        for _, dungeon in ipairs(DungeonsOf(activity.id)) do
            about[dungeon] = about[dungeon] or {}
            table.insert(about[dungeon], activity.id)
        end
        if IsPicked(activity.id) then
            ctx.picked = ctx.picked or {}
            ctx.pickedDungeons = ctx.pickedDungeons or {}
            ctx.picked[activity.id] = true
            for _, dungeon in ipairs(DungeonsOf(activity.id)) do ctx.pickedDungeons[dungeon] = true end
        end
    end

    local out = { rows = {}, shown = 0, suits = 0, hidden = 0, groups = 0, players = 0, total = 0, perActivity = {} }
    local best, rest = {}, {}

    local function Count(entry)
        out.total = out.total + 1
        local once = {}
        local function Add(id)
            if not once[id] then
                once[id] = true
                out.perActivity[id] = (out.perActivity[id] or 0) + 1
            end
        end
        if entry.source == "native" then
            for _, id in ipairs(entry.activityIDs) do Add(id) end
        else
            for _, dungeon in ipairs(entry.dungeons) do
                for _, id in ipairs(about[dungeon] or {}) do Add(id) end
            end
        end
    end

    local function Take(entry)
        if not Belongs(entry, ctx) then return end
        entry.fit = RoleFit(entry, mine, need)
        entry.levelFit = not entry.isSolo and LevelFit(entry) or nil
        -- A dungeon I ticked myself is my own choice, whatever its level.
        entry.tooHigh = entry.levelFit == "low" and ctx.picked == nil
        local side = entry.isSolo and "players" or "groups"
        local passes = Passes(entry, ctx)
        if passes and side == looking and not entry.hasSelf then Count(entry) end
        if not PassesPicks(entry, ctx) then return end
        if passes then
            if not entry.hasSelf then out[side] = out[side] + 1 end
            if side == looking or entry.hasSelf then
                entry.score = Score(entry, ctx)
                entry.seconds = AgeOf(entry) or 0
                local suits = entry.fit == true and not entry.tooHigh
                if suits and not entry.hasSelf then out.suits = out.suits + 1 end
                local list = (suits or entry.hasSelf) and best or rest
                list[#list + 1] = entry
            end
        elseif side == looking then
            out.hidden = out.hidden + 1
        end
    end

    local results, posts, listings = Private.EachResult(), {}, {}
    for _, entry in ipairs(results) do
        entry.said = nil
        if entry.name then listings[ShortName(entry.name)] = entry end
    end
    if settings.showChat then
        for _, post in pairs(Private.EachPost()) do
            local listing = listings[ShortName(post.name)]
            if listing and SameWish(listing, post) then listing.said = post else posts[#posts + 1] = post end
        end
    end
    for _, entry in ipairs(results) do Take(entry) end
    for _, entry in ipairs(posts) do Take(entry) end
    table.sort(best, ByScore)
    table.sort(rest, ByScore)

    local function Put(list, header)
        if #list == 0 then return end
        if header then out.rows[#out.rows + 1] = { header = header } end
        for _, entry in ipairs(list) do out.rows[#out.rows + 1] = entry end
        out.shown = out.shown + #list
    end
    -- Nothing suits, or nobody can tell: one list without headings.
    if out.suits == 0 then
        Put(best)
        Put(rest)
    else
        Put(best, looking == "groups" and L["They need you"] or L["They can do what you need"])
        Put(rest, looking == "groups" and L["Other groups"] or L["Other players"])
    end
    return out
end

-- How many filters are on, for the Filters button. My role's tick box is on
-- the page itself and is not counted.
local function FilterCount()
    local count = 0
    if settings.levelMode == "near" or settings.levelMode == "range" then count = count + 1 end
    for _, key in ipairs({ "hasTank", "hasHealer", "discordOnly", "newbieOnly" }) do
        if settings[key] then count = count + 1 end
    end
    if not settings.showChat then count = count + 1 end
    if next(settings.hiddenClasses) ~= nil then count = count + 1 end
    if next(settings.hiddenStyles) ~= nil then count = count + 1 end
    return count
end

-- Everything that hides rows, but not the ticked dungeons.
local function ResetFilters()
    settings.suitsOnly = false
    settings.levelMode, settings.levelMin, settings.levelMax = "any", 0, 0
    settings.hasTank, settings.hasHealer = false, false
    settings.discordOnly, settings.newbieOnly = false, false
    settings.showChat = true
    wipe(settings.hiddenClasses)
    wipe(settings.hiddenStyles)
end

-- ── Presets ─────────────────────────────────────────────────────────────────
-- A preset is the filters as they stand, the ticked dungeons included.

local PRESET_KEYS = { "suitsOnly", "levelMode", "levelMin", "levelMax", "hasTank", "hasHealer", "discordOnly", "newbieOnly", "showChat", "categoryID" }
local PRESET_LISTS = { "picks", "hiddenClasses", "hiddenStyles" }

local function SavePreset(index)
    local preset = {}
    for _, key in ipairs(PRESET_KEYS) do preset[key] = settings[key] end
    for _, key in ipairs(PRESET_LISTS) do
        local copy = {}
        for k, v in pairs(settings[key]) do copy[k] = v end
        preset[key] = copy
    end
    settings.presets[index] = preset
end

local function UsePreset(index)
    local preset = settings.presets[index]
    if type(preset) ~= "table" then return false end
    for _, key in ipairs(PRESET_KEYS) do
        -- One saved before a filter existed leaves it as it is.
        if preset[key] ~= nil then settings[key] = preset[key] end
    end
    for _, key in ipairs(PRESET_LISTS) do
        wipe(settings[key])
        if type(preset[key]) == "table" then
            for k, v in pairs(preset[key]) do settings[key][k] = v end
        end
    end
    return true
end

-- What is in it, for the menu: "Deadmines, Wailing Caverns +2".
local function PresetName(index)
    local preset = settings.presets[index]
    if type(preset) ~= "table" then return nil end
    local ids = type(preset.picks) == "table" and preset.picks or {}
    return #ids > 0 and NameList(ids, 2) or Private.CategoryName(preset.categoryID)
end

-- ── What can be done with a row ─────────────────────────────────────────────

local function Recently(at) return at ~= nil and GetTime() - at < K.ASK_KEEP end

-- From a member who is not the leader, the game passes this on to the leader
-- as a suggestion, the same as Invite on a player's own menu.
local function Invite(name)
    if not name then return end
    if GroupIsFull() then
        Say(L["Your group is full."])
        return
    end
    local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if not fn then return end
    if not pcall(fn, name) then return end
    invited[name] = GetTime()
    if CanInvite() then
        Say(L["Invited %s."]:format(ShortName(name)))
    else
        Say(L["Suggested %s to your group leader."]:format(ShortName(name)))
    end
    Tell("listnow")
end

-- The game's own request, with my roles in it: the leader gets a window with
-- Accept in it.
local function RequestJoin(name)
    if not name then return end
    local fn = (C_PartyInfo and C_PartyInfo.RequestInviteFromUnit) or RequestInviteFromUnit
    if not fn then
        Private.OpenWhisper(name)
        return
    end
    local mine = MyRoles() or {}
    if not pcall(fn, name, mine.TANK and true or false, mine.HEALER and true or false, mine.DAMAGER and true or false) then return end
    asked[name] = GetTime()
    declined[name] = nil
    Say(L["Asked %s to invite you."]:format(ShortName(name)))
    if InGroup() then
        Say(L["You are in a group now. Leave it, or their invite cannot reach you."])
    end
    Tell("listnow")
end

-- A group from chat is asked by whisper, in the player's own ready-made words.
local function AskByWhisper(entry)
    local text = Private.AskText(entry)
    if not Private.SendWhisper(entry.name, text) then return end
    asked[entry.name] = GetTime()
    Say(L["Whispered %s: %s"]:format(ShortName(entry.name), text))
    Tell("listnow")
end

local function Who(name)
    if not name then return end
    local fn = (C_FriendList and C_FriendList.SendWho) or SendWho
    if fn then pcall(fn, ShortName(name)) end
end

-- A polite no: a whisper with the player's own text, and the player's row and
-- whispers go quiet.
local function Decline(name)
    if IsSecret(name) or not name then return end
    Private.SendWhisper(name, Private.DeclineText())
    declinedByMe[ShortName(name)] = true
    Private.DropWhispers(name)
    Say(L["Declined %s."]:format(ShortName(name)))
    Tell("whispers")
    Tell("listnow")
end

local function UndoDecline(name)
    declinedByMe[ShortName(name)] = nil
    Tell("listnow")
end

local function ForgetDeclined(name)
    if name then declined[name] = nil else wipe(declined) end
    Tell("listnow")
end

local function HidePlayer(name)
    settings.hidden[ShortName(name)] = true
    Private.ForgetPost(name)
    Tell("listnow", true)
end

-- They whispered again: whatever I answered before, this is a new question.
On("whispers", function(author)
    if author then declinedByMe[ShortName(author)] = nil end
end)

-- The line this server prints when a leader turns my request down, and the
-- game's own for an invitation nobody wants.
local inviteDeclined
local function OnSystemLine(text)
    if IsSecret(text) or type(text) ~= "string" then return end
    local name = text:match(K.DECLINE_PATTERN)
    if name then
        if asked[name] then
            asked[name] = nil
            declined[name] = true
            Tell("listnow")
        end
        return
    end
    if inviteDeclined == nil then
        local known = type(ERR_DECLINE_GROUP_S) == "string" and ERR_DECLINE_GROUP_S
        inviteDeclined = known and ("^" .. known:gsub("([%-%.%+%[%]%(%)%$%^%*%?])", "%%%1"):gsub("%%s", "(.+)") .. "$") or false
    end
    name = inviteDeclined and text:match(inviteDeclined)
    if name and invited[name] then
        invited[name] = nil
        Tell("listnow")
    end
end

-- The button at the end of a row: what it says, what it does (nil: nothing to
-- do now) and what its tooltip adds.
local function RowAction(entry)
    local name = entry.name
    if entry.hasSelf then return L["You"], nil end
    if not name then return nil end
    if entry.isSolo then
        if declinedByMe[ShortName(name)] then return L["Turned down"], nil end
        if GroupIsFull() then return L["Group full"], nil, L["Your group is full."] end
        if Recently(invited[name]) then return L["Invite sent"], nil end
        if CanInvite() then
            return L["Invite"], function() Invite(name) end, L["Sends them a group invitation."]
        end
        return L["Suggest"], function() Invite(name) end, L["Your group's leader is asked to invite them."]
    end
    if entry.delisted then return L["Gone"], nil end
    if entry.full then return L["Group full"], nil end
    if declined[name] then return L["Declined"], nil end
    if Recently(asked[name]) then return L["Asked"], nil end
    if entry.source == "chat" then
        return L["Ask to join"], function() AskByWhisper(entry) end, L["Whispers"] .. ": " .. Private.AskText(entry)
    end
    return L["Ask to join"], function() RequestJoin(name) end, L["The leader gets a window with your name and role and can let you in."]
end

-- For the menu of a row: what was done with them before.
local function RowPast(entry)
    local name = entry.name
    return name ~= nil and declined[name] == true, name ~= nil and declinedByMe[ShortName(name)] == true
end

-- What a row is about, ticked dungeons first: "Deadmines, Wailing Caverns +2".
local function WhereText(entry, most)
    if entry.source == "chat" then
        if #entry.dungeons == 0 then return L["Group post from chat"] end
        local names = {}
        for i, dungeon in ipairs(entry.dungeons) do
            if i > (most or 3) then
                names[#names] = names[#names] .. " +" .. (#entry.dungeons - i + 1)
                break
            end
            names[i] = dungeon.name
        end
        return table.concat(names, ", ")
    end
    local first, later = {}, {}
    for _, id in ipairs(entry.activityIDs) do
        local list = IsPicked(id) and first or later
        list[#list + 1] = id
    end
    for _, id in ipairs(later) do first[#first + 1] = id end
    return NameList(first, most or 3)
end

-- ── My own listing in the game's finder ─────────────────────────────────────

local listedAt               -- when it was made, if that was seen

-- The game says something about it changed; created is true for a new one.
local function ListingChanged(created)
    if created == true then listedAt = GetTime() end
    Tell("listing")
end

-- nil when I am not listed, else { ids, age = seconds since it was made, or nil }.
local function MyListing()
    if not (C_LFGList and Ask(C_LFGList.HasActiveEntryInfo)) then
        listedAt = nil
        return nil
    end
    local info = Call(C_LFGList.GetActiveEntryInfo)
    local ids = {}
    if type(info) == "table" and not IsSecret(info.activityIDs) and type(info.activityIDs) == "table" then
        for _, id in ipairs(info.activityIDs) do
            if Number(id) then ids[#ids + 1] = id end
        end
    end
    return { ids = ids, age = listedAt and GetTime() - listedAt or nil }
end

-- What would be listed: the ticked dungeons of the category on the page that
-- have room for my group, the ones of my level first, as many as the game
-- takes. The second answer is why there are none.
local function ToList()
    local picked = PickedIn()
    if #picked == 0 then return picked, L["Tick at least one dungeon on the left first."] end
    local size, fits, others = GroupSize(), {}, {}
    for _, id in ipairs(picked) do
        local most = ActivitySize(id)
        if not most or size < most then
            local low, high = ActivityLevels(id)
            local list = (not low or Fit(low, high) == "fits") and fits or others
            list[#list + 1] = id
        end
    end
    for _, id in ipairs(others) do fits[#fits + 1] = id end
    if #fits == 0 then return fits, L["Your group is too big for the ticked dungeons."] end
    for i = #fits, K.MAX_LISTED + 1, -1 do fits[i] = nil end
    return fits
end

-- True when the ticks on the page are not what I am listed for. A listing stays
-- in its category: to change that, it is removed and made again.
local function ListingDiffers(listing)
    local info = listing.ids[1] and ActivityInfo(listing.ids[1])
    if info and Number(info.categoryID) ~= settings.categoryID then return false end
    local ids = ToList()
    if #ids == 0 then return false end
    if #ids ~= #listing.ids then return true end
    local now = {}
    for _, id in ipairs(listing.ids) do now[id] = true end
    for _, id in ipairs(ids) do
        if not now[id] then return true end
    end
    return false
end

-- Lists me (or my group), or changes the listing that stands. ⚠ Needs a click.
local function ListMe()
    local can, why = Private.CanSearch()
    if not can or not C_LFGList.CreateListing then
        Say(why or L["This client has no group search. Chat posts still show."])
        return false
    end
    if InCombatLockdown() then
        Say(L["Not in combat."])
        return false
    end
    if not CanList() then
        Say(L["Only the group's leader can list it."])
        return false
    end
    local ids, none = ToList()
    if #ids == 0 then
        Say(none)
        return false
    end
    local ok, accepted
    if MyListing() and C_LFGList.UpdateListing then
        -- The same three things the game's own window sends.
        ok, accepted = pcall(C_LFGList.UpdateListing, {
            activityIDs = ids, newPlayerFriendly = settings.listNewbies == true,
            voiceMode = Enum and Enum.LFGEntryVoiceMode and Enum.LFGEntryVoiceMode.None or 0,
        })
    else
        ok, accepted = pcall(C_LFGList.CreateListing, {
            activityIDs = ids, newPlayerFriendly = settings.listNewbies == true,
            generalPlaystyle = tonumber(settings.listStyle) or DEFAULTS.listStyle,
            voiceMode = Enum and Enum.LFGEntryVoiceMode and Enum.LFGEntryVoiceMode.None or 0,
        })
    end
    if not ok or accepted == false then
        Say(L["The game refused the listing."])
        return false
    end
    if #PickedIn() > K.MAX_LISTED then
        Say(L["The game takes %d dungeons at most, so only the first %d are listed."]:format(K.MAX_LISTED, K.MAX_LISTED))
    end
    return true
end

local function Delist()
    if not (C_LFGList and C_LFGList.RemoveListing) then return end
    if InCombatLockdown() then
        Say(L["Not in combat."])
        return
    end
    pcall(C_LFGList.RemoveListing)
end

-- Is this activity one of my level? Two levels short still counts.
local function IsMyLevel(activity)
    local fit = Fit(activity.min, activity.max)
    return fit == "fits" or fit == "near"
end

-- Ticks every dungeon of my level in the category on the page, or unticks them.
local function PickMyLevel(on)
    for _, activity in ipairs(GetActivities(settings.categoryID)) do
        if IsMyLevel(activity) then SetPicked(activity.id, on) end
    end
end

-- Whether every one of them is ticked.
local function MyLevelPicked()
    for _, activity in ipairs(GetActivities(settings.categoryID)) do
        if IsMyLevel(activity) and not IsPicked(activity.id) then return false end
    end
    return true
end

local function ForgetActions()
    wipe(asked)
    wipe(invited)
    wipe(declined)
    wipe(declinedByMe)
    mode, wanted, wasInGroup = nil, nil, nil
end

-- ── Handed to the files after this one ──────────────────────────────────────

Private.Mode, Private.SetMode, Private.GroupChanged = Mode, SetMode, GroupChanged
Private.MissingRoles, Private.NeededRoles, Private.SetNeeded = MissingRoles, NeededRoles, SetNeeded
Private.RoleFit, Private.LevelsOf, Private.AgeOf = RoleFit, LevelsOf, AgeOf
Private.BuildList, Private.FilterCount, Private.ResetFilters = BuildList, FilterCount, ResetFilters
Private.SavePreset, Private.UsePreset, Private.PresetName = SavePreset, UsePreset, PresetName
Private.Invite, Private.RequestJoin, Private.Who = Invite, RequestJoin, Who
Private.Decline, Private.UndoDecline, Private.ForgetDeclined = Decline, UndoDecline, ForgetDeclined
Private.HidePlayer, Private.OnSystemLine = HidePlayer, OnSystemLine
Private.RowAction, Private.RowPast, Private.WhereText = RowAction, RowPast, WhereText
Private.MyListing, Private.ListingChanged = MyListing, ListingChanged
Private.ToList, Private.ListingDiffers = ToList, ListingDiffers
Private.ListMe, Private.Delist = ListMe, Delist
Private.IsMyLevel, Private.PickMyLevel, Private.MyLevelPicked = IsMyLevel, PickMyLevel, MyLevelPicked
Private.ForgetActions = ForgetActions
