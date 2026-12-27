--[[
    Spike evolved HUB
    Juego: HIMO Spike Evolved
    UI: Eze UI (eze_ui.lua)
    Tabs: Defense (Auto Dive estilo Eze Hub, Landing Marker, Auto Block) / Serving (Curve Serve, Auto Serve, Super Serve, Aim Assist) / Blatant (Hitbox Expander, Hitbox Visualizer, Ball Tracer, Infinite Jump, No Cooldowns) / Misc (Infinite Stamina, Reach, Infinite Solar Burn, Combat HUD + Combat: Auto Spike Timing, Auto Bump, Perfect Set (Alta/Rapida, ping o companero), Force Sweet Spot, Curve Spike, Payload Boost, Automation: Auto Ability Trigger, Auto Double Jump, Auto Air Dash, Auto Set Ping) / Player (Jump Height, Walk Speed, Traits: Trait Spoofer todos los traits + Presets + Max Trait Tier + Trait Tier Editor + Snipe Exploit + Snipe Force Super + Sin limite 6 + Owner Bypass local + Ability Ready Spoof)
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

--// Eze UI
local GENV = (type(getgenv) == "function" and getgenv()) or _G
if type(GENV.SpikeEvolvedHubUnload) == "function" then
    pcall(GENV.SpikeEvolvedHubUnload)
end

local EZE_UI_URLS = {
    "https://raw.githubusercontent.com/mechupacristopher-creator/lua/main/lib/eze_ui.lua",
    "https://cdn.jsdelivr.net/gh/mechupacristopher-creator/lua@main/lib/eze_ui.lua",
    "https://raw.githack.com/mechupacristopher-creator/lua/main/lib/eze_ui.lua",
    "https://raw.githubusercontent.com/salvatore4748/spike-evolved-hub/main/eze_ui.lua",
    "https://cdn.jsdelivr.net/gh/salvatore4748/spike-evolved-hub@main/eze_ui.lua",
    "https://raw.githack.com/salvatore4748/spike-evolved-hub/main/eze_ui.lua",
}

-- GitHub raw puede responder 404/429 o HTML; probamos mirrors antes de rendirnos.
local function fetchLuaSource(urls)
    local lastErr = "sin URLs"
    for _, url in ipairs(urls) do
        local httpGet = game.HttpGet
        if type(httpGet) ~= "function" then
            httpGet = game.HttpGetAsync
        end
        if type(httpGet) ~= "function" then
            return nil, "el executor no tiene HttpGet"
        end
        local ok, body = pcall(httpGet, game, url)
        if ok and type(body) == "string" and #body > 0 then
            local head = body:sub(1, 256)
            if not head:match("^%s*<") and not head:match("^%s*404:") and not head:match("^%s*429:") and not head:match("^%s*{") then
                return body
            end
            lastErr = "respuesta no valida (" .. tostring(#body) .. " bytes) de " .. url
        else
            lastErr = tostring(body)
        end
    end
    return nil, lastErr
end

local EZE_UI_SOURCE, ezeFetchErr = fetchLuaSource(EZE_UI_URLS)
local loadOk, Library = false, nil
if EZE_UI_SOURCE then
    local chunk, compileErr = loadstring(EZE_UI_SOURCE)
    if chunk then
        local runOk, result = pcall(chunk)
        if runOk and type(result) == "table" then
            loadOk, Library = true, result
        else
            loadOk, Library = false, tostring(result)
        end
    else
        loadOk, Library = false, "error de compilacion: " .. tostring(compileErr)
    end
else
    loadOk, Library = false, "error de descarga: " .. tostring(ezeFetchErr)
end

if not loadOk or type(Library) ~= "table" then
    warn("[Spike evolved HUB] No se pudo cargar Eze UI: " .. tostring(Library))
    return
end

local function notifyHub(text)
    if type(Library.create_notification) ~= "function" then
        return
    end
    pcall(function()
        Library:create_notification({
            name = text,
            title = "Spike evolved HUB",
            duration = 4,
        })
    end)
end

--// Modulos del juego
local function requireModule(parent, name, timeout)
    if not parent then
        return nil
    end
    local module = parent:WaitForChild(name, timeout or 15)
    if not module then
        return nil
    end
    local ok, result = pcall(require, module)
    if not ok then
        warn(("[Spike evolved HUB] Error cargando %s: %s"):format(name, tostring(result)))
        return nil
    end
    return result
end

local VB = ReplicatedStorage:WaitForChild("VB", 20)
local VBClient = ReplicatedStorage:WaitForChild("VBClient", 20)
local BallMath = requireModule(VB, "BallMath", 10)
local Config = requireModule(VB, "Config", 10)
local InputCtl = requireModule(VBClient, "InputCtl", 10)
local BallView = requireModule(VBClient, "BallView", 10)

if not InputCtl or type(InputCtl.Dive) ~= "function" or type(InputCtl.BallInfo) ~= "function" then
    warn("[Spike evolved HUB] No se pudo cargar InputCtl. Ejecuta el script dentro de una partida.")
    notifyHub("No se pudo cargar InputCtl del juego. Entra a una partida y vuelve a ejecutar el script.")
    return
end

local BALL_CFG = (Config and Config.Ball) or {}
local BALL_RADIUS = tonumber(BALL_CFG.Radius) or 1

-- Ajustes del Auto Dive (logica portada del Eze Hub)
local EZE_DIVE_MIN_DIST = 5
local EZE_DIVE_MAX_DIST = 28
local EZE_DIVE_MAX_LEAD = 1.2
local EZE_DIVE_TRIGGER_LEAD = 0.42
local EZE_DIVE_COOLDOWN = 0.8
local EZE_DIVE_BUSY_TIME = 0.6
local EZE_DIVE_MOVE_HOLD = 0.3

-- Ajustes del Reach
local REACH_MIN_DIST = 9.0
local REACH_MAX_DIST = 150.0
local REACH_COOLDOWN = 0.35
local REACH_ACTIONS = {
    spike = true,
    bump = true,
    serve = true,
    setEnd = true,
    block = true,
}

local State = {
    autoDive = false,
    autoDiveBusy = false,
    infiniteStamina = false,
    landingMarker = false,
    reach = false,
    curveServe = false,
    curveServeCorner = "Random",
    autoServe = false,
    superServe = false,
    hitboxExpander = false,
    hitboxScale = 150,
    hitboxVisualizer = false,
    ballTracer = false,
    infiniteJump = false,
    noCooldowns = false,
    infiniteSolarBurn = false,
    autoSpike = false,
    curveSpike = false,
    curveSpikeCorner = "Random",
    autoBump = false,
    perfectSet = false,
    perfectSetPlacement = "Alta",
    autoBlock = false,
    forceSweetSpot = false,
    payloadPowerSuper = false,
    payloadAerial = false,
    payloadDive = false,
    payloadCharge = false,
    aimAssist = false,
    aimAssistMode = "Esquina",
    aimAssistCorner = "Random",
    autoAbility = false,
    autoDoubleJump = false,
    autoAirDash = false,
    autoSetPing = false,
    combatHud = false,
    traitSpoofer = false,
    spoofedTraits = {},
    spoofedTraitsCSV = "",
    snipeExploit = false,
    snipeForceSuper = false,
    maxTraitTier = false,
    traitTierEditor = false,
    traitTierLevel = 5,
    traitNoSlotLimit = false,
    ownerTraitBypass = false,
    abilityReadySpoof = false,
    traitPresetSlot = "1",
    traitPresets = {},
    jumpHeightPercent = 100,
    jumpHeightMult = 1,
    jumpPowerFactor = 1,
    walkSpeedPercent = 100,
    walkSpeedMult = 1,
}

--// Tokens de traits que acepta el juego (Config.Traits). Se usa tambien para
-- el editor de tier por trait (atributo TraitTiers).
local PREFERRED_TRAIT_TOKENS = {
    "curve",
    "solar_flare",
    "thunder",
    "razor_wind",
    "white_spark",
    "super_spike",
    "snipe",
    "beast_pounce",
    "angelic_grace",
    "steel_blood",
    "blood_fang",
    "air_dash",
    "double_jump",
    "jump_control",
    "spike_control",
    "featherfall",
    "starlight",
    "zero_set",
    "himo",
    "dump",
    "limitless_growth",
    "guardian_anchor",
    "magnet_set",
    "golden_ace",
}

local TRAIT_OPTIONS = {}
local TRAIT_VALID = {}
do
    local seen = {}
    local function addTraitToken(token)
        if type(token) ~= "string" or token == "" or seen[token] then
            return
        end
        if Config and type(Config.Traits) == "table" and Config.Traits[token] == nil then
            return
        end
        seen[token] = true
        TRAIT_OPTIONS[#TRAIT_OPTIONS + 1] = token
        TRAIT_VALID[token] = true
    end

    for _, token in ipairs(PREFERRED_TRAIT_TOKENS) do
        addTraitToken(token)
    end
    if Config and type(Config.Traits) == "table" then
        local rest = {}
        for token in pairs(Config.Traits) do
            if type(token) == "string" and not seen[token] then
                rest[#rest + 1] = token
            end
        end
        table.sort(rest)
        for _, token in ipairs(rest) do
            addTraitToken(token)
        end
    end
end

local function buildTraitTiersCSV(level)
    local lvl = math.clamp(math.floor(tonumber(level) or 5), 0, 5)
    local parts = {}
    for _, token in ipairs(TRAIT_OPTIONS) do
        parts[#parts + 1] = token .. ":" .. lvl
    end
    return table.concat(parts, ",")
end

local traitTiersCsvCache = ""
local traitTiersCsvLevel = -1
local function getTraitTiersCSV()
    local level = math.clamp(math.floor(tonumber(State.traitTierLevel) or 5), 0, 5)
    if traitTiersCsvLevel ~= level or traitTiersCsvCache == "" then
        traitTiersCsvLevel = level
        traitTiersCsvCache = buildTraitTiersCSV(level)
    end
    return traitTiersCsvCache
end

-- El cache de Config.ComputeTraitModifiers solo se invalida con AttributeChanged:
-- escribir TraitTiers en el personaje (solo cliente) fuerza el recache al
-- activar el editor o mover el slider, y se restaura al desactivarlo.
local traitTierOriginalCaptured = false
local traitTierOriginalValue = nil

local function captureTraitTierOriginal()
    if traitTierOriginalCaptured then
        return
    end
    traitTierOriginalCaptured = true
    local char = LocalPlayer.Character
    if not char then
        return
    end
    local ok, value = pcall(function()
        return char:GetAttribute("TraitTiers")
    end)
    if ok then
        traitTierOriginalValue = value
    end
end

local function applyTraitTierAttr()
    local char = LocalPlayer.Character
    if not char then
        return
    end
    if State.traitTierEditor then
        pcall(function()
            char:SetAttribute("TraitTiers", getTraitTiersCSV())
        end)
    elseif traitTierOriginalCaptured then
        local original = traitTierOriginalValue
        traitTierOriginalCaptured = false
        traitTierOriginalValue = nil
        pcall(function()
            char:SetAttribute("TraitTiers", original)
        end)
    end
end

local originalCanUseOwnerTraits = nil
if Config and type(Config.CanUseOwnerTraits) == "function" then
    originalCanUseOwnerTraits = Config.CanUseOwnerTraits
end

local realOwnerTraitsAllowed = nil
local function isRealOwnerTraitsAllowed()
    if realOwnerTraitsAllowed ~= nil then
        return realOwnerTraitsAllowed
    end
    if originalCanUseOwnerTraits == nil then
        realOwnerTraitsAllowed = false
        return false
    end
    local ok, result = pcall(originalCanUseOwnerTraits, LocalPlayer)
    realOwnerTraitsAllowed = ok and result == true
    return realOwnerTraitsAllowed
end

-- Stop Time congela toda la partida y, con Auto Ability activo, se dispara en
-- bucle. Mientras el bypass este activo en una cuenta sin permisos reales,
-- ese trait no entra al CSV local.
local function isBlockedBypassTrait(token)
    return token == "stop_time" and State.ownerTraitBypass == true and not isRealOwnerTraitsAllowed()
end

local ownerTraitBypassFn = nil

local function isLocalPlayerArg(who)
    if who == nil or who == LocalPlayer or who == LocalPlayer.Character then
        return true
    end
    if typeof(who) == "number" then
        return who == LocalPlayer.UserId
    end
    if typeof(who) == "Instance" then
        if who:IsA("Player") then
            return who == LocalPlayer
        end
        local ok, plr = pcall(function()
            return Players:GetPlayerFromCharacter(who)
        end)
        return ok and plr == LocalPlayer
    end
    return false
end

local function applyOwnerTraitBypass()
    if not Config or originalCanUseOwnerTraits == nil then
        return
    end
    if State.ownerTraitBypass then
        if not ownerTraitBypassFn then
            ownerTraitBypassFn = function(who)
                if State.ownerTraitBypass ~= true then
                    return originalCanUseOwnerTraits(who)
                end
                if isLocalPlayerArg(who) then
                    return true
                end
                local ok, result = pcall(originalCanUseOwnerTraits, who)
                return ok and result == true
            end
        end
        if Config.CanUseOwnerTraits ~= ownerTraitBypassFn then
            Config.CanUseOwnerTraits = ownerTraitBypassFn
        end
    elseif Config.CanUseOwnerTraits == ownerTraitBypassFn then
        Config.CanUseOwnerTraits = originalCanUseOwnerTraits
    end
end

local function spoofedZeroSetMaxStacks()
    local zeroSetCfg = Config and Config.ZeroSet
    local maxStacks = type(zeroSetCfg) == "table" and tonumber(zeroSetCfg.MaxStacks) or 5
    if not maxStacks or maxStacks <= 0 then
        maxStacks = 5
    end
    return maxStacks
end

local function pickFillCornerSign(side, corner)
    if corner == "Left" then
        return -side
    end
    if corner == "Right" then
        return side
    end
    return (math.random() < 0.5) and side or -side
end

--// Payload Boost: fuerza campos de gameplay que el cliente envia en los
-- remotos Input. Solo modifica el payload saliente; el servidor decide si
-- los acepta o los revalida.
local function applyPayloadBoosts(action, args)
    local payload = args[3]
    if type(payload) ~= "table" then
        if action == "spikeStart" and State.payloadAerial then
            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            if hrp then
                args[3] = {
                    airDashed = true,
                    dashPos = hrp.Position,
                    dashVel = hrp.AssemblyLinearVelocity,
                }
                args.n = math.max(tonumber(args.n) or 0, 3)
            end
        end
        return
    end

    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")

    if action == "spike" then
        if payload.power ~= nil then
            local isDump = payload.dumpSpike == true
            if State.payloadPowerSuper and not isDump then
                payload.power = 1
                payload.super = true
                payload.gaugeFill = 1
                payload.gaugeSuper = true
                payload.noGauge = nil
            end
            if State.payloadAerial then
                payload.thunderApex = true
                payload.beastCharge = 1
                payload.beastRunFrac = 1
                payload.feintSecond = true
                payload.usedSpikeControl = true
                payload.autoSwing = true
                payload.angelOvercharge = 1
                payload.azureStackCharge = 1
                payload.dragonOverlimit = true
                if hrp then
                    payload.airDashed = true
                    payload.dashPos = hrp.Position
                    payload.dashVel = hrp.AssemblyLinearVelocity
                    payload.blinkPos = hrp.Position
                    payload.blinkVel = hrp.AssemblyLinearVelocity
                end
                if payload.dumpSpike == true then
                    payload.dumpSetHoldDur = 1
                end
            end
        end
        return
    end

    if action == "bump" then
        if payload.power ~= nil and State.payloadPowerSuper then
            payload.power = 1
            payload.super = true
        end
        return
    end

    if action == "spikeStart" and State.payloadAerial and hrp then
        payload.airDashed = true
        payload.dashPos = hrp.Position
        payload.dashVel = hrp.AssemblyLinearVelocity
        return
    end

    if action == "toss" and State.payloadCharge then
        if payload.charge ~= nil then
            payload.charge = 1
        end
        return
    end

    if action == "setEnd" and State.payloadCharge then
        if payload.charge ~= nil then
            payload.charge = 1
        end
        return
    end

    if action == "dive" and State.payloadDive then
        payload.himoChain = true
        local currentChain = tonumber(payload.chainCount) or 0
        local himoCfg = Config and Config.Himo
        local maxChains = type(himoCfg) == "table" and tonumber(himoCfg.IceSlideMaxChains) or 6
        if not maxChains or maxChains <= 0 then
            maxChains = 6
        end
        payload.chainCount = math.max(currentChain, maxChains)
        payload.stamina = 1
        payload.exhausted = false
        if hrp then
            payload.startPos = payload.startPos or hrp.Position
            local match = InputCtl.Match
            local myTeam = match and (match.myTeam or InputCtl.Team) or nil
            local dir = nil
            if match and typeof(match.origin) == "Vector3" and (myTeam == 1 or myTeam == 2) then
                local side = myTeam == 1 and 1 or -1
                local origin = match.origin
                local depth = tonumber(match.depth) or 33.5
                local halfWidth = (tonumber(match.width) or 37.5) * 0.5
                local zSign = pickFillCornerSign(side, State.aimAssistCorner or "Random")
                local target = Vector3.new(
                    origin.X + side * math.max(depth - 1.5, 8),
                    origin.Y,
                    origin.Z + zSign * math.max(halfWidth - 1.2, 4)
                )
                dir = Vector3.new(target.X - hrp.Position.X, 0, target.Z - hrp.Position.Z)
            end
            if dir and dir.Magnitude > 0.05 then
                payload.diveVec = dir.Unit
            elseif payload.diveVec == nil then
                local side = (myTeam == 1) and 1 or -1
                payload.diveVec = Vector3.new(side, 0, 0)
            end
        end
    end
end

--// Infinite Stamina: forzar stamina=1 en los remotos salientes
local inputRemote = nil
local aimRemote = nil
do
    local remotes = ReplicatedStorage:FindFirstChild("VBRemotes")
    if remotes then
        inputRemote = remotes:FindFirstChild("Input")
        aimRemote = remotes:FindFirstChild("Aim")
    end
end

--// Hitbox Expander: escala los reach bounds locales del modulo Config
local HITBOX_REACH_KEYS = {
    "ReachH", "ReachLow", "ReachHigh",
    "SetReachH", "SetReachLow", "SetReachHigh",
    "AirSetReachH", "AirSetReachLow", "AirSetReachHigh",
    "SpikeReachH", "SpikeLow", "SpikeHigh",
    "ServeReachH", "ServeLow", "ServeHigh",
    "JumpServeReachH", "JumpServeLow", "JumpServeHigh",
    "DiveReachH", "DiveLow", "DiveHigh",
    "BlockReachH", "BlockLow", "BlockHigh",
}
local hitboxBase = {}
do
    local hit = Config and Config.Hit
    if type(hit) == "table" then
        for _, key in ipairs(HITBOX_REACH_KEYS) do
            local value = hit[key]
            if type(value) == "number" then
                hitboxBase[key] = value
            end
        end
    end
end

local function applyHitboxScale()
    if not Config or type(Config.Hit) ~= "table" then
        return
    end
    local scale = 1
    if State.hitboxExpander then
        scale = math.clamp(tonumber(State.hitboxScale) or 150, 100, 300) / 100
    end
    for key, base in pairs(hitboxBase) do
        Config.Hit[key] = base * scale
    end
end

--// No Cooldowns: guarda los valores originales y los aplica o restaura
local cooldownBase = nil
local function captureCooldownBase()
    if cooldownBase then
        return cooldownBase
    end
    local base = { hit = {}, player = {} }
    if Config and type(Config.Hit) == "table" then
        for _, key in ipairs({ "BumpCooldown", "SetCooldown", "SpikeCooldown", "FeintSwingCooldown", "BlockCooldown" }) do
            local value = tonumber(Config.Hit[key])
            if value then
                base.hit[key] = value
            end
        end
    end
    if Config and type(Config.Player) == "table" then
        for _, key in ipairs({ "JumpCooldown", "JumpLandCooldown", "DiveCooldown" }) do
            local value = tonumber(Config.Player[key])
            if value then
                base.player[key] = value
            end
        end
    end
    cooldownBase = base
    return base
end

local function applyNoCooldowns()
    local base = captureCooldownBase()
    local factor = State.noCooldowns and 0 or 1
    if Config and type(Config.Hit) == "table" then
        for key, value in pairs(base.hit) do
            Config.Hit[key] = value * factor
        end
    end
    if Config and type(Config.Player) == "table" then
        for key, value in pairs(base.player) do
            Config.Player[key] = value * factor
        end
    end
    if not State.noCooldowns and InputCtl then
        pcall(function()
            InputCtl._effJumpCooldown = base.player.JumpCooldown or 0.82
        end)
    end
end

local function tickNoCooldowns()
    if not State.noCooldowns or not InputCtl then
        return
    end
    pcall(function()
        InputCtl._lastBumpT = 0
        InputCtl._lastSetT = 0
        InputCtl._lastBlockT = 0
        InputCtl._lastAirSetReleaseT = nil
        InputCtl._lastDive = 0
        InputCtl._lastAirDashT = 0
        InputCtl._lastShineDashT = 0
        InputCtl._effJumpCooldown = 0.01
    end)
end

local tryReach = nil
local applyCurveServe = nil
local applyCurveSpike = nil
local tryHitboxBridge = nil
local reachFiring = false
local perfectSetAutoActive = false
local applyPerfectSetAim = nil
local applyAimAssist = nil
local autoAbilityNextT = 0
local autoMoveNextT = 0
local autoSetPingNextT = 0
local autoAbilityLastFire = {}
local staminaHookInstalled = false
local function ensureStaminaHook()
    if staminaHookInstalled then
        return staminaHookInstalled
    end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
        return false
    end

    -- Extra traits (snipe) se anaden despues del limite de 6: el bucle de
    -- Config.GetTraitList procesa todos los tokens del CSV, no corta en 6.
    local function mergeTraitCSV(selectedCSV, realCSV, extraCSV)
        local seen = {}
        local list = {}
        local function addToken(token)
            token = tostring(token)
            if token == "" or token == "__NONE__" or seen[token] then
                return
            end
            if isBlockedBypassTrait(token) then
                return
            end
            if Config and type(Config.Traits) == "table" and Config.Traits[token] == nil then
                return
            end
            seen[token] = true
            list[#list + 1] = token
        end
        if type(selectedCSV) == "string" then
            for token in string.gmatch(selectedCSV, "[^,]+") do
                addToken(token)
            end
        end
        if type(realCSV) == "string" and realCSV ~= "__NONE__" then
            for token in string.gmatch(realCSV, "[^,]+") do
                addToken(token)
            end
        end
        if not State.traitNoSlotLimit then
            while #list > 6 do
                table.remove(list)
            end
        end
        if type(extraCSV) == "string" then
            for token in string.gmatch(extraCSV, "[^,]+") do
                addToken(token)
            end
        end
        if #list == 0 then
            return nil
        end
        return table.concat(list, ",")
    end

    local ok = pcall(function()
        local oldNamecall
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()
            if method == "GetAttribute" then
                local attr = ...
                local char = LocalPlayer.Character
                if self == LocalPlayer or (char and self == char) then
                    if (State.infiniteSolarBurn or State.abilityReadySpoof)
                        and (attr == "SolarFlareBurn" or attr == "SolarFlareActive") then
                        if attr == "SolarFlareBurn" then
                            return 0
                        end
                        return true
                    end
                    if State.abilityReadySpoof then
                        if attr == "StarlightCharge" then
                            return 100
                        end
                        if attr == "HimoFreezeMeter" then
                            return 1
                        end
                        if attr == "HimoWaveInRange" then
                            return true
                        end
                        if attr == "ZeroSetStacks" then
                            return spoofedZeroSetMaxStacks()
                        end
                        if attr == "MirageReadyAt" or attr == "TyphoonClutchReadyAt"
                            or attr == "KingSwapCooldownUntil" or attr == "KingSwapUntil"
                            or attr == "TimeStopCooldownUntil" then
                            return 0
                        end
                        if attr == "MirageArmed" then
                            return false
                        end
                    end
                    if State.traitTierEditor and attr == "TraitTiers" then
                        return getTraitTiersCSV()
                    end
                    local selectedCSV = State.traitSpoofer and State.spoofedTraitsCSV or ""
                    local extraCSV = State.snipeExploit and "snipe" or ""
                    if selectedCSV ~= "" or extraCSV ~= "" then
                        if attr == "TraitsCSV" or attr == "AdminTempTraitsCSV" then
                            local okReal, realValue = pcall(oldNamecall, self, ...)
                            local merged = mergeTraitCSV(
                                selectedCSV,
                                okReal and typeof(realValue) == "string" and realValue or "",
                                extraCSV
                            )
                            if merged then
                                return merged
                            end
                        elseif attr == "ForcedTraitsCSV" then
                            local okReal, realValue = pcall(oldNamecall, self, ...)
                            if okReal and typeof(realValue) == "string" and realValue ~= "" then
                                local merged = mergeTraitCSV(selectedCSV, realValue, extraCSV)
                                if merged then
                                    return merged
                                end
                            end
                        end
                    end
                    if State.maxTraitTier and attr == "ForcedTraitTierAll" then
                        return 5
                    end
                end
            end
            if aimRemote and self == aimRemote and (method == "FireServer" or method == "fireServer") then
                local aimArgs = table.pack(...)
                local aimAction = aimArgs[1]
                local aimHandled = false
                if perfectSetAutoActive and applyPerfectSetAim ~= nil and aimAction == "setAim" then
                    local aimOk, aimTarget, aimPayload = pcall(applyPerfectSetAim, "setAim", aimArgs[2], aimArgs[3])
                    if aimOk and typeof(aimTarget) == "Vector3" then
                        aimArgs[2] = aimTarget
                        if type(aimPayload) == "table" then
                            aimArgs[3] = aimPayload
                            aimArgs.n = math.max(tonumber(aimArgs.n) or 0, 3)
                        end
                        aimHandled = true
                    end
                end
                if not aimHandled and State.aimAssist and applyAimAssist ~= nil then
                    pcall(applyAimAssist, aimAction, aimArgs)
                end
                return oldNamecall(self, table.unpack(aimArgs, 1, aimArgs.n))
            end
            if inputRemote and self == inputRemote then
                if method == "FireServer" or method == "fireServer" then
                    local args = table.pack(...)
                    local action = args[1]
                    local payload = args[3]
                    if State.infiniteStamina and type(payload) == "table" and (payload.stamina ~= nil or action == "dive") then
                        payload.stamina = 1
                        if action == "dive" or payload.exhausted ~= nil then
                            payload.exhausted = false
                        end
                    end
                    if State.snipeForceSuper and action == "spike" and type(payload) == "table"
                        and payload.dumpSpike ~= true and payload.power ~= nil then
                        payload.power = 1
                        payload.super = true
                    end
                    if State.superServe and action == "bump" and type(payload) == "table"
                        and InputCtl.Serving == true and InputCtl.Tossed == true and payload.power ~= nil then
                        payload.power = 1
                        payload.super = true
                    end
                    if State.forceSweetSpot and action == "spike" and type(payload) == "table"
                        and payload.dumpSpike ~= true and payload.power ~= nil then
                        payload.sweetSpot = 1
                        payload.idealSpot = true
                    end
                    if type(action) == "string" then
                        applyPayloadBoosts(action, args)
                    end
                    local aimHandled = false
                    if perfectSetAutoActive and applyPerfectSetAim ~= nil
                        and (action == "setStart" or action == "setAim" or action == "setEnd") then
                        local aimOk, aimTarget, aimPayload = pcall(applyPerfectSetAim, action, args[2], args[3])
                        if aimOk and typeof(aimTarget) == "Vector3" then
                            args[2] = aimTarget
                            if type(aimPayload) == "table" then
                                args[3] = aimPayload
                                args.n = math.max(tonumber(args.n) or 0, 3)
                            end
                            aimHandled = true
                        end
                    end
                    if not reachFiring and State.curveServe and applyCurveServe then
                        local curveOk, curveHandled = pcall(applyCurveServe, action, args)
                        if curveOk and curveHandled then
                            aimHandled = true
                        end
                    end
                    if not reachFiring and State.curveSpike and applyCurveSpike then
                        local curveOk, curveHandled = pcall(applyCurveSpike, action, args)
                        if curveOk and curveHandled then
                            aimHandled = true
                        end
                    end
                    if not aimHandled and State.aimAssist and applyAimAssist ~= nil then
                        pcall(applyAimAssist, action, args)
                    end
                    if not reachFiring and State.reach and tryReach and type(action) == "string" then
                        local reachOk, handled = pcall(tryReach, action, args, self)
                        if reachOk and handled then
                            return
                        end
                    end
                    if not reachFiring and State.hitboxExpander and tryHitboxBridge and type(action) == "string" then
                        local hbOk, hbHandled = pcall(tryHitboxBridge, action, args, self)
                        if hbOk and hbHandled then
                            return
                        end
                    end
                    return oldNamecall(self, table.unpack(args, 1, args.n))
                end
            end
            return oldNamecall(self, ...)
        end)
    end)
    staminaHookInstalled = ok
    return ok
end

ensureStaminaHook()
if not inputRemote then
    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("VBRemotes", 20)
        local remote = remotes and remotes:WaitForChild("Input", 10)
        if remote then
            inputRemote = remote
        end
    end)
end

--// Player: Jump Height + Walk Speed
local jumpHumanoid = nil
local jumpHookInstalled = false
local jumpFallbackGrounded = true
local jumpWalkRawSpeed = nil
local jumpCharConnection = nil

local function refreshJumpHumanoid()
    local char = LocalPlayer.Character
    jumpHumanoid = char and char:FindFirstChildOfClass("Humanoid") or nil
    jumpFallbackGrounded = true
    jumpWalkRawSpeed = nil
end

refreshJumpHumanoid()
jumpCharConnection = LocalPlayer.CharacterAdded:Connect(function()
    task.defer(refreshJumpHumanoid)
end)

local function setJumpHeightPercent(percent)
    local value = math.clamp(tonumber(percent) or 100, 50, 300)
    State.jumpHeightPercent = value
    State.jumpHeightMult = value / 100
    State.jumpPowerFactor = math.sqrt(State.jumpHeightMult)
end

local function setWalkSpeedPercent(percent)
    local value = math.clamp(tonumber(percent) or 100, 50, 300)
    State.walkSpeedPercent = value
    State.walkSpeedMult = value / 100
    if jumpHumanoid then
        local base = jumpWalkRawSpeed
        if not base or base <= 0 then
            base = (Config and Config.Player and tonumber(Config.Player.WalkSpeed)) or 16
        end
        jumpWalkRawSpeed = base
        if jumpHookInstalled then
            jumpHumanoid.WalkSpeed = base
        else
            jumpHumanoid.WalkSpeed = base * (State.walkSpeedMult or 1)
        end
    end
end

local function installJumpHook()
    if jumpHookInstalled then
        return true
    end
    if type(hookmetamethod) ~= "function" then
        return false
    end
    local ok, err = pcall(function()
        local oldNewindex
        oldNewindex = hookmetamethod(game, "__newindex", function(self, property, value)
            if self == jumpHumanoid and type(value) == "number" and value > 0 then
                if property == "JumpPower" then
                    local factor = State.jumpPowerFactor or 1
                    if factor ~= 1 then
                        value = value * factor
                    end
                elseif property == "JumpHeight" then
                    local mult = State.jumpHeightMult or 1
                    if mult ~= 1 then
                        value = value * mult
                    end
                elseif property == "WalkSpeed" then
                    jumpWalkRawSpeed = value
                    local mult = State.walkSpeedMult or 1
                    if mult ~= 1 then
                        value = value * mult
                    end
                end
            end
            return oldNewindex(self, property, value)
        end)
    end)
    if not ok then
        warn("[Spike evolved HUB] Jump Height hook no disponible: " .. tostring(err))
    end
    jumpHookInstalled = ok
    return ok
end

setJumpHeightPercent(100)
installJumpHook()

--// Eze UI
local refreshLabels
local pendingCombatText = "Combat: --"
do
    local Window = Library:window({
        name = "Spike evolved HUB",
        watermark = "HIMO Spike Evolved",
        badge = "SE",
    })

    local Tabs = {
        Defense = Window:Tab({ name = "Defense", icon = "lucide:shield", wide = true }),
        Serving = Window:Tab({ name = "Serving", icon = "lucide:target" }),
        Blatant = Window:Tab({ name = "Blatant", icon = "lucide:skull", wide = true }),
        Misc = Window:Tab({ name = "Misc", icon = "lucide:settings" }),
        Player = Window:Tab({ name = "Player", icon = "lucide:user" }),
    }

    local DefenseGroup = Tabs.Defense:Section({
        side = "left",
        name = "Defense",
        icon = "lucide:shield",
    })

    DefenseGroup:Toggle({
        name = "Auto Dive",
        default = false,
        Callback = function(value)
            State.autoDive = value == true
        end,
    })

    local autoDiveStatusLabel = DefenseGroup:Label({ name = "Estado: Auto Dive desactivado" })
    DefenseGroup:Toggle({
        name = "Landing Marker",
        default = false,
        Callback = function(value)
            State.landingMarker = value == true
        end,
    })
    DefenseGroup:Label({ name = "Marca el punto de caida y la cuenta atras." })
    DefenseGroup:Toggle({
        name = "Auto Block",
        default = false,
        Callback = function(value)
            State.autoBlock = value == true
        end,
    })
    DefenseGroup:Label({ name = "Bloqueo automatico en la red cuando el balon es del rival." })
    local ServingGroup = Tabs.Serving:Section({
        side = "left",
        name = "Serving",
        icon = "lucide:target",
    })

    ServingGroup:Toggle({
        name = "Curve Serve",
        default = false,
        Callback = function(value)
            State.curveServe = value == true
            if State.curveServe then
                ensureStaminaHook()
            end
        end,
    })
    ServingGroup:Dropdown({
        name = "Curve Serve Corner",
        items = { "Random", "Left", "Right" },
        default = "Random",
        Callback = function(value)
            if type(value) == "table" then
                value = value[1]
            end
            State.curveServeCorner = value or "Random"
        end,
    })
    ServingGroup:Label({ name = "Requiere el trait Curve. Saque automatico a la esquina con bola muy curvada." })
    ServingGroup:Toggle({
        name = "Auto Serve",
        default = false,
        Callback = function(value)
            State.autoServe = value == true
        end,
    })
    ServingGroup:Label({ name = "Toss + swing automaticos. Con Curve Serve activo ademas aplica la curva." })
    ServingGroup:Toggle({
        name = "Super Serve",
        default = false,
        Callback = function(value)
            State.superServe = value == true
            if State.superServe then
                ensureStaminaHook()
            end
        end,
    })
    ServingGroup:Label({ name = "Swing de saque con power maximo y super en el payload." })
    local AimAssistGroup = Tabs.Serving:Section({
        side = "right",
        name = "Aim Assist",
        icon = "lucide:crosshair",
    })

    AimAssistGroup:Toggle({
        name = "Aim Assist",
        default = false,
        Callback = function(value)
            State.aimAssist = value == true
            if State.aimAssist then
                ensureStaminaHook()
            end
        end,
    })
    AimAssistGroup:Dropdown({
        name = "Modo de objetivo",
        items = { "Esquina", "Centro", "Ping/Companero" },
        default = "Esquina",
        Callback = function(value)
            if type(value) == "table" then
                value = value[1]
            end
            State.aimAssistMode = tostring(value or "Esquina")
        end,
    })
    AimAssistGroup:Dropdown({
        name = "Esquina (remates/saques/dive)",
        items = { "Random", "Left", "Right" },
        default = "Random",
        Callback = function(value)
            if type(value) == "table" then
                value = value[1]
            end
            State.aimAssistCorner = tostring(value or "Random")
        end,
    })
    AimAssistGroup:Label({ name = "Esquina/Centro: remates, saques y dive. Ping/Companero: solo sets (setStart/setAim/setEnd)." })
    local BlatantGroup = Tabs.Blatant:Section({
        side = "left",
        name = "Blatant",
        icon = "lucide:skull",
    })

    BlatantGroup:Toggle({
        name = "Hitbox Expander",
        default = false,
        Callback = function(value)
            State.hitboxExpander = value == true
            if State.hitboxExpander then
                ensureStaminaHook()
            end
            applyHitboxScale()
        end,
    })

    BlatantGroup:Slider({
        name = "Hitbox Scale (%)",
        min = 100,
        max = 300,
        default = 150,
        decimals = 0,
        Callback = function(value)
            State.hitboxScale = math.clamp(tonumber(value) or 150, 100, 300)
            if State.hitboxExpander then
                applyHitboxScale()
            end
        end,
    })
    BlatantGroup:Label({ name = "Escala el reach local (Config.Hit) y hace un snap temporal al balon cuando el golpe esta fuera del reach normal pero dentro del expandido." })
    BlatantGroup:Toggle({
        name = "Hitbox Visualizer",
        default = false,
        Callback = function(value)
            State.hitboxVisualizer = value == true
        end,
    })
    BlatantGroup:Toggle({
        name = "Ball Tracer",
        default = false,
        Callback = function(value)
            State.ballTracer = value == true
        end,
    })
    BlatantGroup:Toggle({
        name = "Infinite Jump",
        default = false,
        Callback = function(value)
            State.infiniteJump = value == true
        end,
    })
    BlatantGroup:Toggle({
        name = "No Cooldowns",
        default = false,
        Callback = function(value)
            State.noCooldowns = value == true
            applyNoCooldowns()
        end,
    })
    BlatantGroup:Label({ name = "Visualizadores de hitbox/balon y salto/cooldowns automaticos." })
    local MiscGroup = Tabs.Misc:Section({
        side = "left",
        name = "Misc",
        icon = "lucide:wrench",
    })

    MiscGroup:Toggle({
        name = "Infinite Stamina",
        default = false,
        Callback = function(value)
            State.infiniteStamina = value == true
            if State.infiniteStamina then
                ensureStaminaHook()
            end
        end,
    })

    local staminaStatusLabel = MiscGroup:Label({ name = "Stamina: --" })
    MiscGroup:Toggle({
        name = "Reach",
        default = false,
        Callback = function(value)
            State.reach = value == true
            if State.reach then
                ensureStaminaHook()
            end
        end,
    })
    MiscGroup:Label({ name = "Teletransporte temporal al balon al golpear." })
    MiscGroup:Toggle({
        name = "Infinite Solar Burn",
        default = false,
        Callback = function(value)
            State.infiniteSolarBurn = value == true
            if State.infiniteSolarBurn then
                ensureStaminaHook()
            end
        end,
    })
    MiscGroup:Label({ name = "Barra de Solar Core siempre llena y activa en el cliente." })
    MiscGroup:Label({ name = "El cooldown de Dive (0.48s) se respeta aunque Infinite Stamina este activo." })
    local CombatGroup = Tabs.Misc:Section({
        side = "right",
        name = "Combat",
        icon = "lucide:target",
    })

    CombatGroup:Toggle({
        name = "Auto Spike Timing",
        default = false,
        Callback = function(value)
            State.autoSpike = value == true
            if State.autoSpike then
                ensureStaminaHook()
            end
        end,
    })
    CombatGroup:Label({ name = "Golpea automaticamente cuando el balon entra en tu ventana de spike." })
    CombatGroup:Toggle({
        name = "Curve Spike",
        default = false,
        Callback = function(value)
            State.curveSpike = value == true
            if State.curveSpike then
                ensureStaminaHook()
            end
        end,
    })
    CombatGroup:Dropdown({
        name = "Curve Spike Corner",
        items = { "Random", "Left", "Right" },
        default = "Random",
        Callback = function(value)
            if type(value) == "table" then
                value = value[1]
            end
            State.curveSpikeCorner = value or "Random"
        end,
    })
    CombatGroup:Label({ name = "Spikes curvados hacia la esquina. Requiere trait Curve." })
    CombatGroup:Toggle({
        name = "Auto Bump",
        default = false,
        Callback = function(value)
            State.autoBump = value == true
            if State.autoBump then
                ensureStaminaHook()
            end
        end,
    })
    CombatGroup:Toggle({
        name = "Perfect Set",
        default = false,
        Callback = function(value)
            State.perfectSet = value == true
            if State.perfectSet then
                ensureStaminaHook()
            end
        end,
    })
    CombatGroup:Dropdown({
        name = "Perfect Set Colocacion",
        items = { "Alta", "Rapida" },
        default = "Alta",
        Callback = function(value)
            if type(value) == "table" then
                value = value[1]
            end
            State.perfectSetPlacement = tostring(value or "Alta") == "Rapida" and "Rapida" or "Alta"
        end,
    })
    CombatGroup:Label({ name = "Alta = set alto (tap). Rapida = set rapido (mantener hasta morado, 0.5). Objetivo: VBSetPing -> companero atacante -> frente de la red." })
    CombatGroup:Toggle({
        name = "Force Sweet Spot",
        default = false,
        Callback = function(value)
            State.forceSweetSpot = value == true
            if State.forceSweetSpot then
                ensureStaminaHook()
            end
        end,
    })
    CombatGroup:Toggle({
        name = "Combat HUD",
        default = false,
        Callback = function(value)
            State.combatHud = value == true
        end,
    })
    local combatStatusLabel = CombatGroup:Label({ name = "Combat: --" })
    CombatGroup:Label({ name = "Bump/Set/SweetSpot automaticos + HUD de combate." })
    local PayloadGroup = Tabs.Misc:Section({
        side = "right",
        name = "Payload Boost",
        icon = "lucide:zap",
    })

    PayloadGroup:Toggle({
        name = "Max Power + Super + Gauge",
        default = false,
        Callback = function(value)
            State.payloadPowerSuper = value == true
            if State.payloadPowerSuper then
                ensureStaminaHook()
            end
        end,
    })
    PayloadGroup:Toggle({
        name = "Aerial Trait Payload",
        default = false,
        Callback = function(value)
            State.payloadAerial = value == true
            if State.payloadAerial then
                ensureStaminaHook()
            end
        end,
    })
    PayloadGroup:Toggle({
        name = "Dive Vector + Himo Chain",
        default = false,
        Callback = function(value)
            State.payloadDive = value == true
            if State.payloadDive then
                ensureStaminaHook()
            end
        end,
    })
    PayloadGroup:Toggle({
        name = "Set / Toss Charge Max",
        default = false,
        Callback = function(value)
            State.payloadCharge = value == true
            if State.payloadCharge then
                ensureStaminaHook()
            end
        end,
    })
    PayloadGroup:Label({ name = "Solo modifica el payload cliente (Input). El servidor puede aceptarlo o revalidarlo." })
    local AutomationGroup = Tabs.Misc:Section({
        side = "left",
        name = "Automation",
        icon = "lucide:zap",
    })

    AutomationGroup:Toggle({
        name = "Auto Ability Trigger",
        default = false,
        Callback = function(value)
            State.autoAbility = value == true
            if State.autoAbility then
                ensureStaminaHook()
            end
        end,
    })
    AutomationGroup:Toggle({
        name = "Auto Double Jump",
        default = false,
        Callback = function(value)
            State.autoDoubleJump = value == true
            if State.autoDoubleJump then
                ensureStaminaHook()
            end
        end,
    })
    AutomationGroup:Toggle({
        name = "Auto Air Dash",
        default = false,
        Callback = function(value)
            State.autoAirDash = value == true
            if State.autoAirDash then
                ensureStaminaHook()
            end
        end,
    })
    AutomationGroup:Toggle({
        name = "Auto Set Ping",
        default = false,
        Callback = function(value)
            State.autoSetPing = value == true
            if State.autoSetPing then
                autoSetPingNextT = 0
                ensureStaminaHook()
            end
        end,
    })
    AutomationGroup:Label({ name = "Requiere traits reales o spoofeados (double_jump, air_dash, etc.) y gates locales pasados. El servidor decide si acepta." })
    local PlayerGroup = Tabs.Player:Section({
        side = "left",
        name = "Player",
        icon = "lucide:user",
    })

    PlayerGroup:Slider({
        name = "Jump Height (%)",
        min = 50,
        max = 300,
        default = 100,
        decimals = 0,
        Callback = function(value)
            setJumpHeightPercent(value)
        end,
    })
    PlayerGroup:Label({ name = "100% = salto normal. 200% = salto al doble de altura." })
    PlayerGroup:Slider({
        name = "Walk Speed (%)",
        min = 50,
        max = 300,
        default = 100,
        decimals = 0,
        Callback = function(value)
            setWalkSpeedPercent(value)
        end,
    })
    PlayerGroup:Label({ name = "100% = velocidad normal. Escala Humanoid.WalkSpeed en el cliente." })
    local TraitsGroup = Tabs.Player:Section({
        side = "right",
        name = "Traits",
        icon = "lucide:sparkles",
    })

    local traitSpooferToggle = TraitsGroup:Toggle({
        name = "Trait Spoofer",
        default = false,
        Callback = function(value)
            State.traitSpoofer = value == true
            if State.traitSpoofer then
                ensureStaminaHook()
            end
        end,
    })
    local traitSpooferDropdown = TraitsGroup:Dropdown({
        name = "Spoofed Traits",
        items = TRAIT_OPTIONS,
        multi = true,
        default = {},
        Callback = function(value)
            local list = {}
            if type(value) == "table" then
                for k, v in pairs(value) do
                    if type(k) == "string" and (v == true or type(v) ~= "boolean") then
                        list[#list + 1] = k
                    elseif type(v) == "string" then
                        list[#list + 1] = v
                    end
                end
            end
            table.sort(list)
            State.spoofedTraits = list
            State.spoofedTraitsCSV = table.concat(list, ",")
        end,
    })
    TraitsGroup:Label({ name = "Lista completa de Config.Traits (" .. tostring(#TRAIT_OPTIONS) .. "). Maximo 6 en el CSV salvo que 'Sin limite de 6 slots' este activo. Snipe Exploit anade snipe extra." })
    local maxTraitTierToggle = TraitsGroup:Toggle({
        name = "Max Trait Tier (5)",
        default = false,
        Callback = function(value)
            State.maxTraitTier = value == true
            if State.maxTraitTier then
                ensureStaminaHook()
            end
        end,
    })
    TraitsGroup:Label({ name = "Tier maximo = 5. Solo afecta calculos locales del cliente." })
    local snipeExploitToggle = TraitsGroup:Toggle({
        name = "Snipe Exploit",
        default = false,
        Callback = function(value)
            State.snipeExploit = value == true
            if State.snipeExploit then
                ensureStaminaHook()
            end
        end,
    })
    local snipeForceSuperToggle = TraitsGroup:Toggle({
        name = "Snipe Force Super (payload)",
        default = false,
        Callback = function(value)
            State.snipeForceSuper = value == true
            if State.snipeForceSuper then
                ensureStaminaHook()
            end
        end,
    })
    TraitsGroup:Label({ name = "Snipe Exploit = trait snipe local sin slot. Force Super = power 1 + super en el payload de cada remate." })
    local traitTierEditorToggle = TraitsGroup:Toggle({
        name = "Trait Tier Editor",
        default = false,
        Callback = function(value)
            local enable = value == true
            if enable then
                captureTraitTierOriginal()
            end
            State.traitTierEditor = enable
            if enable then
                ensureStaminaHook()
            end
            applyTraitTierAttr()
        end,
    })
    local traitTierLevelSlider = TraitsGroup:Slider({
        name = "Trait Tier Level",
        min = 0,
        max = 5,
        default = 5,
        decimals = 0,
        Callback = function(value)
            State.traitTierLevel = math.clamp(math.floor(tonumber(value) or 5), 0, 5)
            if State.traitTierEditor then
                applyTraitTierAttr()
            end
        end,
    })
    TraitsGroup:Label({ name = "Trait Tier Editor = TraitTiers sintetico con todos los traits al nivel elegido." })
    local traitNoSlotToggle = TraitsGroup:Toggle({
        name = "Sin limite de 6 slots",
        default = false,
        Callback = function(value)
            State.traitNoSlotLimit = value == true
            if State.traitNoSlotLimit then
                ensureStaminaHook()
            end
        end,
    })
    local ownerTraitBypassToggle = TraitsGroup:Toggle({
        name = "Owner Traits Bypass (local)",
        default = false,
        Callback = function(value)
            State.ownerTraitBypass = value == true
            if State.ownerTraitBypass then
                ensureStaminaHook()
            end
            applyOwnerTraitBypass()
        end,
    })
    local abilityReadySpoofToggle = TraitsGroup:Toggle({
        name = "Local Ability Ready (spoof)",
        default = false,
        Callback = function(value)
            State.abilityReadySpoof = value == true
            if State.abilityReadySpoof then
                ensureStaminaHook()
            end
        end,
    })
    TraitsGroup:Label({ name = "Sin limite 6 = CSV con todos los traits; Owner Bypass = gate local ownerOnly; Ability Ready = atributos de carga/cooldown locales al maximo." })
    local traitPresetSlotDropdown = TraitsGroup:Dropdown({
        name = "Trait Preset Slot",
        items = { "1", "2", "3" },
        default = "1",
        Callback = function(value)
            if type(value) == "table" then
                value = value[1]
            end
            State.traitPresetSlot = tostring(value or "1")
        end,
    })

    local TRAIT_PRESET_FILE = "SpikeEvolvedHub_TraitPresets.json"

    local function readTraitPresetsFile()
        if type(readfile) ~= "function" then
            return nil
        end
        local okRead, content = pcall(readfile, TRAIT_PRESET_FILE)
        if not okRead or type(content) ~= "string" or content == "" then
            return nil
        end
        local okDecode, decoded = pcall(function()
            return HttpService:JSONDecode(content)
        end)
        if okDecode and type(decoded) == "table" then
            return decoded
        end
        return nil
    end

    local function writeTraitPresetsFile()
        if type(writefile) ~= "function" then
            return false
        end
        local okEncode, encoded = pcall(function()
            return HttpService:JSONEncode(State.traitPresets)
        end)
        if not okEncode or type(encoded) ~= "string" then
            return false
        end
        local okWrite = pcall(writefile, TRAIT_PRESET_FILE, encoded)
        return okWrite
    end

    local function traitListToMap(list)
        local map = {}
        if type(list) == "table" then
            for key, value in pairs(list) do
                local token
                if type(value) == "string" then
                    token = value
                elseif value == true and type(key) == "string" then
                    token = key
                end
                if token and TRAIT_VALID[token] then
                    map[token] = true
                end
            end
        elseif type(list) == "string" then
            for token in string.gmatch(list, "[^,]+") do
                if TRAIT_VALID[token] then
                    map[token] = true
                end
            end
        end
        return map
    end

    local function traitMapToList(map)
        local list = {}
        if type(map) == "table" then
            for key, value in pairs(map) do
                local token
                if value == true and type(key) == "string" then
                    token = key
                elseif type(value) == "string" then
                    token = value
                end
                if token and TRAIT_VALID[token] then
                    list[#list + 1] = token
                end
            end
        end
        table.sort(list)
        return list
    end

    do
        local loadedPresets = readTraitPresetsFile()
        if type(loadedPresets) == "table" then
            for slot, preset in pairs(loadedPresets) do
                if type(preset) == "table" then
                    State.traitPresets[tostring(slot)] = preset
                end
            end
        end
    end

    local function saveTraitPreset()
        local slot = tostring(State.traitPresetSlot or "1")
        local list = traitMapToList(traitListToMap(State.spoofedTraits or {}))
        State.traitPresets[slot] = {
            traits = list,
            traitSpoofer = State.traitSpoofer == true,
            snipeExploit = State.snipeExploit == true,
            snipeForceSuper = State.snipeForceSuper == true,
            maxTraitTier = State.maxTraitTier == true,
            traitTierEditor = State.traitTierEditor == true,
            traitTierLevel = math.clamp(math.floor(tonumber(State.traitTierLevel) or 5), 0, 5),
            traitNoSlotLimit = State.traitNoSlotLimit == true,
            ownerTraitBypass = State.ownerTraitBypass == true,
            abilityReadySpoof = State.abilityReadySpoof == true,
        }
        local persisted = writeTraitPresetsFile()
        notifyHub(("Preset %s guardado (%d traits)%s"):format(
            slot,
            #list,
            persisted and "" or " [solo sesion]"
        ))
    end

    local function setControlValue(control, value)
        if type(control) ~= "table" then
            return false
        end
        if type(control.SetValue) == "function" then
            return pcall(control.SetValue, control, value)
        end
        if type(control.set) == "function" then
            return pcall(control.set, value)
        end
        return false
    end

    local function applyTraitPreset(preset)
        if type(preset) ~= "table" then
            return false
        end
        local list = traitMapToList(traitListToMap(preset.traits))
        local level = math.clamp(math.floor(tonumber(preset.traitTierLevel) or 5), 0, 5)

        -- En Eze UI el dropdown multiple espera una lista; el callback sincroniza State.
        setControlValue(traitSpooferDropdown, list)
        setControlValue(traitSpooferToggle, preset.traitSpoofer == true)
        setControlValue(snipeExploitToggle, preset.snipeExploit == true)
        setControlValue(snipeForceSuperToggle, preset.snipeForceSuper == true)
        setControlValue(maxTraitTierToggle, preset.maxTraitTier == true)
        setControlValue(traitTierEditorToggle, preset.traitTierEditor == true)
        setControlValue(traitTierLevelSlider, level)
        setControlValue(traitNoSlotToggle, preset.traitNoSlotLimit == true)
        setControlValue(ownerTraitBypassToggle, preset.ownerTraitBypass == true)
        setControlValue(abilityReadySpoofToggle, preset.abilityReadySpoof == true)

        -- Los callbacks de Eze UI pueden diferirse; sincronizamos State a mano.
        State.traitTierLevel = level
        State.spoofedTraits = list
        State.spoofedTraitsCSV = table.concat(list, ",")
        State.traitNoSlotLimit = preset.traitNoSlotLimit == true
        State.ownerTraitBypass = preset.ownerTraitBypass == true
        State.abilityReadySpoof = preset.abilityReadySpoof == true
        applyOwnerTraitBypass()
        if State.traitTierEditor then
            applyTraitTierAttr()
        end
        ensureStaminaHook()
        return true
    end

    local function loadTraitPreset()
        local slot = tostring(State.traitPresetSlot or "1")
        local preset = State.traitPresets[slot]
        if type(preset) ~= "table" then
            local loadedPresets = readTraitPresetsFile()
            if type(loadedPresets) == "table" and type(loadedPresets[slot]) == "table" then
                State.traitPresets[slot] = loadedPresets[slot]
                preset = loadedPresets[slot]
            end
        end
        if not applyTraitPreset(preset) then
            notifyHub(("Preset %s vacio"):format(slot))
            return
        end
        notifyHub(("Preset %s cargado"):format(slot))
    end

    TraitsGroup:Button({
        name = "Save Trait Preset",
        Callback = function()
            saveTraitPreset()
        end,
    })
    TraitsGroup:Button({
        name = "Load Trait Preset",
        Callback = function()
            loadTraitPreset()
        end,
    })
    TraitsGroup:Label({ name = "Presets 1-3: guardan/cargan Trait Spoofer, Snipe, Max Tier, Tier Editor y nivel." })

    --// Etiquetas de estado
    local lastLabelText = {}
    local lastLabelsUpdate = 0
    local pendingStatusText = "Estado: Auto Dive desactivado"
    local pendingStaminaText = "Stamina: --"
    pendingCombatText = "Combat: --"

    local function isObject(value)
        local t = type(value)
        return t == "table" or t == "userdata"
    end

    local function setLabel(label, index, text)
        if lastLabelText[index] == text then
            return
        end
        lastLabelText[index] = text

        if not isObject(label) then
            return
        end
        if type(label.set) == "function" then
            if pcall(label.set, label, text) then
                return
            end
        end
        if type(label.SetText) == "function" then
            pcall(label.SetText, label, text)
        end
    end

    function refreshLabels(statusText, staminaText, combatText)
        if statusText ~= nil then
            pendingStatusText = statusText
        end
        if staminaText ~= nil then
            pendingStaminaText = staminaText
        end
        if combatText ~= nil then
            pendingCombatText = combatText
        end

        local now = os.clock()
        if now - lastLabelsUpdate < 0.10 then
            return
        end
        lastLabelsUpdate = now

        setLabel(autoDiveStatusLabel, "SpikeEvolvedAutoDiveStatus", pendingStatusText)
        setLabel(staminaStatusLabel, "SpikeEvolvedStaminaStatus", pendingStaminaText)
        if combatStatusLabel then
            setLabel(combatStatusLabel, "SpikeEvolvedCombatStatus", pendingCombatText)
        end
    end
end

--// Utilidades del personaje y stamina
local getCharacter, getStaminaPct, applyInfiniteStamina, getIncomingTarget, getEzeIncomingTarget
local flatDistance, predictBallPos, findReachTime, updateLandingMarker, hideMarker, markerFolder
local updateInfiniteJump, updateAutoBump, updateCurveServe, updateAutoSpike, updateAutoBlock, updatePerfectSet
local releaseBumpHold, releaseSetCharge, reachActive
local autoBumpPhase, autoSpikePhase, perfectSetCharging, perfectSetLastSource
do
    function getCharacter()
        local char = LocalPlayer.Character
        if not char or not char.Parent then
            return nil
        end
        local hum = char:FindFirstChildOfClass("Humanoid")
        local hrp = char:FindFirstChild("HumanoidRootPart")
        if not hum or hum.Health <= 0 or not hrp then
            return nil
        end
        return char, hum, hrp
    end

    function flatDistance(a, b)
        local dx = a.X - b.X
        local dz = a.Z - b.Z
        return math.sqrt(dx * dx + dz * dz)
    end

    function getStaminaPct()
        if type(InputCtl.GetStamina) ~= "function" then
            return nil
        end
        local ok, value = pcall(InputCtl.GetStamina, InputCtl)
        if not ok or type(value) ~= "number" then
            return nil
        end
        return math.clamp(math.floor(value * 100 + 0.5), 0, 100)
    end

    function applyInfiniteStamina(char)
        if type(InputCtl.SetStaminaForTest) == "function" then
            pcall(InputCtl.SetStaminaForTest, 1)
        end
        if char and char:GetAttribute("Exhausted") == true and char:GetAttribute("Diving") ~= true then
            pcall(function()
                char:SetAttribute("Exhausted", nil)
            end)
        end
    end

    --// Prediccion del balon
    local function isIncomingBall(info, myTeam)
        local ballTeam = info.team
        local touches = tonumber(info.touches) or 0
        local toPlay = info.toPlay

        local favorable
        if ballTeam == nil or ballTeam == myTeam then
            if touches == 0 then
                favorable = (toPlay == myTeam)
            else
                favorable = false
            end
        else
            favorable = true
        end

        if not favorable and toPlay ~= myTeam then
            return false
        end
        return true
    end

    -- Auto Dive solo debe reaccionar a remates del rival. Un pase/colocacion de mi
    -- equipo (o propio) tambien cae en mi lado, pero no es amenaza: no hay que
    -- hacer dive ni arrastrar al jugador al punto de caida. Tampoco cuentan saques,
    -- bloqueos ni overpasses suaves.
    local function isOpponentSpike(info, myTeam)
        if type(info) ~= "table" then
            return false
        end
        if info.hitKind ~= "spike" then
            return false
        end
        local team = info.team
        if team == nil or team == myTeam then
            return false
        end
        if (tonumber(info.touches) or 0) ~= 0 then
            return false
        end
        return true
    end

    function getIncomingTarget(needSpot)
        if not BallMath or type(BallMath.TimeToHeight) ~= "function" or type(BallMath.PosAt) ~= "function" then
            return nil, "no_math"
        end

        local match = InputCtl.Match
        if not match then
            return nil, "waiting"
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return nil, "waiting"
        end
        local origin = match.origin
        if typeof(origin) ~= "Vector3" then
            return nil, "waiting"
        end
        if InputCtl.Serving then
            return nil, "serving"
        end

        local info = InputCtl:BallInfo()
        if not info or not info.live or not info.traj then
            return nil, "no_ball"
        end
        if not isIncomingBall(info, myTeam) then
            return nil, "not_incoming"
        end

        local traj = info.traj
        local now = workspace:GetServerTimeNow()
        local baseT = tonumber(traj.T) or now
        local groundY = tonumber(info.groundY) or 0
        if groundY <= origin.Y then
            groundY = origin.Y + BALL_RADIUS
        end

        local dtGround = BallMath.TimeToHeight(traj, groundY)
        if not dtGround then
            return nil, "no_landing"
        end

        local landTime = baseT + dtGround
        local remaining = landTime - now
        if remaining < -0.05 then
            return nil, "landed"
        end

        local landPos = BallMath.PosAt(traj, math.max(now, landTime))
        if typeof(landPos) ~= "Vector3" then
            return nil, "no_landing"
        end

        -- Equipo 1 defiende X < origin.X; equipo 2 defiende X > origin.X
        local defendSign = (myTeam == 1) and -1 or 1
        if (landPos.X - origin.X) * defendSign < 0.45 then
            return nil, "other_side"
        end

        local width = tonumber(match.width) or 36
        if math.abs(landPos.Z - origin.Z) > (width * 0.5 + 5) then
            return nil, "out_of_bounds"
        end

        local spot = nil
        if needSpot and type(InputCtl._findIncomingDefendSpot) == "function" then
            local ok, result = pcall(InputCtl._findIncomingDefendSpot, InputCtl, 1.55)
            if ok and typeof(result) == "Vector3" then
                spot = result
            end
        end

        return {
            info = info,
            traj = traj,
            myTeam = myTeam,
            origin = origin,
            landPos = landPos,
            landTime = landTime,
            remaining = remaining,
            spot = spot,
            groundY = groundY,
        }
    end

    -- Auto Dive portado del Eze Hub: muestrea alturas de contacto (2.45, 1.35,
    -- 0.85 y 3.6 studs sobre el origen) para anticipar el punto exacto donde
    -- entrara el balon rival a nuestro campo.
    function getEzeIncomingTarget(match, info, origin)
        if type(match) ~= "table" or type(info) ~= "table" then
            return nil, nil
        end
        if not BallMath or type(BallMath.TimeToHeight) ~= "function" or type(BallMath.PosAt) ~= "function" then
            return nil, nil
        end
        local traj = info.traj
        if type(traj) ~= "table" or typeof(origin) ~= "Vector3" or tonumber(traj.T) == nil then
            return nil, nil
        end
        local myTeam = match.myTeam
        if myTeam ~= 1 and myTeam ~= 2 then
            return nil, nil
        end

        local side = myTeam == 1 and -1 or 1
        if info.team == myTeam or (info.team == nil and match.mode ~= "practice") then
            return nil, nil
        end
        local mates = match.teams and match.teams[myTeam]
        for _, mate in ipairs(mates and mates.members or {}) do
            if mate.char and mate.char == info.lastHitter then
                return nil, nil
            end
        end

        local now = workspace:GetServerTimeNow()
        if info.team == nil then
            local ok, pos = pcall(BallMath.PosAt, traj, now)
            if not ok or typeof(pos) ~= "Vector3" then
                return nil, nil
            end
            if (pos.X - origin.X) * side > 0 then
                return nil, nil
            end
        end

        local baseT = tonumber(traj.T) or now
        for _, h in ipairs({ 2.45, 1.35, 0.85, 3.6 }) do
            local tt = BallMath.TimeToHeight(traj, origin.Y + h)
            local left = tt and (baseT + tt - now)
            if left and left >= -0.07 then
                local ok, p = pcall(BallMath.PosAt, traj, math.max(now, now + left))
                if ok and typeof(p) == "Vector3" then
                    if (p.X - origin.X) * side >= 0.45 then
                        return p, math.max(left, 0)
                    end
                    return nil, nil
                end
            end
        end
        return nil, nil
    end

    --// Marcador de caida
    markerFolder = nil
    local markerDisc = nil
    local markerBeam = nil
    local markerBillboard = nil
    local markerLabel = nil

    local function ensureMarker()
        if markerDisc and markerDisc.Parent then
            return markerDisc, markerBeam, markerLabel
        end

        local old = workspace:FindFirstChild("SpikeEvolvedHUB_Visuals")
        if old then
            old:Destroy()
        end

        markerFolder = Instance.new("Folder")
        markerFolder.Name = "SpikeEvolvedHUB_Visuals"
        markerFolder.Parent = workspace

        markerDisc = Instance.new("Part")
        markerDisc.Name = "LandingMarkerDisc"
        markerDisc.Shape = Enum.PartType.Cylinder
        markerDisc.Size = Vector3.new(0.18, 7.5, 7.5)
        markerDisc.Material = Enum.Material.Neon
        markerDisc.Color = Color3.fromRGB(80, 255, 180)
        markerDisc.Transparency = 0.35
        markerDisc.Anchored = true
        markerDisc.CanCollide = false
        markerDisc.CanTouch = false
        markerDisc.CanQuery = false
        markerDisc.CastShadow = false
        markerDisc.Massless = true
        markerDisc.TopSurface = Enum.SurfaceType.Smooth
        markerDisc.BottomSurface = Enum.SurfaceType.Smooth
        markerDisc.Parent = markerFolder

        markerBeam = Instance.new("Part")
        markerBeam.Name = "LandingMarkerBeam"
        markerBeam.Size = Vector3.new(0.18, 9, 0.18)
        markerBeam.Material = Enum.Material.Neon
        markerBeam.Color = markerDisc.Color
        markerBeam.Transparency = 0.65
        markerBeam.Anchored = true
        markerBeam.CanCollide = false
        markerBeam.CanTouch = false
        markerBeam.CanQuery = false
        markerBeam.CastShadow = false
        markerBeam.Massless = true
        markerBeam.Parent = markerFolder

        markerBillboard = Instance.new("BillboardGui")
        markerBillboard.Name = "LandingMarkerLabel"
        markerBillboard.Size = UDim2.fromOffset(90, 26)
        markerBillboard.StudsOffset = Vector3.new(0, 5.2, 0)
        markerBillboard.AlwaysOnTop = true
        markerBillboard.LightInfluence = 0
        markerBillboard.MaxDistance = 250
        markerBillboard.Adornee = markerBeam
        markerBillboard.Parent = markerBeam

        markerLabel = Instance.new("TextLabel")
        markerLabel.Name = "Time"
        markerLabel.BackgroundTransparency = 1
        markerLabel.Size = UDim2.fromScale(1, 1)
        markerLabel.Font = Enum.Font.GothamBold
        markerLabel.TextSize = 18
        markerLabel.TextColor3 = Color3.new(1, 1, 1)
        markerLabel.TextStrokeTransparency = 0.35
        markerLabel.Text = ""
        markerLabel.Parent = markerBillboard

        return markerDisc, markerBeam, markerLabel
    end

    function hideMarker()
        if markerDisc then
            markerDisc.Transparency = 1
        end
        if markerBeam then
            markerBeam.Transparency = 1
        end
        if markerBillboard then
            markerBillboard.Enabled = false
        end
    end

    function updateLandingMarker(target)
        if not State.landingMarker or not target then
            hideMarker()
            return
        end

        local remaining = target.remaining
        if remaining < -0.05 or remaining > 5.0 then
            hideMarker()
            return
        end

        local disc, beam, label = ensureMarker()
        if not disc or not beam or not label then
            return
        end

        local floorY = target.groundY - BALL_RADIUS
        local markerPos = Vector3.new(target.landPos.X, floorY + 0.06, target.landPos.Z)

        local color
        if remaining <= 0.55 then
            color = Color3.fromRGB(255, 60, 60)
        elseif remaining <= 1.25 then
            color = Color3.fromRGB(255, 210, 60)
        else
            color = Color3.fromRGB(80, 255, 180)
        end

        disc.CFrame = CFrame.new(markerPos) * CFrame.Angles(0, 0, math.rad(90))
        disc.Color = color
        disc.Transparency = 0.28 + math.abs(math.sin(os.clock() * 6)) * 0.16

        beam.CFrame = CFrame.new(markerPos + Vector3.new(0, 4.5, 0))
        beam.Color = color
        beam.Transparency = 0.55

        markerBillboard.Enabled = true
        label.Text = string.format("%.2fs", math.max(remaining, 0))
        label.TextColor3 = color
    end

    --// Reach
    reachActive = false
    local lastReachT = 0

    function predictBallPos(info, atTime)
        if info.traj and BallMath and type(BallMath.PosAt) == "function" then
            local ok, pos = pcall(BallMath.PosAt, info.traj, atTime)
            if ok and typeof(pos) == "Vector3" then
                return pos
            end
        end
        return info.pos
    end

    tryReach = function(action, args, remote)
        if not REACH_ACTIONS[action] or reachActive then
            return false
        end

        local now = os.clock()
        if now - lastReachT < REACH_COOLDOWN then
            return false
        end

        local char, hum, hrp = getCharacter()
        if not char or not hum or not hrp then
            return false
        end
        if InputCtl.Enabled == false or InputCtl.Serving == true or not InputCtl.Match then
            return false
        end
        if char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
            return false
        end

        local info = InputCtl:BallInfo()
        if not info or not info.live then
            return false
        end

        local ballPos = info.pos
        if typeof(ballPos) ~= "Vector3" then
            ballPos = predictBallPos(info, workspace:GetServerTimeNow())
        end
        if typeof(ballPos) ~= "Vector3" then
            return false
        end

        local dist = flatDistance(hrp.Position, ballPos)
        if dist < REACH_MIN_DIST or dist > REACH_MAX_DIST then
            return false
        end

        lastReachT = now
        reachActive = true

        local savedCFrame = hrp.CFrame
        local savedVelocity = hrp.AssemblyLinearVelocity
        local savedAngular = hrp.AssemblyAngularVelocity
        local groundY = tonumber(info.groundY) or (savedCFrame.Y - 2.5)
        local floorY = groundY - BALL_RADIUS
        local baseY = math.max(ballPos.Y, floorY + 3.0)

        task.spawn(function()
            local ok, err = pcall(function()
                local function snapToBall()
                    local currentInfo = InputCtl:BallInfo()
                    local target = ballPos
                    if currentInfo and currentInfo.live then
                        target = predictBallPos(currentInfo, workspace:GetServerTimeNow() + 0.04)
                        if typeof(target) ~= "Vector3" then
                            target = currentInfo.pos or ballPos
                        end
                    end
                    if typeof(target) ~= "Vector3" then
                        target = ballPos
                    end

                    local targetY = math.max(target.Y, baseY)
                    local offset = Vector3.new(
                        savedCFrame.Position.X - target.X,
                        0,
                        savedCFrame.Position.Z - target.Z
                    )
                    if offset.Magnitude > 0.1 then
                        offset = offset.Unit * 1.2
                    else
                        offset = Vector3.zero
                    end

                    hrp.CFrame = CFrame.new(Vector3.new(target.X, targetY, target.Z) + offset)
                    hrp.AssemblyLinearVelocity = Vector3.zero
                    hrp.AssemblyAngularVelocity = Vector3.zero
                end

                snapToBall()
                task.wait(0.04)
                snapToBall()

                local payload = args[3]
                if type(payload) == "table" then
                    payload.clickT = workspace:GetServerTimeNow()
                end

                reachFiring = true
                local fireOk, fireErr = pcall(function()
                    remote:FireServer(table.unpack(args, 1, args.n))
                end)
                reachFiring = false
                if not fireOk then
                    error(fireErr)
                end

                task.wait(0.11)
            end)

            if not ok then
                reachFiring = false
                warn("[Spike evolved HUB] Reach: " .. tostring(err))
            end

            if hrp and hrp.Parent then
                pcall(function()
                    hrp.CFrame = savedCFrame
                    hrp.AssemblyLinearVelocity = savedVelocity
                    hrp.AssemblyAngularVelocity = savedAngular
                end)
            end
            reachActive = false
        end)

        return true
    end

    --// Hitbox Expander: si el golpe esta fuera del reach normal pero dentro del
    -- expandido, acerca el personaje un instante al balon para que el server valide.
    local hitboxBridgeBusy = false
    local lastHitboxBridgeT = 0
    local HITBOX_BRIDGE_COOLDOWN = 0.5

    tryHitboxBridge = function(action, args, remote)
        if action ~= "spike" and action ~= "bump" then
            return false
        end
        if hitboxBridgeBusy or reachActive or reachFiring then
            return false
        end
        local now = os.clock()
        if now - lastHitboxBridgeT < HITBOX_BRIDGE_COOLDOWN then
            return false
        end

        local char, hum, hrp = getCharacter()
        if not char or not hum or not hrp then
            return false
        end
        if InputCtl.Enabled == false or InputCtl.Serving == true or not InputCtl.Match then
            return false
        end
        if char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
            return false
        end

        local info = InputCtl:BallInfo()
        if not info or not info.live or type(info.traj) ~= "table" then
            return false
        end
        local ballPos = predictBallPos(info, workspace:GetServerTimeNow())
        if typeof(ballPos) ~= "Vector3" then
            return false
        end

        local hrpPos = hrp.Position
        local distH = flatDistance(hrpPos, ballPos)
        local isSpike = (action == "spike")
        local vanillaH = isSpike and (tonumber(hitboxBase.SpikeReachH) or 5.42)
            or (tonumber(hitboxBase.ReachH) or 5.95)
        local scale = math.clamp(tonumber(State.hitboxScale) or 150, 100, 300) / 100
        local expandedH = vanillaH * scale

        if distH <= vanillaH + 0.45 then
            return false
        end
        if distH > expandedH + 1.2 then
            return false
        end

        local dy = ballPos.Y - hrpPos.Y
        local vanillaLow = isSpike and (tonumber(hitboxBase.SpikeLow) or -0.65)
            or (tonumber(hitboxBase.ReachLow) or -3.5)
        local vanillaHigh = isSpike and (tonumber(hitboxBase.SpikeHigh) or 5.05)
            or (tonumber(hitboxBase.ReachHigh) or 3.2)
        if dy < vanillaLow - 1.5 or dy > vanillaHigh + 1.5 then
            return false
        end

        lastHitboxBridgeT = now
        hitboxBridgeBusy = true

        local savedCFrame = hrp.CFrame
        local savedVelocity = hrp.AssemblyLinearVelocity
        local savedAngular = hrp.AssemblyAngularVelocity
        local groundY = tonumber(info.groundY) or (savedCFrame.Y - 2.5)
        local floorY = groundY - BALL_RADIUS
        local snapDist = math.max(vanillaH * 0.5, 2.2)

        task.spawn(function()
            local ok, err = pcall(function()
                local function snapTowardBall()
                    local currentInfo = InputCtl:BallInfo()
                    local target = ballPos
                    if currentInfo and currentInfo.live then
                        local predicted = predictBallPos(currentInfo, workspace:GetServerTimeNow() + 0.04)
                        if typeof(predicted) == "Vector3" then
                            target = predicted
                        end
                    end

                    local offset = Vector3.new(
                        savedCFrame.Position.X - target.X,
                        0,
                        savedCFrame.Position.Z - target.Z
                    )
                    if offset.Magnitude > 0.1 then
                        offset = offset.Unit * snapDist
                    else
                        offset = Vector3.new(snapDist, 0, 0)
                    end

                    local currentDy = target.Y - savedCFrame.Position.Y
                    local desiredDy = math.clamp(currentDy, vanillaLow + 0.35, vanillaHigh - 0.35)
                    local targetY = math.max(target.Y - desiredDy, floorY + 0.6)
                    hrp.CFrame = CFrame.new(Vector3.new(target.X, targetY, target.Z) + offset)
                    hrp.AssemblyLinearVelocity = Vector3.zero
                    hrp.AssemblyAngularVelocity = Vector3.zero
                end

                snapTowardBall()
                task.wait(0.04)
                snapTowardBall()

                local payload = args[3]
                if type(payload) == "table" then
                    payload.clickT = workspace:GetServerTimeNow()
                end

                reachFiring = true
                local fireOk, fireErr = pcall(function()
                    remote:FireServer(table.unpack(args, 1, args.n))
                end)
                reachFiring = false
                if not fireOk then
                    error(fireErr)
                end

                task.wait(0.11)
            end)

            if not ok then
                reachFiring = false
                warn("[Spike evolved HUB] Hitbox Expander: " .. tostring(err))
            end

            if hrp and hrp.Parent then
                pcall(function()
                    hrp.CFrame = savedCFrame
                    hrp.AssemblyLinearVelocity = savedVelocity
                    hrp.AssemblyAngularVelocity = savedAngular
                end)
            end
            hitboxBridgeBusy = false
        end)

        return true
    end

    --// Curve Serve (requiere trait Curve)
    local serveBusy = false
    local lastTossAt = 0
    local lastServeSwingAt = 0

    applyCurveServe = function(action, args)
        if action ~= "bump" then
            return false
        end
        if InputCtl.Serving ~= true or InputCtl.Tossed ~= true then
            return false
        end
        local payload = args[3]
        if typeof(args[2]) ~= "Vector3" or type(payload) ~= "table" then
            return false
        end
        if not Config or type(Config.ComputeTraitModifiers) ~= "function" then
            return false
        end
        local char = LocalPlayer.Character
        if not char then
            return false
        end
        local okMods, mods = pcall(Config.ComputeTraitModifiers, char)
        if not okMods or type(mods) ~= "table" or mods.hasCurve ~= true then
            return false
        end

        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return false
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return false
        end
        local side = (myTeam == 1) and 1 or -1
        local origin = match.origin
        local depth = tonumber(match.depth) or 33.5
        local halfWidth = (tonumber(match.width) or 37.5) * 0.5

        local zSign
        local corner = State.curveServeCorner
        if corner == "Left" then
            zSign = -side
        elseif corner == "Right" then
            zSign = side
        else
            zSign = (math.random() < 0.5) and side or -side
        end

        local targetDepth = math.max(depth - 1.3, 8)
        local targetHalf = math.max(halfWidth - 1.15, 4)
        local target = Vector3.new(origin.X + side * targetDepth, origin.Y, origin.Z + zSign * targetHalf)
        local curveFrom = Vector3.new(
            origin.X + side * math.max(targetDepth - 12, 2),
            origin.Y,
            target.Z + zSign * 12
        )

        args[2] = target
        payload.curveFrom = curveFrom
        return true
    end

    function updateCurveServe(char, hum, hrp, now)
        local wantCurveServe = State.curveServe == true
        local wantAutoServe = State.autoServe == true
        if (not wantCurveServe and not wantAutoServe) or not char or not hrp then
            return
        end
        if InputCtl.Enabled == false or InputCtl.Serving ~= true then
            return
        end
        if InputCtl.CursorUnlocked == true or UserInputService:GetFocusedTextBox() ~= nil then
            return
        end
        if serveBusy then
            return
        end
        if not Config or type(Config.ComputeTraitModifiers) ~= "function" then
            return
        end
        local okMods, mods = pcall(Config.ComputeTraitModifiers, char)
        if not okMods or type(mods) ~= "table" then
            return
        end
        -- Curve Serve aislado exige el trait; Auto Serve funciona sin trait y la
        -- curva solo se aplica si el hook detecta hasCurve.
        if wantCurveServe and not wantAutoServe and mods.hasCurve ~= true then
            return
        end
        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return
        end

        if not InputCtl.Tossed then
            if now - lastTossAt < 0.6 then
                return
            end
            lastTossAt = now
            serveBusy = true
            task.spawn(function()
                pcall(function()
                    pcall(InputCtl.PrimaryDown)
                    task.wait(0.26)
                    pcall(InputCtl.PrimaryUp)
                end)
                task.wait(0.08)
                serveBusy = false
            end)
            return
        end

        local mode = (type(InputCtl.GetMode) == "function" and InputCtl.GetMode()) or ""
        if mode ~= "serveToss" and mode ~= "serveAir" then
            return
        end

        local okInfo, info = pcall(InputCtl.BallInfo)
        if not okInfo or type(info) ~= "table" then
            return
        end
        local traj = info.traj or InputCtl._lastTossTraj
        if not traj or not BallMath or type(BallMath.PosAt) ~= "function" then
            return
        end

        local nowServer = workspace:GetServerTimeNow()
        local rootPos = hrp.Position
        local shouldSwing = false

        if mode == "serveToss" then
            if type(Config.GetServeReachBounds) ~= "function" then
                return
            end
            local okBounds, reach, low, high, ideal = pcall(
                Config.GetServeReachBounds,
                mods,
                match.mode,
                InputCtl.DeviceMode == "touch",
                InputCtl.DeviceMode == "gamepad"
            )
            if not okBounds or type(reach) ~= "number" or type(ideal) ~= "number" then
                return
            end
            local rel = BallMath.PosAt(traj, nowServer) - rootPos
            local nxt = BallMath.PosAt(traj, nowServer + 1 / 30) - rootPos
            local flat = Vector3.new(rel.X, 0, rel.Z).Magnitude
            local off = math.abs(rel.Y - ideal)
            local nextOff = math.abs(nxt.Y - ideal)
            local inHeight = rel.Y >= low - 0.4 and rel.Y <= high + 0.8
            if inHeight and flat <= reach * 0.88 and off <= 1.15 and (nextOff >= off or nextOff > 1.15) then
                shouldSwing = true
            end
        else
            local H = (Config and Config.Hit) or {}
            local jumpReach = tonumber(H.JumpServeReachH) or 5.85
            local jumpLow = tonumber(H.JumpServeLow) or -0.65
            local jumpHigh = tonumber(H.JumpServeHigh) or 5.25
            local function inReach(t)
                local r = BallMath.PosAt(traj, t) - rootPos
                return Vector3.new(r.X, 0, r.Z).Magnitude <= jumpReach and r.Y >= jumpLow and r.Y <= jumpHigh
            end
            local close = tonumber(info.reticleCloseness) or 0
            local ready = info.reticleIdeal == true or close >= 0.7
            if inReach(nowServer) and (ready or not inReach(nowServer + 1 / 20)) then
                shouldSwing = true
            end
        end

        if shouldSwing and now - lastServeSwingAt >= 0.25 then
            lastServeSwingAt = now
            serveBusy = true
            task.spawn(function()
                pcall(function()
                    pcall(InputCtl.PrimaryDown)
                    task.wait()
                    pcall(InputCtl.PrimaryUp)
                end)
                task.wait(0.25)
                serveBusy = false
            end)
        end
    end

    --// Curve Spike (requiere trait Curve)
    applyCurveSpike = function(action, args)
        if action ~= "spike" then
            return false
        end
        if InputCtl.Serving == true then
            return false
        end
        local payload = args[3]
        if typeof(args[2]) ~= "Vector3" or type(payload) ~= "table" then
            return false
        end
        if (tonumber(payload.power) or 0) <= 0.01 then
            return false
        end
        if not Config or type(Config.ComputeTraitModifiers) ~= "function" then
            return false
        end
        local char = LocalPlayer.Character
        if not char then
            return false
        end
        local okMods, mods = pcall(Config.ComputeTraitModifiers, char)
        if not okMods or type(mods) ~= "table" or mods.hasCurve ~= true then
            return false
        end

        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return false
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return false
        end
        local side = (myTeam == 1) and 1 or -1
        local origin = match.origin
        local depth = tonumber(match.depth) or 33.5
        local halfWidth = (tonumber(match.width) or 37.5) * 0.5

        local zSign
        local corner = State.curveSpikeCorner
        if corner == "Left" then
            zSign = -side
        elseif corner == "Right" then
            zSign = side
        else
            zSign = (math.random() < 0.5) and side or -side
        end

        local targetDepth = math.max(depth - 1.3, 8)
        local targetHalf = math.max(halfWidth - 1.15, 4)
        local target = Vector3.new(origin.X + side * targetDepth, origin.Y, origin.Z + zSign * targetHalf)
        local curveFrom = Vector3.new(
            origin.X + side * math.max(targetDepth - 12, 2),
            origin.Y,
            target.Z + zSign * 12
        )

        args[2] = target
        payload.curveFrom = curveFrom
        return true
    end

    --// Auto Spike Timing
    autoSpikePhase = "idle"
    local autoSpikeReleaseAt = 0
    local autoSpikeLastEnd = 0

    local function pressSpikeInput()
        if type(InputCtl.SpikeTouchDown) == "function" then
            pcall(InputCtl.SpikeTouchDown)
        elseif type(InputCtl.PrimaryDown) == "function" then
            pcall(InputCtl.PrimaryDown)
        end
    end

    local function releaseSpikeInput()
        if type(InputCtl.SpikeTouchUp) == "function" then
            pcall(InputCtl.SpikeTouchUp)
        elseif type(InputCtl.PrimaryUp) == "function" then
            pcall(InputCtl.PrimaryUp)
        end
    end

    local function getSpikeWindowTime(info, mods, hrp)
        if not BallMath or type(BallMath.PosAt) ~= "function" then
            return nil
        end
        if not Config or type(Config.GetSpikeReachBounds) ~= "function" then
            return nil
        end
        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return nil
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return nil
        end
        local traj = info.traj
        if not traj then
            return nil
        end
        local hasQ = traj.Q ~= nil
        local device = InputCtl.DeviceMode
        local magnetScale = 0
        if info.magnetSet == true and (info.team == nil or info.team == myTeam) then
            magnetScale = tonumber(info.magnetScale) or 1
        end
        local ok, reach, low, high = pcall(
            Config.GetSpikeReachBounds,
            mods, match.mode, hasQ, false,
            hrp.Position.Y - match.origin.Y,
            device == "touch", device == "gamepad",
            0, magnetScale, 0
        )
        if not ok or type(reach) ~= "number" or type(low) ~= "number" or type(high) ~= "number" then
            return nil
        end
        local sideSign = (myTeam == 2) and 1 or -1
        local originX = match.origin.X
        local maxDy = math.min(high - 0.35, 5.4) - 0.05
        if maxDy <= 0.2 then
            maxDy = math.max(high - 0.1, 0.5)
        end
        local now = workspace:GetServerTimeNow()
        local step = 0.04
        local t = now
        for _ = 1, 30 do
            local pos = BallMath.PosAt(traj, t)
            if typeof(pos) == "Vector3" then
                local dx = pos.X - originX
                local rel = pos - hrp.Position
                local flat = Vector3.new(rel.X, 0, rel.Z).Magnitude
                local dy = rel.Y
                if dx * sideSign >= 0.3 and flat <= reach * 0.88 and dy >= 0.15 and dy <= maxDy then
                    return t - now, reach, low, high
                end
            end
            t = t + step
        end
        return nil, reach, low, high
    end

    function updateAutoSpike(char, hum, hrp, now)
        if autoSpikePhase == "pressing" then
            if now >= autoSpikeReleaseAt or not State.autoSpike then
                autoSpikePhase = "idle"
                autoSpikeLastEnd = now
                releaseSpikeInput()
            end
            return
        end
        if not State.autoSpike then
            return
        end
        if not char or not hum or not hrp then
            return
        end
        if now - autoSpikeLastEnd < 0.12 then
            return
        end
        if InputCtl.Enabled == false or InputCtl.Serving == true then
            return
        end
        if InputCtl.CursorUnlocked == true or UserInputService:GetFocusedTextBox() ~= nil then
            return
        end
        if reachActive or not InputCtl.Match then
            return
        end
        if char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
            return
        end
        if InputCtl._mobileSpikeAimHoldT ~= nil or InputCtl._mobileAutoSwingPending == true then
            return
        end
        if State.autoBlock then
            local liveMode = (type(InputCtl.GetMode) == "function" and InputCtl.GetMode()) or ""
            if liveMode == "block" then
                return
            end
        end

        local okInfo, info = pcall(InputCtl.BallInfo)
        if not okInfo or type(info) ~= "table" or info.live ~= true or not info.traj then
            return
        end
        local match = InputCtl.Match
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return
        end
        if info.toPlay ~= nil and info.toPlay ~= myTeam then
            return
        end
        if (tonumber(info.touches) or 0) >= 3 then
            return
        end
        if not Config or type(Config.ComputeTraitModifiers) ~= "function" then
            return
        end
        local okMods, mods = pcall(Config.ComputeTraitModifiers, char)
        if not okMods or type(mods) ~= "table" then
            return
        end
        if type(InputCtl._getSpikeSwingAvailability) == "function" then
            local okAvail, available = pcall(InputCtl._getSpikeSwingAvailability, now, mods)
            if okAvail and available ~= true then
                return
            end
        end

        local tHit = getSpikeWindowTime(info, mods, hrp)
        if not tHit then
            return
        end
        local hasCharge = mods.hasSpikeControl == true or mods.hasAngelicGrace == true
        local lead = hasCharge and 0.85 or 0.10
        if tHit > lead then
            return
        end

        local mode = (type(InputCtl.GetMode) == "function" and InputCtl.GetMode()) or ""
        local airSpike = mode == "air" or mode == "block" or mode == "serveAir"
        local hold
        if hasCharge then
            hold = tHit + 0.02
        elseif airSpike then
            hold = tHit + 0.08
        else
            hold = 0.06
        end
        hold = math.clamp(hold, 0.04, 1.2)

        autoSpikePhase = "pressing"
        autoSpikeReleaseAt = now + hold
        pressSpikeInput()
    end

    --// Auto Bump / Auto Set / Auto Block / Infinite Jump
    -- Devuelve el primer dt (>= 0) en el que la trayectoria entra en el volumen de
    -- reach dado. defendSign/originX opcionales restringen a nuestro lado de la red.
    function findReachTime(traj, originPos, reachH, low, high, defendSign, originX)
        if type(traj) ~= "table" or not BallMath or type(BallMath.PosAt) ~= "function" then
            return nil, nil
        end
        local now = workspace:GetServerTimeNow()
        local step = 0.03
        for i = 0, 40 do
            local dt = i * step
            local ok, pos = pcall(BallMath.PosAt, traj, now + dt)
            if not ok or typeof(pos) ~= "Vector3" then
                return nil, nil
            end
            local rel = pos - originPos
            local flat = Vector3.new(rel.X, 0, rel.Z).Magnitude
            if flat <= reachH and rel.Y >= low and rel.Y <= high then
                local sideOk = true
                if defendSign and originX then
                    sideOk = (pos.X - originX) * defendSign >= -0.35
                end
                if sideOk then
                    return dt, pos
                end
            end
        end
        return nil, nil
    end

    autoBumpPhase = "idle"
    local autoBumpReleaseAt = 0
    local autoBumpLastEnd = 0

    function releaseBumpHold()
        if type(InputCtl.PrimaryUp) == "function" then
            pcall(InputCtl.PrimaryUp)
        end
    end

    function updateAutoBump(char, hum, hrp, now)
        if autoBumpPhase == "pressing" then
            if now >= autoBumpReleaseAt or not State.autoBump then
                autoBumpPhase = "idle"
                autoBumpLastEnd = now
                releaseBumpHold()
            end
            return
        end
        if not State.autoBump then
            return
        end
        if not char or not hum or not hrp then
            return
        end
        if now - autoBumpLastEnd < 0.16 then
            return
        end
        if InputCtl.Enabled == false or InputCtl.Serving == true then
            return
        end
        if InputCtl.CursorUnlocked == true or UserInputService:GetFocusedTextBox() ~= nil then
            return
        end
        if reachActive then
            return
        end
        if char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
            return
        end
        if InputCtl._bumpHoldT ~= nil or InputCtl._mobileSpikeAimHoldT ~= nil then
            return
        end
        local mode = (type(InputCtl.GetMode) == "function" and InputCtl.GetMode()) or ""
        if mode ~= "ground" then
            return
        end
        if not Config or type(Config.ComputeTraitModifiers) ~= "function" then
            return
        end
        local okInfo, info = pcall(InputCtl.BallInfo)
        if not okInfo or type(info) ~= "table" or info.live ~= true or type(info.traj) ~= "table" then
            return
        end
        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return
        end
        if info.toPlay ~= myTeam then
            return
        end
        local touches = tonumber(info.touches) or 0
        if info.team == myTeam and touches >= 2 then
            return
        end
        if State.perfectSet and info.team == myTeam and touches == 1 then
            return
        end
        if State.autoDiveBusy then
            return
        end
        if State.autoDive and getEzeIncomingTarget(match, info, match.origin) then
            return
        end
        local okMods, mods = pcall(Config.ComputeTraitModifiers, char)
        if not okMods or type(mods) ~= "table" then
            return
        end
        local H = (Config and Config.Hit) or {}
        local reachMult = tonumber(mods.reachMult) or 1
        local reachH = (tonumber(H.ReachH) or 5.95) * reachMult * 0.9
        local low = (tonumber(H.ReachLow) or -3.5) + 0.3
        local high = (tonumber(H.ReachHigh) or 3.2) - 0.1
        if high <= low then
            return
        end
        local defendSign = (myTeam == 1) and -1 or 1
        local dt = findReachTime(info.traj, hrp.Position, reachH, low, high, defendSign, match.origin.X)
        if not dt then
            return
        end
        if dt > 0.11 then
            return
        end
        if type(InputCtl.PrimaryDown) ~= "function" then
            return
        end
        autoBumpLastEnd = now
        pcall(InputCtl.PrimaryDown)
        if InputCtl._bumpHoldT ~= nil then
            autoBumpPhase = "pressing"
            autoBumpReleaseAt = now + math.clamp(dt + 0.09, 0.07, 0.22)
        end
    end

    perfectSetCharging = false
    local perfectSetStart = 0
    local perfectSetLastEnd = 0
    local perfectSetLastTarget = nil
    perfectSetLastSource = nil
    local perfectSetPingFirstSeen = {}

    function releaseSetCharge()
        if type(InputCtl.SetUp) == "function" then
            pcall(InputCtl.SetUp)
        end
    end

    local function perfectSetPlacementIsQuick()
        local placement = string.lower(tostring(State.perfectSetPlacement or "Alta"))
        return string.find(placement, "rap", 1, true) ~= nil
    end

    local function finishPerfectSet(now)
        local wasCharging = perfectSetCharging
        perfectSetCharging = false
        perfectSetLastEnd = now
        if wasCharging then
            -- SetUp envia setEnd; el hook debe seguir activo durante este FireServer.
            releaseSetCharge()
        end
        perfectSetAutoActive = false
    end

    local function readPingMarker(model)
        if not model or not model:IsA("Model") or model.Name ~= "VBSetPing" then
            return nil
        end
        local pad = model:FindFirstChild("PingPad")
        if not pad or not pad:IsA("BasePart") then
            return nil
        end
        local ownPing = false
        local beam = model:FindFirstChild("PingBeam")
        if beam and beam:IsA("BasePart") then
            local color = beam.Color
            ownPing = color.R > 0.8 and color.B < 0.55
        end
        return pad.Position, ownPing
    end

    local function scanSetPingMarkers(now)
        local active = {}
        local function mark(model)
            if model and model:IsA("Model") and model.Name == "VBSetPing" then
                active[model] = true
                if perfectSetPingFirstSeen[model] == nil then
                    perfectSetPingFirstSeen[model] = now
                end
            end
        end
        for _, child in ipairs(workspace:GetChildren()) do
            if child.Name == "VBSetPing" then
                mark(child)
            end
        end
        local fx = workspace:FindFirstChild("VBFX")
        if fx then
            for _, child in ipairs(fx:GetChildren()) do
                if child.Name == "VBSetPing" then
                    mark(child)
                end
            end
        end
        for model in pairs(perfectSetPingFirstSeen) do
            if not active[model] or not model.Parent then
                perfectSetPingFirstSeen[model] = nil
            end
        end
    end

    local function pickPingTarget(match, myTeam, now)
        scanSetPingMarkers(now)
        local ownSign = myTeam == 1 and -1 or 1
        local origin = match.origin
        local bestPos = nil
        local bestScore = -math.huge
        for model, firstSeen in pairs(perfectSetPingFirstSeen) do
            local pos, ownPing = readPingMarker(model)
            if pos and (pos.X - origin.X) * ownSign >= 0.25 then
                -- Prioriza el marker mas reciente; el ping propio (dorado) gana empates.
                local score = firstSeen + (ownPing and 0.0001 or 0)
                if score > bestScore then
                    bestPos = pos
                    bestScore = score
                end
            end
        end
        return bestPos
    end

    local function collectTeamChars(match, myTeam)
        local list = {}
        local seen = {}
        local selfChar = LocalPlayer.Character
        local function add(char)
            if not char or char == selfChar or seen[char] or not char:IsA("Model") then
                return
            end
            seen[char] = true
            list[#list + 1] = char
        end
        local teams = match and match.teams
        local team = type(teams) == "table" and teams[myTeam] or nil
        if type(team) == "table" and type(team.members) == "table" then
            for _, member in ipairs(team.members) do
                if type(member) == "table" then
                    add(member.char)
                end
            end
        end
        local chars = workspace:FindFirstChild("VBCharacters")
        if chars then
            for _, child in ipairs(chars:GetChildren()) do
                if child:IsA("Model") and child:GetAttribute("Team") == myTeam then
                    add(child)
                end
            end
        end
        if #list == 0 then
            for _, player in ipairs(Players:GetPlayers()) do
                local char = player.Character
                if char and char:GetAttribute("Team") == myTeam then
                    add(char)
                end
            end
        end
        return list
    end

    local function pickAttackMateTarget(char, hrp, match, myTeam)
        local origin = match.origin
        local ownSign = myTeam == 1 and -1 or 1
        local bestPos = nil
        local bestScore = -math.huge
        for _, mate in ipairs(collectTeamChars(match, myTeam)) do
            local mhrp = mate:FindFirstChild("HumanoidRootPart")
            local mhum = mate:FindFirstChildOfClass("Humanoid")
            if mhrp and mhrp:IsA("BasePart") and mhum and mhum.Health > 0
                and mate:GetAttribute("Diving") ~= true
                and mate:GetAttribute("Ragdolled") ~= true
                and mate:GetAttribute("Obliterated") ~= true then
                local pos = mhrp.Position
                local ownOffset = (pos.X - origin.X) * ownSign
                local flat = Vector3.new(pos.X - hrp.Position.X, 0, pos.Z - hrp.Position.Z).Magnitude
                if ownOffset >= -2.5 and flat <= 60 then
                    local airborne = mhum.FloorMaterial == Enum.Material.Air
                    local jumpCharge = tonumber(mate:GetAttribute("JumpCharge")) or 0
                    local nearNet = math.clamp((14 - math.max(ownOffset, 0)) / 14, 0, 1)
                    local score = nearNet * 4 + (1 - math.clamp(flat / 40, 0, 1)) * 2
                    if airborne then
                        score = score + 6
                    end
                    if jumpCharge > 0.08 then
                        score = score + 8
                    end
                    if score > bestScore then
                        bestPos = Vector3.new(pos.X, origin.Y, pos.Z)
                        bestScore = score
                    end
                end
            end
        end
        return bestPos
    end

    local function defaultPerfectSetTarget(hrp, match, myTeam)
        local origin = match.origin
        local ownSign = myTeam == 1 and -1 or 1
        local towardNet = Vector3.new(-ownSign, 0, 0)
        local pos = hrp.Position + towardNet * 6.0
        local halfW = math.max(6, (tonumber(match.width) or 28) * 0.5 - 1.2)
        local z = math.clamp(pos.Z - origin.Z, -halfW, halfW)
        local x = pos.X
        local ownOffset = (x - origin.X) * ownSign
        if ownOffset < 1.5 then
            x = origin.X + ownSign * 1.5
        end
        return Vector3.new(x, origin.Y, origin.Z + z)
    end

    local function clampPerfectSetTarget(target, hrp, match, myTeam)
        local origin = match.origin
        local ownSign = myTeam == 1 and -1 or 1
        local H = (Config and Config.Hit) or {}
        -- Mismos limites que la rama normal de v_u_4758 (sin dump/backset/zeroSet).
        local depth = tonumber(match.depth) or 32
        local width = tonumber(match.width) or 36
        local maxDist = math.max(6, (tonumber(H.SetMaxDist) or 24) - 0.5)
        local maxFwd = math.max(2.65, depth - 1.15)
        local dx = target.X - hrp.Position.X
        local dz = target.Z - hrp.Position.Z
        local flat = Vector3.new(dx, 0, dz)
        if flat.Magnitude > maxDist then
            flat = flat.Unit * maxDist
        end
        local fwd = (hrp.Position.X + flat.X - origin.X) * ownSign
        fwd = math.clamp(fwd, 2.65, maxFwd)
        local halfW = math.max(1.05, width * 0.5 - 1.05)
        local z = math.clamp(hrp.Position.Z + flat.Z - origin.Z, -halfW, halfW)
        return Vector3.new(origin.X + ownSign * fwd, origin.Y, origin.Z + z)
    end

    local function resolvePerfectSetAim(char, hrp)
        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return nil
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return nil
        end
        local pingPos = pickPingTarget(match, myTeam, os.clock())
        local matePos = pickAttackMateTarget(char, hrp, match, myTeam)
        local rawTarget
        local source
        if pingPos then
            rawTarget, source = pingPos, "ping"
        elseif matePos then
            rawTarget, source = matePos, "jugador"
        else
            rawTarget, source = defaultPerfectSetTarget(hrp, match, myTeam), "red"
        end
        local aim = clampPerfectSetTarget(rawTarget, hrp, match, myTeam)
        perfectSetLastTarget = aim
        perfectSetLastSource = source
        return aim
    end

    local function buildPerfectSetLook(hrp, target, quick)
        local dx = target.X - hrp.Position.X
        local dz = target.Z - hrp.Position.Z
        local flat = Vector3.new(dx, 0, dz)
        local match = InputCtl.Match
        local myTeam = match and (match.myTeam or InputCtl.Team) or 1
        local ownSign = myTeam == 1 and -1 or 1
        local dir = flat.Magnitude > 0.05 and flat.Unit or Vector3.new(-ownSign, 0, 0)
        -- Formula del preview de trayectoria (SolveDirectionalSet): Y = 0.68 - clamp(charge/0.5)*0.22.
        -- Alta suelta con charge ~0 (tap) => Y ~0.68; Rapida suelta con charge >= 0.5 => Y = 0.46.
        local y = quick and 0.46 or 0.68
        local horizontal = math.sqrt(math.max(0, 1 - y * y))
        local look = Vector3.new(dir.X * horizontal, y, dir.Z * horizontal)
        local highArc = math.clamp((y - 0.06) / 0.38, 0, 1)
        return look, highArc
    end

    applyPerfectSetAim = function(action, target, payload)
        if not perfectSetAutoActive or not State.perfectSet then
            return nil
        end
        if action ~= "setStart" and action ~= "setAim" and action ~= "setEnd" then
            return nil
        end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not char or not hrp then
            return nil
        end
        local aim = resolvePerfectSetAim(char, hrp)
        if not aim then
            return nil
        end
        if type(payload) ~= "table" then
            payload = {}
        end
        local look, highArc = buildPerfectSetLook(hrp, aim, perfectSetPlacementIsQuick())
        payload.look = look
        payload.highArc = highArc
        -- setStart/setAim/setEnd comparten target; el hook reemplaza args[2] por aim.
        return aim, payload
    end

    --// Aim Assist: apunta automaticamente los remates, saques y sets hacia la
    -- esquina/centro de la cancha rival o hacia ping/companero en los sets.
    local function resolveAimAssistTarget(hrp, allowPingMate)
        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return nil
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return nil
        end
        local mode = State.aimAssistMode or "Esquina"
        if allowPingMate and mode == "Ping/Companero" then
            local pingPos = pickPingTarget(match, myTeam, os.clock())
            local matePos = pickAttackMateTarget(LocalPlayer.Character, hrp, match, myTeam)
            local raw = pingPos or matePos or defaultPerfectSetTarget(hrp, match, myTeam)
            return clampPerfectSetTarget(raw, hrp, match, myTeam)
        end

        local side = myTeam == 1 and 1 or -1
        local origin = match.origin
        local depth = tonumber(match.depth) or 33.5
        local halfWidth = (tonumber(match.width) or 37.5) * 0.5
        local targetDepth = math.max(depth - 1.3, 8)
        if mode == "Centro" then
            return Vector3.new(origin.X + side * targetDepth, origin.Y, origin.Z)
        end
        local targetHalf = math.max(halfWidth - 1.15, 4)
        local zSign = pickFillCornerSign(side, State.aimAssistCorner or "Random")
        return Vector3.new(origin.X + side * targetDepth, origin.Y, origin.Z + zSign * targetHalf)
    end

    applyAimAssist = function(action, args)
        if not State.aimAssist then
            return false
        end
        local isSetAction = action == "setStart" or action == "setAim" or action == "setEnd"
        local isSpikeAction = action == "spike" or action == "spikeAim" or action == "curveAim" or action == "dumpAim"
        local isServeSwing = (action == "bump" or action == "bumpAim") and InputCtl.Serving == true
        if not (isSetAction or isSpikeAction or isServeSwing) then
            return false
        end
        if InputCtl.Enabled == false then
            return false
        end
        -- El saque (bump mientras Serving) se maneja como saque, no como remate.
        if isSpikeAction and InputCtl.Serving == true then
            return false
        end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then
            return false
        end
        local target = resolveAimAssistTarget(hrp, isSetAction)
        if typeof(target) ~= "Vector3" then
            return false
        end
        args[2] = target
        local payload = args[3]
        if isSetAction and type(payload) == "table" then
            local look, highArc = buildPerfectSetLook(hrp, target, perfectSetPlacementIsQuick())
            payload.look = look
            payload.highArc = highArc
        elseif action == "dumpAim" and type(payload) == "table" then
            -- dumpAim envia target y ademas payload.look (desde la camara): sincronizarlos.
            local cam = workspace.CurrentCamera
            local from = (cam and cam.CFrame.Position) or hrp.Position
            local dir = target - from
            if dir.Magnitude > 0.05 then
                payload.look = dir.Unit
            end
        end
        return true
    end

    function updatePerfectSet(char, hum, hrp, now)
        if not State.perfectSet then
            if perfectSetCharging or perfectSetAutoActive then
                finishPerfectSet(now)
            end
            return
        end
        if not char or not hum or not hrp then
            if perfectSetCharging or perfectSetAutoActive then
                finishPerfectSet(now)
            end
            return
        end
        if InputCtl.Enabled == false or InputCtl.Serving == true then
            if perfectSetCharging or perfectSetAutoActive then
                finishPerfectSet(now)
            end
            return
        end
        if InputCtl.CursorUnlocked == true or UserInputService:GetFocusedTextBox() ~= nil then
            return
        end
        if reachActive or char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
            return
        end
        local okInfo, info = pcall(InputCtl.BallInfo)
        local match = InputCtl.Match
        local myTeam = match and (match.myTeam or InputCtl.Team)
        local validTeam = myTeam == 1 or myTeam == 2
        local validBall = okInfo and type(info) == "table" and info.live == true and type(info.traj) == "table"
        local isSetBall = validBall and validTeam and match ~= nil and typeof(match.origin) == "Vector3"
            and info.toPlay == myTeam and info.team == myTeam and (tonumber(info.touches) or 0) == 1
        local grounded = hum.FloorMaterial ~= Enum.Material.Air
        if not isSetBall or not grounded then
            if perfectSetCharging or perfectSetAutoActive then
                finishPerfectSet(now)
            end
            return
        end
        if not Config or type(Config.ComputeTraitModifiers) ~= "function" then
            return
        end
        local okMods, mods = pcall(Config.ComputeTraitModifiers, char)
        if not okMods or type(mods) ~= "table" then
            return
        end
        local H = (Config and Config.Hit) or {}
        local reachMult = tonumber(mods.reachMult) or 1
        local reachH = (tonumber(H.SetReachH) or 5.85) * reachMult * 0.9
        local low = (tonumber(H.SetReachLow) or -2.65) + 0.15
        local high = (tonumber(H.SetReachHigh) or 5.4) - 0.15
        if high <= low then
            return
        end
        local defendSign = (myTeam == 1) and -1 or 1
        local dt = findReachTime(info.traj, hrp.Position, reachH, low, high, defendSign, match.origin.X)
        local chargeCfg = (Config and Config.Charge) or {}
        local setChargeMult = tonumber(mods.setChargeMult) or 1
        local baseCharge = tonumber(chargeCfg.Set) or 0.72
        local setTap = math.max(0, tonumber(chargeCfg.SetTap) or 0)
        local rampDur = math.max(0.2, baseCharge * setChargeMult - setTap)
        local quickChargeTime = setTap + rampDur * 0.5
        local quick = perfectSetPlacementIsQuick()
        local startLead = quick and (quickChargeTime + 0.05) or 0.085

        if not perfectSetCharging then
            if not dt then
                return
            end
            if dt > startLead then
                return
            end
            local setCooldown = State.noCooldowns and 0 or (tonumber(H.SetCooldown) or 0.41)
            if now - perfectSetLastEnd < setCooldown + 0.02 then
                return
            end
            if now - (tonumber(InputCtl._lastSetT) or 0) < setCooldown + 0.01 then
                return
            end
            if type(InputCtl.SetDown) ~= "function" then
                return
            end
            if type(InputCtl.IsCharging) == "function" then
                local okCharge, spikeCharging = pcall(InputCtl.IsCharging)
                if okCharge and spikeCharging == true then
                    return
                end
            end
            if InputCtl._bumpHoldT ~= nil or autoBumpPhase == "pressing" then
                return
            end
            resolvePerfectSetAim(char, hrp)
            perfectSetAutoActive = true
            perfectSetCharging = true
            perfectSetStart = now
            local okDown = pcall(InputCtl.SetDown)
            if not okDown then
                perfectSetCharging = false
                perfectSetAutoActive = false
                perfectSetLastEnd = now
            end
            return
        end

        local elapsed = now - perfectSetStart
        local charge = math.clamp(elapsed / math.max(0.2, rampDur), 0, 1)
        local good = charge >= 0.5
        local decaying = false
        if type(Config.EvalSetCharge) == "function" then
            local okEval, c, g, dec = pcall(Config.EvalSetCharge, elapsed, setChargeMult, false)
            if okEval and type(c) == "number" then
                charge = c
                good = g == true
                decaying = dec == true
            end
        end
        local inWindow = dt ~= nil and dt <= 0.045
        local shouldRelease = false
        if quick then
            -- Quick Set: mantener hasta que la barra pase a morado (charge >= 0.5) y soltar
            -- cuando el balon entra en la ventana de set. Si ya no llega, soltar antes de decaer.
            if inWindow and good and not decaying and elapsed >= quickChargeTime * 0.98 then
                shouldRelease = true
            elseif decaying then
                shouldRelease = true
            elseif dt == nil and elapsed > quickChargeTime + 0.12 then
                shouldRelease = true
            elseif elapsed > 1.25 then
                shouldRelease = true
            end
        else
            -- High Set: tap; charge minima, arco alto y suelta al entrar en ventana.
            if inWindow and elapsed >= 0.012 then
                shouldRelease = true
            elseif elapsed > 0.28 then
                shouldRelease = true
            end
        end
        if shouldRelease then
            finishPerfectSet(now)
        end
    end

    local lastAutoBlockAt = 0

    function updateAutoBlock(char, hum, hrp, now)
        if not State.autoBlock then
            return
        end
        if not char or not hum or not hrp then
            return
        end
        if InputCtl.Enabled == false or InputCtl.Serving == true then
            return
        end
        if InputCtl.CursorUnlocked == true or UserInputService:GetFocusedTextBox() ~= nil then
            return
        end
        if reachActive then
            return
        end
        if char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
            return
        end
        if hum.FloorMaterial == Enum.Material.Air then
            return
        end
        local mode = (type(InputCtl.GetMode) == "function" and InputCtl.GetMode()) or ""
        if mode ~= "block" then
            return
        end
        if type(InputCtl.Block) ~= "function" then
            return
        end
        local match = InputCtl.Match
        if not match or typeof(match.origin) ~= "Vector3" then
            return
        end
        local myTeam = match.myTeam or InputCtl.Team
        if myTeam ~= 1 and myTeam ~= 2 then
            return
        end
        local okInfo, info = pcall(InputCtl.BallInfo)
        if not okInfo or type(info) ~= "table" or info.live ~= true then
            return
        end
        if info.team == nil or info.team == myTeam then
            return
        end
        local H = (Config and Config.Hit) or {}
        local blockReach = tonumber(H.BlockReachH) or 2.94
        local blockLow = tonumber(H.BlockLow) or -2.45
        local blockHigh = tonumber(H.BlockHigh) or 3.18
        local blockNet = tonumber(H.BlockNetDist) or 4.35
        local blockCd = tonumber(H.BlockCooldown) or 0.48
        if now - lastAutoBlockAt < blockCd + 0.03 then
            return
        end
        if now - (tonumber(InputCtl._lastBlockT) or -1) < blockCd + 0.02 then
            return
        end
        if math.abs(hrp.Position.X - match.origin.X) > blockNet + 3 then
            return
        end
        local ballPos = predictBallPos(info, workspace:GetServerTimeNow() + 0.08)
        if typeof(ballPos) ~= "Vector3" then
            return
        end
        local attackSign = (myTeam == 1) and 1 or -1
        if (ballPos.X - match.origin.X) * attackSign < -4 then
            return
        end
        local dist = flatDistance(hrp.Position, ballPos)
        if dist > blockReach + 10 then
            return
        end
        local dy = ballPos.Y - hrp.Position.Y
        if dy < blockLow - 2.5 or dy > blockHigh + 4.5 then
            return
        end
        lastAutoBlockAt = now
        pcall(InputCtl.Block)
    end

    local infiniteJumpBusy = false
    local lastInfiniteJumpAt = 0

    function updateInfiniteJump(char, hum, hrp, now)
        if not State.infiniteJump then
            return
        end
        if not char or not hum or not hrp then
            return
        end
        if infiniteJumpBusy then
            return
        end
        if InputCtl.Enabled == false or InputCtl.Serving == true then
            return
        end
        if InputCtl.CursorUnlocked == true or UserInputService:GetFocusedTextBox() ~= nil then
            return
        end
        if char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
            return
        end
        if hum.FloorMaterial == Enum.Material.Air then
            return
        end
        if type(InputCtl.JumpDown) ~= "function" then
            return
        end
        local jumpCd = 0
        if not State.noCooldowns and Config and type(Config.Player) == "table" then
            jumpCd = tonumber(Config.Player.JumpCooldown) or 0.82
        end
        if now - lastInfiniteJumpAt < math.max(jumpCd + 0.03, 0.09) then
            return
        end
        lastInfiniteJumpAt = now
        infiniteJumpBusy = true
        pcall(InputCtl.JumpDown)
        task.delay(0.05, function()
            if type(InputCtl.JumpUp) == "function" then
                pcall(InputCtl.JumpUp)
            end
            infiniteJumpBusy = false
        end)
    end
end

--// Visualizadores: Hitbox Visualizer, Ball Tracer, Combat HUD
local overlayFolder = nil
local updateVisualizers
local updateCombatHud
local destroyVisualizers
do
    local OVERLAY_FOLDER_NAME = "SpikeEvolvedHUB_Overlay"
    overlayFolder = nil
    local hitboxRing = nil
    local tracerBeam = nil
    local tracerTip = nil
    local tracerBillboard = nil
    local tracerLabel = nil
    local combatScreenGui = nil
    local combatScreenLabel = nil
    local lastCombatHudAt = 0

    local function ensureOverlayFolder()
        if overlayFolder and overlayFolder.Parent then
            return overlayFolder
        end
        local old = workspace:FindFirstChild(OVERLAY_FOLDER_NAME)
        if old then
            old:Destroy()
        end
        local folder = Instance.new("Folder")
        folder.Name = OVERLAY_FOLDER_NAME
        folder.Parent = workspace
        overlayFolder = folder
        hitboxRing = nil
        tracerBeam = nil
        tracerTip = nil
        tracerBillboard = nil
        tracerLabel = nil
        return folder
    end

    local function ensureHitboxRing()
        if hitboxRing and hitboxRing.Parent then
            return hitboxRing
        end
        local folder = ensureOverlayFolder()
        local ring = Instance.new("Part")
        ring.Name = "SpikeEvolvedHitboxRing"
        ring.Shape = Enum.PartType.Cylinder
        ring.Size = Vector3.new(0.12, 6, 6)
        ring.Material = Enum.Material.Neon
        ring.Color = Color3.fromRGB(0, 200, 255)
        ring.Transparency = 0.45
        ring.Anchored = true
        ring.CanCollide = false
        ring.CanTouch = false
        ring.CanQuery = false
        ring.CastShadow = false
        ring.Massless = true
        ring.TopSurface = Enum.SurfaceType.Smooth
        ring.BottomSurface = Enum.SurfaceType.Smooth
        ring.Parent = folder
        hitboxRing = ring
        return ring
    end

    local function ensureBallTracer()
        if tracerBeam and tracerBeam.Parent and tracerTip and tracerTip.Parent then
            return tracerBeam, tracerTip
        end
        local folder = ensureOverlayFolder()
        local beam = Instance.new("Part")
        beam.Name = "SpikeEvolvedBallTracerBeam"
        beam.Size = Vector3.new(0.08, 0.08, 1)
        beam.Material = Enum.Material.Neon
        beam.Color = Color3.fromRGB(255, 220, 80)
        beam.Transparency = 0.35
        beam.Anchored = true
        beam.CanCollide = false
        beam.CanTouch = false
        beam.CanQuery = false
        beam.CastShadow = false
        beam.Massless = true
        beam.Parent = folder
        tracerBeam = beam

        local tip = Instance.new("Part")
        tip.Name = "SpikeEvolvedBallTracerTip"
        tip.Size = Vector3.new(0.2, 0.2, 0.2)
        tip.Transparency = 1
        tip.Anchored = true
        tip.CanCollide = false
        tip.CanTouch = false
        tip.CanQuery = false
        tip.CastShadow = false
        tip.Massless = true
        tip.Parent = folder
        tracerTip = tip

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "SpikeEvolvedBallTracerLabel"
        billboard.Size = UDim2.fromOffset(160, 28)
        billboard.StudsOffset = Vector3.new(0, 1.8, 0)
        billboard.AlwaysOnTop = true
        billboard.LightInfluence = 0
        billboard.MaxDistance = 300
        billboard.Adornee = tip
        billboard.Parent = tip
        tracerBillboard = billboard

        local label = Instance.new("TextLabel")
        label.Name = "Info"
        label.BackgroundTransparency = 1
        label.Size = UDim2.fromScale(1, 1)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 15
        label.TextColor3 = Color3.new(1, 1, 1)
        label.TextStrokeTransparency = 0.3
        label.Text = ""
        label.Parent = billboard
        tracerLabel = label
        return beam, tip
    end

    local function ensureCombatScreenGui()
        if combatScreenGui and combatScreenGui.Parent then
            return combatScreenGui, combatScreenLabel
        end
        local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not playerGui then
            return nil, nil
        end
        local gui = Instance.new("ScreenGui")
        gui.Name = "SpikeEvolvedHUB_CombatHUD"
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        gui.DisplayOrder = 50
        gui.Parent = playerGui

        local label = Instance.new("TextLabel")
        label.Name = "CombatInfo"
        label.BackgroundColor3 = Color3.fromRGB(10, 12, 18)
        label.BackgroundTransparency = 0.3
        label.BorderSizePixel = 0
        label.Size = UDim2.fromOffset(460, 150)
        label.Position = UDim2.new(0.5, -230, 1, -186)
        label.Font = Enum.Font.Code
        label.TextSize = 14
        label.TextColor3 = Color3.fromRGB(235, 245, 255)
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextYAlignment = Enum.TextYAlignment.Top
        label.Text = ""
        label.Parent = gui

        local pad = Instance.new("UIPadding")
        pad.PaddingLeft = UDim.new(0, 10)
        pad.PaddingRight = UDim.new(0, 10)
        pad.PaddingTop = UDim.new(0, 8)
        pad.PaddingBottom = UDim.new(0, 8)
        pad.Parent = label

        combatScreenGui = gui
        combatScreenLabel = label
        return gui, label
    end

    local function teamName(info, myTeam)
        if info.team == nil then
            return "--"
        end
        return info.team == myTeam and "MIO" or "RIVAL"
    end

    function updateVisualizers(char, hum, hrp, info, now)
        local anyToggle = State.hitboxVisualizer or State.ballTracer
        if not anyToggle and not overlayFolder then
            return
        end

        if State.hitboxVisualizer and hrp then
            local ring = ensureHitboxRing()
            if ring then
                local H = (Config and Config.Hit) or {}
                local reach = math.max(tonumber(H.ReachH) or 5.95, tonumber(H.SpikeReachH) or 5.42)
                local diameter = math.max(reach * 2, 1.5)
                ring.Size = Vector3.new(0.12, diameter, diameter)
                ring.CFrame = CFrame.new(hrp.Position.X, hrp.Position.Y - 2.6, hrp.Position.Z)
                    * CFrame.Angles(0, 0, math.rad(90))
                ring.Color = State.hitboxExpander and Color3.fromRGB(255, 90, 220) or Color3.fromRGB(0, 200, 255)
                ring.Transparency = 0.36 + math.abs(math.sin(now * 4)) * 0.16
            end
        elseif hitboxRing then
            hitboxRing.Transparency = 1
        end

        local ballPos = nil
        if State.ballTracer and hrp and info and info.live == true then
            ballPos = predictBallPos(info, workspace:GetServerTimeNow())
        end
        if State.ballTracer and hrp and typeof(ballPos) == "Vector3" then
            local beam, tip = ensureBallTracer()
            if beam and tip then
                local originPos = hrp.Position + Vector3.new(0, 1.2, 0)
                local delta = ballPos - originPos
                local dist = delta.Magnitude
                if dist > 0.25 then
                    beam.Size = Vector3.new(0.08, 0.08, dist)
                    beam.CFrame = CFrame.lookAt(originPos + delta * 0.5, ballPos)
                    local match = InputCtl.Match
                    local myTeam = match and (match.myTeam or InputCtl.Team)
                    local color
                    if info.team == nil then
                        color = Color3.fromRGB(255, 220, 80)
                    elseif info.team == myTeam then
                        color = Color3.fromRGB(90, 255, 140)
                    else
                        color = Color3.fromRGB(255, 90, 90)
                    end
                    beam.Color = color
                    beam.Transparency = 0.3
                    tip.CFrame = CFrame.new(ballPos)
                    tracerBillboard.Enabled = true
                    if tracerLabel then
                        local touches = tonumber(info.touches) or 0
                        tracerLabel.Text = ("%.1f st | %s t%d"):format(dist, teamName(info, myTeam), touches)
                        tracerLabel.TextColor3 = color
                    end
                else
                    beam.Transparency = 1
                    tracerBillboard.Enabled = false
                end
            end
        elseif tracerBeam and tracerTip and tracerBillboard then
            tracerBeam.Transparency = 1
            tracerBillboard.Enabled = false
        end
    end

    function updateCombatHud(char, hum, hrp, info, staminaText, now)
        if not State.combatHud then
            if combatScreenGui and combatScreenGui.Enabled then
                combatScreenGui.Enabled = false
            end
            if pendingCombatText ~= "Combat: --" then
                pendingCombatText = "Combat: --"
            end
            return
        end
        if now - lastCombatHudAt < 0.08 then
            return
        end
        lastCombatHudAt = now
        local gui, label = ensureCombatScreenGui()
        if not gui or not label then
            return
        end
        gui.Enabled = true

        local mode = (type(InputCtl.GetMode) == "function" and InputCtl.GetMode()) or "--"
        local match = InputCtl.Match
        local myTeam = match and (match.myTeam or InputCtl.Team)
        local H = (Config and Config.Hit) or {}
        local reachH = tonumber(H.ReachH) or 5.95
        local spikeReachH = tonumber(H.SpikeReachH) or 5.42

        local ballText = "sin balon"
        local distText = "--"
        local reachText = "--"
        local trajectoryText = "--"
        if type(info) == "table" and info.live == true then
            local touches = tonumber(info.touches) or 0
            ballText = ("%s t%d toPlay=%s"):format(teamName(info, myTeam), touches, tostring(info.toPlay or "--"))
            if hrp and type(info.traj) == "table" then
                local ballPos = predictBallPos(info, workspace:GetServerTimeNow())
                if typeof(ballPos) == "Vector3" then
                    local flat = flatDistance(hrp.Position, ballPos)
                    distText = ("%.1f st (dy %.1f)"):format(flat, ballPos.Y - hrp.Position.Y)
                    local defendSign = (myTeam == 1) and -1 or 1
                    local originX = (match and typeof(match.origin) == "Vector3") and match.origin.X or nil
                    local dt = findReachTime(
                        info.traj,
                        hrp.Position,
                        reachH,
                        tonumber(H.ReachLow) or -3.5,
                        tonumber(H.ReachHigh) or 3.2,
                        defendSign,
                        originX
                    )
                    if dt then
                        reachText = ("en reach bump (%.2fs)"):format(dt)
                    else
                        reachText = "fuera de reach bump"
                    end
                    if BallMath and type(BallMath.PosAt) == "function" then
                        local okPos, predicted = pcall(BallMath.PosAt, info.traj, workspace:GetServerTimeNow() + 0.25)
                        if okPos and typeof(predicted) == "Vector3" then
                            trajectoryText = ("+0.25s -> %.1f st"):format(flatDistance(hrp.Position, predicted))
                        end
                    end
                end
            end
        end

        local function onOff(flag)
            return flag and "ON" or "off"
        end
        local lines = {
            ("[Spike evolved HUB]  Mode: %s"):format(mode),
            ("Ball: %s | %s | %s"):format(ballText, distText, trajectoryText),
            ("Reach: %s | Stamina: %s"):format(reachText, staminaText or "--"),
            ("Bump:%s(%s) Set:%s(%s) Block:%s Spike:%s"):format(
                onOff(State.autoBump), autoBumpPhase,
                onOff(State.perfectSet),
                perfectSetCharging and ("cargando " .. tostring(State.perfectSetPlacement or "Alta"))
                    or (State.perfectSet and ("listo " .. tostring(State.perfectSetPlacement or "Alta") .. "/" .. tostring(perfectSetLastSource or "scan")) or "idle"),
                onOff(State.autoBlock), autoSpikePhase
            ),
            ("Serve:%s Super:%s | ReachH %.1f SpikeReachH %.1f | NoCD:%s"):format(
                onOff(State.autoServe or State.curveServe), onOff(State.superServe),
                reachH, spikeReachH, onOff(State.noCooldowns)
            ),
        }
        label.Text = table.concat(lines, "\n")

        local short = ("Combat: %s | %s | bump %s | set %s | block %s"):format(
            mode,
            ballText,
            autoBumpPhase,
            perfectSetCharging and "cargando" or "idle",
            State.autoBlock and "ON" or "off"
        )
        refreshLabels(nil, nil, short)
    end
    function destroyVisualizers()
        if overlayFolder then
            pcall(function()
                overlayFolder:Destroy()
            end)
            overlayFolder = nil
        end
        hitboxRing = nil
        tracerBeam = nil
        tracerTip = nil
        tracerBillboard = nil
        tracerLabel = nil
        if combatScreenGui then
            pcall(function()
                combatScreenGui:Destroy()
            end)
            combatScreenGui = nil
            combatScreenLabel = nil
        end
    end
end

--// Auto Dive (logica portada del Eze Hub) + bucle principal
local alive = true
local stepConnection = nil
local ezeAutoDiveLastDive = 0
local ezeAutoDiveMoveGoal = nil
local ezeAutoDiveMoveT = 0

-- Movimiento hacia el punto de caida en RenderStep, igual que el BindToRenderStep
-- del Eze Hub: solo actua mientras el objetivo siga vigente (0.3s).
RunService:BindToRenderStep("SpikeEvolvedEzeAutoDiveMove", Enum.RenderPriority.Last.Value, function()
    if not alive or not State.autoDive then
        return
    end
    if not ezeAutoDiveMoveGoal or os.clock() - ezeAutoDiveMoveT > EZE_DIVE_MOVE_HOLD then
        return
    end
    local char, hum, hrp = getCharacter()
    if not char or not hum or not hrp then
        return
    end
    local d = Vector3.new(
        ezeAutoDiveMoveGoal.X - hrp.Position.X,
        0,
        ezeAutoDiveMoveGoal.Z - hrp.Position.Z
    )
    if d.Magnitude > 0.8 then
        hum:Move(d.Unit)
    end
end)

local function updateAutoDiveEze(char, hum, hrp, now, staminaText)
    if not State.autoDive then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: Auto Dive desactivado", staminaText)
        return
    end
    if State.autoDiveBusy then
        refreshLabels("Estado: Dive ejecutado", staminaText)
        return
    end
    if not char or not hum or not hrp then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: esperando personaje...", staminaText)
        return
    end
    if UserInputService:GetFocusedTextBox() ~= nil then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: en pausa (escribiendo)", staminaText)
        return
    end
    if not InputCtl.Enabled then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: esperando partida...", staminaText)
        return
    end
    if InputCtl.Serving then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: saque en curso", staminaText)
        return
    end
    local mode = (type(InputCtl.GetMode) == "function" and InputCtl.GetMode()) or ""
    if mode ~= "ground" then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: esperando suelo...", staminaText)
        return
    end
    if char:GetAttribute("Diving") == true or hrp:GetAttribute("Diving") == true then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: en dive...", staminaText)
        return
    end
    if State.autoBump and autoBumpPhase ~= "idle" then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: Auto Bump en curso", staminaText)
        return
    end

    local match = InputCtl.Match
    if not match or typeof(match.origin) ~= "Vector3" then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: esperando partida...", staminaText)
        return
    end
    local okInfo, info = pcall(InputCtl.BallInfo)
    if not okInfo or type(info) ~= "table" or info.live ~= true or type(info.traj) ~= "table" then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: esperando balon...", staminaText)
        return
    end
    if info.toPlay ~= match.myTeam then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: balon no entrante", staminaText)
        return
    end

    local land, left = getEzeIncomingTarget(match, info, match.origin)
    if not land then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: esperando remate rival", staminaText)
        return
    end
    if left > EZE_DIVE_MAX_LEAD then
        refreshLabels(("Estado: balon lejos (%.2fs)"):format(left), staminaText)
        return
    end
    if now - ezeAutoDiveLastDive <= EZE_DIVE_COOLDOWN then
        refreshLabels("Estado: cooldown de Dive...", staminaText)
        return
    end

    local d = flatDistance(hrp.Position, land)
    local walk = hum.WalkSpeed * math.max(left - 0.05, 0)
    if d < EZE_DIVE_MIN_DIST or d - 4.5 <= walk or d > EZE_DIVE_MAX_DIST then
        ezeAutoDiveMoveGoal = nil
        refreshLabels(
            ("Estado: fuera de rango Auto Dive (%.1f st, %.2fs)"):format(d, math.max(left, 0)),
            staminaText
        )
        return
    end

    ezeAutoDiveMoveGoal = land
    ezeAutoDiveMoveT = now

    if left <= EZE_DIVE_TRIGGER_LEAD then
        ezeAutoDiveLastDive = now
        State.autoDiveBusy = true
        local dir = Vector3.new(land.X - hrp.Position.X, 0, land.Z - hrp.Position.Z)
        if dir.Magnitude > 0.05 then
            hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + dir.Unit)
        end
        refreshLabels(("Estado: Dive ejecutado (%.2fs)"):format(math.max(left, 0)), staminaText)
        task.spawn(function()
            task.wait()
            if not alive then
                State.autoDiveBusy = false
                return
            end
            pcall(InputCtl.Dive)
            task.wait(EZE_DIVE_BUSY_TIME)
            State.autoDiveBusy = false
        end)
        return
    end

    refreshLabels(
        ("Estado: corriendo al punto (%.2fs, %.1f st)"):format(math.max(left, 0), d),
        staminaText
    )
end

--// Automation: Auto Ability, Auto Double Jump, Auto Air Dash, Auto Set Ping
local function updateAutoMovement(now)
    if not (State.autoDoubleJump or State.autoAirDash) then
        return
    end
    if not InputCtl or InputCtl.Enabled == false then
        return
    end
    if type(InputCtl.IsTyping) == "function" and InputCtl.IsTyping(true) then
        return
    end
    if InputCtl.CursorUnlocked == true then
        return
    end
    if now < autoMoveNextT then
        return
    end
    local char, hum, hrp = getCharacter()
    if not char or not hum or not hrp then
        return
    end
    if hum.FloorMaterial ~= Enum.Material.Air then
        return
    end
    autoMoveNextT = now + 0.1
    local jumped = false
    if State.autoDoubleJump and type(InputCtl.DoubleJump) == "function" then
        local ok, result = pcall(InputCtl.DoubleJump)
        if ok and result == true then
            jumped = true
        end
    end
    if State.autoAirDash and not jumped and type(InputCtl.AirDash) == "function" then
        pcall(InputCtl.AirDash, true, true)
    end
end

local function updateAutoAbility(now)
    if not State.autoAbility then
        return
    end
    if not InputCtl or InputCtl.Enabled == false then
        return
    end
    if type(InputCtl.IsTyping) == "function" and InputCtl.IsTyping(true) then
        return
    end
    if InputCtl.CursorUnlocked == true then
        return
    end
    if now < autoAbilityNextT then
        return
    end
    autoAbilityNextT = now + 0.15
    if type(InputCtl._getTriggerAbilityOrder) ~= "function"
        or type(InputCtl._isTriggerOneShotReady) ~= "function"
        or type(InputCtl._fireTriggerAbilityById) ~= "function" then
        return
    end
    local okOrder, order = pcall(InputCtl._getTriggerAbilityOrder)
    if not okOrder or type(order) ~= "table" then
        return
    end
    local bestId = nil
    local bestLast = math.huge
    for _, abilityId in ipairs(order) do
        if abilityId ~= "stop_time" then
            local last = autoAbilityLastFire[abilityId] or -100
            if last + 1.25 <= now and last < bestLast then
                local okReady, isReady = pcall(InputCtl._isTriggerOneShotReady, abilityId)
                if okReady and isReady == true then
                    bestId = abilityId
                    bestLast = last
                end
            end
        end
    end
    if bestId then
        autoAbilityLastFire[bestId] = now
        pcall(InputCtl._fireTriggerAbilityById, bestId, false)
    end
end

local function updateAutoSetPing(now)
    if not State.autoSetPing then
        return
    end
    if not InputCtl or not inputRemote then
        return
    end
    if InputCtl.Enabled == false or InputCtl.Serving == true then
        return
    end
    if type(InputCtl.IsTyping) == "function" and InputCtl.IsTyping(true) then
        return
    end
    if InputCtl.CursorUnlocked == true then
        return
    end
    if now < autoSetPingNextT then
        return
    end
    local char = LocalPlayer.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then
        return
    end
    local match = InputCtl.Match
    if not match or typeof(match.origin) ~= "Vector3" then
        return
    end
    local myTeam = match.myTeam or InputCtl.Team
    if myTeam ~= 1 and myTeam ~= 2 then
        return
    end
    -- Set Ping es en tu propio lado (cerca de la red) para que el setter CPU te
    -- ponga el pase ahi; el lado contrario es solo para remates/saques.
    local side = myTeam == 1 and 1 or -1
    local origin = match.origin
    local depth = tonumber(match.depth) or 33.5
    local halfWidth = (tonumber(match.width) or 37.5) * 0.5
    local ownDepth = math.clamp(depth * 0.18, 3, 8)
    local zOffset = 0
    if (State.aimAssistMode or "Esquina") ~= "Centro" then
        local zSign = pickFillCornerSign(side, State.aimAssistCorner or "Random")
        zOffset = zSign * math.max(halfWidth - 1.15, 4)
    end
    local target = Vector3.new(origin.X - side * ownDepth, origin.Y, origin.Z + zOffset)
    autoSetPingNextT = now + 2.5
    pcall(function()
        inputRemote:FireServer("ping", target)
    end)
end

stepConnection = RunService.Stepped:Connect(function()
    if not alive then
        return
    end

    local now = os.clock()
    local char, hum, hrp = getCharacter()

    if jumpHumanoid ~= hum then
        jumpHumanoid = hum
        jumpFallbackGrounded = true
        jumpWalkRawSpeed = nil
        if hum and (State.walkSpeedMult or 1) ~= 1 and type(hum.WalkSpeed) == "number" and hum.WalkSpeed > 0 then
            jumpWalkRawSpeed = hum.WalkSpeed
            hum.WalkSpeed = hum.WalkSpeed
        end
    end
    if hum and hrp then
        if not jumpHookInstalled then
            local grounded = hum.FloorMaterial ~= Enum.Material.Air
            if State.jumpHeightMult ~= 1 and jumpFallbackGrounded and not grounded then
                local velocity = hrp.AssemblyLinearVelocity
                if velocity.Y > 8 then
                    hrp.AssemblyLinearVelocity = Vector3.new(
                        velocity.X,
                        velocity.Y * State.jumpPowerFactor,
                        velocity.Z
                    )
                end
            end
            jumpFallbackGrounded = grounded
        end
    else
        jumpFallbackGrounded = true
    end

    if State.infiniteStamina then
        applyInfiniteStamina(char)
    end

    local staminaText
    if State.infiniteStamina then
        staminaText = "Stamina: 100% | Infinite: ON"
    else
        local pct = getStaminaPct()
        staminaText = pct and ("Stamina: " .. tostring(pct) .. "%") or "Stamina: --"
    end

    local markerTarget
    if State.landingMarker then
        markerTarget = getIncomingTarget(false)
    end

    updateLandingMarker(markerTarget)

    if State.noCooldowns then
        pcall(tickNoCooldowns)
    end
    pcall(updateAutoMovement, now)
    pcall(updateAutoAbility, now)
    pcall(updateAutoSetPing, now)

    if State.infiniteJump then
        pcall(updateInfiniteJump, char, hum, hrp, now)
    end

    local visualInfo = nil
    if State.ballTracer or State.combatHud then
        local okInfo, info = pcall(InputCtl.BallInfo)
        if okInfo and type(info) == "table" then
            visualInfo = info
        end
    end
    if State.hitboxVisualizer or State.ballTracer or overlayFolder then
        pcall(updateVisualizers, char, hum, hrp, visualInfo, now)
    end
    pcall(updateCombatHud, char, hum, hrp, visualInfo, staminaText, now)

    if State.autoBump or autoBumpPhase ~= "idle" then
        pcall(updateAutoBump, char, hum, hrp, now)
    end

    if reachActive then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: reach en curso...", staminaText)
        return
    end

    if State.curveServe or State.autoServe then
        pcall(updateCurveServe, char, hum, hrp, now)
    end

    if State.autoSpike or autoSpikePhase ~= "idle" then
        pcall(updateAutoSpike, char, hum, hrp, now)
    end

    if State.autoBlock then
        pcall(updateAutoBlock, char, hum, hrp, now)
    end

    if State.perfectSet or perfectSetCharging then
        pcall(updatePerfectSet, char, hum, hrp, now)
    end

    if not State.autoDive then
        ezeAutoDiveMoveGoal = nil
        refreshLabels("Estado: Auto Dive desactivado", staminaText)
        return
    end

    pcall(updateAutoDiveEze, char, hum, hrp, now, staminaText)
end)

local function unloadHub()
    alive = false
    State.autoDive = false
    State.infiniteStamina = false
    State.landingMarker = false
    State.reach = false
    State.curveServe = false
    State.autoServe = false
    State.superServe = false
    State.hitboxExpander = false
    State.hitboxVisualizer = false
    State.ballTracer = false
    State.infiniteJump = false
    State.autoBump = false
    State.perfectSet = false
    State.autoBlock = false
    State.forceSweetSpot = false
    State.combatHud = false
    State.infiniteSolarBurn = false
    State.traitTierEditor = false
    applyTraitTierAttr()
    State.snipeExploit = false
    State.snipeForceSuper = false
    applyHitboxScale()
    State.autoSpike = false
    State.curveSpike = false
    State.traitSpoofer = false
    State.maxTraitTier = false
    State.payloadPowerSuper = false
    State.payloadAerial = false
    State.payloadDive = false
    State.payloadCharge = false
    State.aimAssist = false
    State.traitNoSlotLimit = false
    State.ownerTraitBypass = false
    State.abilityReadySpoof = false
    State.autoAbility = false
    State.autoDoubleJump = false
    State.autoAirDash = false
    State.autoSetPing = false
    setWalkSpeedPercent(100)
    applyOwnerTraitBypass()
    autoSpikePhase = "idle"
    if autoBumpPhase == "pressing" then
        releaseBumpHold()
    end
    autoBumpPhase = "idle"
    if perfectSetCharging then
        perfectSetAutoActive = false
        perfectSetCharging = false
        releaseSetCharge()
    end
    State.noCooldowns = false
    applyNoCooldowns()
    destroyVisualizers()
    State.jumpHeightPercent = 100
    State.jumpHeightMult = 1
    State.jumpPowerFactor = 1
    if jumpCharConnection then
        pcall(function()
            jumpCharConnection:Disconnect()
        end)
    end
    ezeAutoDiveMoveGoal = nil
    ezeAutoDiveLastDive = 0
    State.autoDiveBusy = false
    pcall(function()
        RunService:UnbindFromRenderStep("SpikeEvolvedEzeAutoDiveMove")
    end)
    hideMarker()
    if markerFolder then
        pcall(function()
            markerFolder:Destroy()
        end)
    end
    if stepConnection then
        pcall(function()
            stepConnection:Disconnect()
        end)
    end
    if GENV.SpikeEvolvedHubUnload == unloadHub then
        GENV.SpikeEvolvedHubUnload = nil
    end
    pcall(function()
        Library:Unload()
    end)
end

GENV.SpikeEvolvedHubUnload = unloadHub
print("[Spike evolved HUB] Cargado OK (Eze UI)")
