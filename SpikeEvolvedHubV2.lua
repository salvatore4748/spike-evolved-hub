--[[
    Spike Evolved Hub V2
    Juego: HIMO Spike Evolved
    UI: Eze UI (eze_ui.lua)
    Layout: 1 TAB (Main) / 1 seccion (Core)
    Features:
      - Infinite Stamina (local + payload)
      - Infinite White Storm (chispa 100%, Overdrive infinito local + payload super)
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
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
    warn("[Spike evolved HUB V2] No se pudo cargar Eze UI: " .. tostring(Library))
    return
end

local function notifyHub(text)
    if type(Library.create_notification) ~= "function" then
        return
    end
    pcall(function()
        Library:create_notification({
            name = text,
            title = "Spike evolved HUB V2",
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
        warn(("[Spike evolved HUB V2] Error cargando %s: %s"):format(name, tostring(result)))
        return nil
    end
    return result
end

local VB = ReplicatedStorage:WaitForChild("VB", 20)
local VBClient = ReplicatedStorage:WaitForChild("VBClient", 20)
local Config = requireModule(VB, "Config", 10)
local InputCtl = requireModule(VBClient, "InputCtl", 10)

if not InputCtl then
    warn("[Spike evolved HUB V2] No se pudo cargar InputCtl. Ejecuta el script dentro de una partida.")
    notifyHub("No se pudo cargar InputCtl del juego. Entra a una partida y vuelve a ejecutar el script.")
    return
end

--// Ajustes
local WHITE_STORM_TRAIT = "white_storm"
local WHITE_STORM_TIER = 5
local WHITE_STORM_OVERDRIVE_DUR = (Config and tonumber(Config.WhiteStormOverdriveDur)) or 30
local WHITE_STORM_SPARK = 100
local WHITE_STORM_NEXT_GAIN = 64

local State = {
    infiniteStamina = false,
    infiniteWhiteStorm = false,
}

--// Remoto de input
local inputRemote = nil
do
    local remotes = ReplicatedStorage:FindFirstChild("VBRemotes")
    if remotes then
        inputRemote = remotes:FindFirstChild("Input")
    end
end
if not inputRemote then
    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("VBRemotes", 20)
        local remote = remotes and remotes:WaitForChild("Input", 10)
        if remote then
            inputRemote = remote
        end
    end)
end

--// Hooks
local hookInstalled = false
local bypassAttrSpoof = false
local spikePayloadLogged = false

local function rawGetAttribute(instance, attr)
    if not instance then
        return nil
    end
    bypassAttrSpoof = true
    local ok, value = pcall(function()
        return instance:GetAttribute(attr)
    end)
    bypassAttrSpoof = false
    if ok then
        return value
    end
    return nil
end

-- El CSV real se conserva y white_storm se agrega al final: Config.GetTraitList
-- recorre todos los tokens del CSV.
local function mergeWhiteStormCSV(realCSV)
    local seen = {}
    local list = {}
    if type(realCSV) == "string" and realCSV ~= "" and realCSV ~= "__NONE__" then
        for token in string.gmatch(realCSV, "[^,]+") do
            if token ~= "__NONE__" and not seen[token] then
                if not Config or type(Config.Traits) ~= "table" or Config.Traits[token] ~= nil then
                    seen[token] = true
                    list[#list + 1] = token
                end
            end
        end
    end
    if not seen[WHITE_STORM_TRAIT] then
        list[#list + 1] = WHITE_STORM_TRAIT
    end
    if #list == 0 then
        return nil
    end
    return table.concat(list, ",")
end

-- Reemplaza (o agrega) token:tier dentro del CSV de TraitTiers sin duplicarlo.
local function setTraitTierInCSV(csv, token, tier)
    local list = {}
    local placed = false
    if type(csv) == "string" and csv ~= "" then
        for entry in string.gmatch(csv, "[^,]+") do
            local name = string.match(entry, "^([^:]+):")
            if name == token then
                if not placed then
                    placed = true
                    list[#list + 1] = token .. ":" .. tostring(tier)
                end
            else
                list[#list + 1] = entry
            end
        end
    end
    if not placed then
        list[#list + 1] = token .. ":" .. tostring(tier)
    end
    return table.concat(list, ",")
end

local function ensureHook()
    if hookInstalled then
        return true
    end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
        return false
    end

    local ok = pcall(function()
        local oldNamecall
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()

            if method == "GetAttribute" then
                local attr = ...
                local char = LocalPlayer.Character
                if not bypassAttrSpoof and State.infiniteWhiteStorm
                    and (self == LocalPlayer or (char and self == char)) then
                    if attr == "WhiteStormSpark" then
                        return WHITE_STORM_SPARK
                    end
                    if attr == "WhiteStormNextGain" then
                        return WHITE_STORM_NEXT_GAIN
                    end
                    if attr == "WhiteStormAwakenedUntil" then
                        return workspace:GetServerTimeNow() + WHITE_STORM_OVERDRIVE_DUR
                    end
                    if attr == "WhiteStormPausedRem" then
                        return 0
                    end
                    if attr == "TraitTiers" then
                        local okReal, realValue = pcall(oldNamecall, self, ...)
                        local realCSV = okReal and typeof(realValue) == "string" and realValue or ""
                        return setTraitTierInCSV(realCSV, WHITE_STORM_TRAIT, WHITE_STORM_TIER)
                    end
                    if attr == "TraitsCSV" or attr == "AdminTempTraitsCSV" then
                        local okReal, realValue = pcall(oldNamecall, self, ...)
                        local realCSV = okReal and typeof(realValue) == "string" and realValue or ""
                        local merged = mergeWhiteStormCSV(realCSV)
                        if merged then
                            return merged
                        end
                    elseif attr == "ForcedTraitsCSV" then
                        local okReal, realValue = pcall(oldNamecall, self, ...)
                        if okReal and typeof(realValue) == "string" and realValue ~= "" then
                            local merged = mergeWhiteStormCSV(realValue)
                            if merged then
                                return merged
                            end
                        end
                    end
                end
            end

            if inputRemote and self == inputRemote and (method == "FireServer" or method == "fireServer") then
                local args = table.pack(...)
                local action = args[1]
                local payload = args[3]
                if type(payload) == "table" then
                    if State.infiniteStamina and (payload.stamina ~= nil or action == "dive") then
                        payload.stamina = 1
                        if action == "dive" or payload.exhausted ~= nil then
                            payload.exhausted = false
                        end
                    end
                    if State.infiniteWhiteStorm and action == "spike"
                        and payload.dumpSpike ~= true and payload.power ~= nil then
                        payload.power = 1
                        payload.super = true
                        payload.gaugeFill = 1
                        payload.gaugeSuper = true
                        payload.sweetSpot = 1
                        payload.idealSpot = true
                        payload.noGauge = nil
                        if not spikePayloadLogged then
                            spikePayloadLogged = true
                            print("[Spike evolved HUB V2] payload de spike modificado: power=1, super=true, gauge llena, sweetSpot=1, idealSpot=true")
                        end
                    end
                end
                return oldNamecall(self, table.unpack(args, 1, args.n))
            end

            return oldNamecall(self, ...)
        end)
    end)

    hookInstalled = ok
    return ok
end

--// Infinite Stamina
local function applyInfiniteStamina(char)
    local setOk = false
    if type(InputCtl.SetStaminaForTest) == "function" then
        local ok, result = pcall(InputCtl.SetStaminaForTest, 1)
        setOk = ok and result ~= false
    end
    if not setOk and type(InputCtl.RefundStamina) == "function" then
        pcall(InputCtl.RefundStamina, 1)
    end
    if char and char:GetAttribute("Exhausted") == true and char:GetAttribute("Diving") ~= true then
        pcall(function()
            char:SetAttribute("Exhausted", nil)
        end)
    end
end

--// Infinite White Storm
-- Config.ComputeTraitModifiers cachea por instancia y solo se invalida con
-- AttributeChanged. Escribir WhiteStormAwakenedUntil en el personaje (local)
-- dispara ese listener; el valor que leen el HUD y los modifiers sale del
-- spoof de GetAttribute mientras el toggle esta activo.
local whiteStormSavedValue = nil
local whiteStormWrittenValue = nil

local function csvHasWhiteStorm(csv)
    if type(csv) ~= "string" or csv == "" then
        return false
    end
    return string.find("," .. csv .. ",", "," .. WHITE_STORM_TRAIT .. ",", 1, true) ~= nil
end

local function logRealWhiteStormState(char)
    local instances = {}
    if char then
        instances[#instances + 1] = char
    end
    instances[#instances + 1] = LocalPlayer
    local owns = false
    for _, inst in ipairs(instances) do
        for _, attr in ipairs({ "TraitsCSV", "AdminTempTraitsCSV", "ForcedTraitsCSV" }) do
            if csvHasWhiteStorm(rawGetAttribute(inst, attr)) then
                owns = true
            end
        end
        if rawGetAttribute(inst, "LoanedTrait") == WHITE_STORM_TRAIT then
            owns = true
        end
    end
    local untilTime = 0
    for _, inst in ipairs(instances) do
        local value = tonumber(rawGetAttribute(inst, "WhiteStormAwakenedUntil")) or 0
        if value > untilTime then
            untilTime = value
        end
    end
    local remaining = math.max(0, untilTime - workspace:GetServerTimeNow())
    print(("[Spike evolved HUB V2] white_storm real: %s | overdrive real restante: %.1fs"):format(owns and "SI" or "NO", remaining))
end

local function enableWhiteStormLocal()
    local char = LocalPlayer.Character
    if not char then
        return
    end
    whiteStormSavedValue = rawGetAttribute(char, "WhiteStormAwakenedUntil")
    whiteStormWrittenValue = workspace:GetServerTimeNow() + WHITE_STORM_OVERDRIVE_DUR
    pcall(function()
        char:SetAttribute("WhiteStormAwakenedUntil", whiteStormWrittenValue)
    end)
end

local function disableWhiteStormLocal()
    local char = LocalPlayer.Character
    if char then
        local current = rawGetAttribute(char, "WhiteStormAwakenedUntil")
        local restore = whiteStormSavedValue
        if current ~= whiteStormWrittenValue then
            -- El servidor sobrescribio el atributo mientras el toggle estaba activo.
            restore = current
        end
        if current == restore then
            -- Sentinela para garantizar AttributeChanged aunque el valor final
            -- coincida con el actual (invalida el cache de ComputeTraitModifiers).
            pcall(function()
                char:SetAttribute("WhiteStormAwakenedUntil", -1)
            end)
        end
        pcall(function()
            char:SetAttribute("WhiteStormAwakenedUntil", restore)
        end)
    end
    whiteStormSavedValue = nil
    whiteStormWrittenValue = nil
end

local charConnection = LocalPlayer.CharacterAdded:Connect(function(char)
    task.defer(function()
        if not State.infiniteWhiteStorm or not char then
            return
        end
        whiteStormSavedValue = rawGetAttribute(char, "WhiteStormAwakenedUntil")
        whiteStormWrittenValue = workspace:GetServerTimeNow() + WHITE_STORM_OVERDRIVE_DUR
        pcall(function()
            char:SetAttribute("WhiteStormAwakenedUntil", whiteStormWrittenValue)
        end)
    end)
end)

local stepConnection = RunService.Stepped:Connect(function()
    if not State.infiniteStamina then
        return
    end
    applyInfiniteStamina(LocalPlayer.Character)
end)

if not ensureHook() then
    warn("[Spike evolved HUB V2] hookmetamethod/getnamecallmethod no disponibles: el spoof de atributos no se aplicara.")
    notifyHub("Tu executor no soporta hookmetamethod; el spoof de White Storm no funcionara.")
end

--// Eze UI
local Window = Library:window({
    name = "Spike Evolved Hub V2",
    watermark = "HIMO Spike Evolved",
    badge = "V2",
})

local MainTab = Window:Tab({ name = "Main", icon = "lucide:layout-grid", wide = true })

local CoreGroup = MainTab:Section({
    side = "left",
    name = "Core",
    icon = "lucide:zap",
})

CoreGroup:Toggle({
    name = "Infinite Stamina",
    default = false,
    Callback = function(value)
        State.infiniteStamina = value == true
        if State.infiniteStamina then
            ensureHook()
        end
    end,
})

CoreGroup:Label({ name = "Stamina 100% local cada frame (SetStaminaForTest) y stamina=1 en los remotos. El cooldown de Dive se respeta." })

CoreGroup:Toggle({
    name = "Infinite White Storm",
    default = false,
    Callback = function(value)
        local enable = value == true
        if enable then
            if not ensureHook() then
                notifyHub("hookmetamethod no disponible en este executor")
            end
            spikePayloadLogged = false
            State.infiniteWhiteStorm = true
            logRealWhiteStormState(LocalPlayer.Character)
            enableWhiteStormLocal()
        else
            State.infiniteWhiteStorm = false
            disableWhiteStormLocal()
        end
    end,
})

CoreGroup:Label({ name = "White Storm local tier 5: chispa 100% y Overdrive de 30s renovado siempre (burn infinito). Cada spike sale con power=1, super, gauge llena, sweetSpot=1 e idealSpot=true. El sub-gauge ULTRA usa el valor real del servidor." })
CoreGroup:Label({ name = "Spoof local del cliente (HUD, stats y payload). El servidor sigue mandando el estado real de la partida." })

--// Unload
local function unloadHub()
    State.infiniteStamina = false
    if State.infiniteWhiteStorm then
        State.infiniteWhiteStorm = false
        disableWhiteStormLocal()
    end
    if stepConnection then
        pcall(function()
            stepConnection:Disconnect()
        end)
    end
    if charConnection then
        pcall(function()
            charConnection:Disconnect()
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

print("[Spike evolved HUB V2] Cargado OK (Eze UI, Infinite Stamina + Infinite White Storm)")
