local _, coreNS = ...
coreNS.MaxGraphics = coreNS.MaxGraphics or {}
local NS = coreNS.MaxGraphics

NS.VERSION = "1.9.2"

-- Old standalone folder names. CurseForge packages the addon as XiusMaxGraphics.
local function AddonIsLoaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
        if ok and loaded then
            return true
        end
    end
    if IsAddOnLoaded then
        local ok, loaded = pcall(IsAddOnLoaded, name)
        if ok and loaded then
            return true
        end
    end
    return false
end

local function AddonIsEnabled(name)
    if AddonIsLoaded(name) then
        return true
    end
    local ui = _G.XiusUI
    if ui and type(ui.AddonEnabled) == "function" then
        local ok, enabled = pcall(ui.AddonEnabled, ui, name)
        if ok and enabled then
            return true
        end
    end
    return false
end

function NS.StandaloneGraphicsLoaded()
    return AddonIsLoaded("XiusMaxGraphics") or AddonIsLoaded("XiusMaxGFX")
end

function NS.StandaloneGraphicsEnabled()
    return AddonIsEnabled("XiusMaxGraphics") or AddonIsEnabled("XiusMaxGFX")
end

-- Shared ns tables keep file-scope locals low (Lua 5.1 <200 / target <140).
NS.State = NS.State or {}
NS.Fn = NS.Fn or {}
NS.Data = NS.Data or {}
NS.UI = NS.UI or {}
-- Service handles live here so Core.lua rebinding NS.State never drops them.
NS._svc = NS._svc or {}

function NS.CoreAPI()
    local core = _G.XiusCore
    if type(core) == "table" and type(core.UseService) == "function" then
        return core
    end
end

function NS.Secrets()
    local svc = NS._svc
    if svc.secrets == nil then
        local core = NS.CoreAPI()
        svc.secrets = (core and core:UseService("SecretValue")) or false
    end
    if svc.secrets then
        return svc.secrets
    end
end

function NS.CombatGate()
    local svc = NS._svc
    if svc.combat == nil then
        local core = NS.CoreAPI()
        svc.combat = (core and core:UseService("CombatGate")) or false
    end
    if svc.combat then
        return svc.combat
    end
end

-- True when a secret / inaccessible value must not be formatted or used in math.
---@secret-guard value is-secret
function NS.IsSecret(value)
    local secrets = NS.Secrets()
    if secrets then
        return secrets:IsSecret(value)
    end
    if value == nil then
        return false
    end
    local core = _G.XiusCore
    if core and core.Hidden then
        return core:Hidden(value) and true or false
    end
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if ok then
            if secret then
                return true
            end
        elseif type(secret) == "string" and string.find(secret, "secret", 1, true) then
            return true
        end
    end
    if canaccessvalue then
        local ok, can = pcall(canaccessvalue, value)
        if ok and not can then
            return true
        end
        if not ok and type(can) == "string" and string.find(can, "secret", 1, true) then
            return true
        end
    end
    return false
end

function NS.CanRead(value)
    if value == nil then
        return false
    end
    return not NS.IsSecret(value)
end

function NS.InCombat()
    local gate = NS.CombatGate()
    if gate and gate.InCombat then
        return gate:InCombat()
    end
    if type(InCombatLockdown) == "function" then
        local ok, locked = pcall(InCombatLockdown)
        if not ok or NS.IsSecret(locked) or locked then
            return true
        end
    end
    return false
end

-- Queue UI / CVar work until PLAYER_REGEN_ENABLED via XiusCore CombatGate.
function NS.DeferCombat(key, fn)
    local gate = NS.CombatGate()
    if gate and gate.Defer then
        return gate:Defer(key, fn)
    end
    if NS.InCombat() then
        return false
    end
    if type(fn) == "function" then
        pcall(fn)
    end
    return true
end

NS.Fn.IsSecret = NS.IsSecret
NS.Fn.CanRead = NS.CanRead
NS.Fn.InCombat = NS.InCombat
NS.Fn.DeferCombat = NS.DeferCombat

-- graphicsQuality CVar is 0-9; Options slider shows CVar+1 (1-10).
NS.PROFILE_QUALITY_UI = {
    potato = 1,
    low = 3,
    defaults = 5,
    balance = 7,
    ultimate = 10,
}
NS.PROFILE_QUALITY = {
    potato = 0,
    low = 2,
    defaults = 4,
    balance = 6,
    ultimate = 9,
}

-- Forever rejects out-of-bounds CVar writes and keeps the old value instead of clamping.
-- When a retail ceiling is rejected by the engine, MaxGraphics immediately falls back to these
-- measured Forever maximums so the setting still reaches Forever's true limit.
NS.FALLBACK_CVARS = {
    farclip = 7000,
    RAIDfarclip = 7000,
    horizonClip = 7000,
    RAIDhorizonClip = 7000,
    -- Keep below farclip (~36%) so Forever fallbacks never strip zone fog.
    horizonStart = 2500,
    RAIDhorizonStart = 2500,
    groundEffectDist = 300,
    RAIDgroundEffectDist = 300,
    groundEffectFade = 300,
    doodadLodScale = 100,
    terrainLodDist = 1000,
    RAIDterrainLodDist = 1000,
    entityLodDist = 100,
    RAIDentityLodDist = 100,
    shadowTextureSize = 2048,
    RAIDshadowTextureSize = 2048,
    SSAO = 3,
    RAIDSSAO = 3,
    volumeFogLevel = 3,
    RAIDVolumeFogLevel = 3,
    shadowMode = 2,
    RAIDshadowMode = 2,
    ffxAntiAliasingMode = 2,
    cameraDistanceMaxZoomFactor = 2.6,
    spellClutter = 1,
}

-- Never written by presets / feature bundles. Soft-target icons and outline mode are
-- owned by independent toggles; renderScale stays at the user's display choice.
NS.PRESET_PROTECTED_CVARS = {
    SoftTargetIconGameObject = true,
    SoftTargetIconInteract = true,
    OutlineEngineMode = true,
    RAIDOutlineEngineMode = true,
    graphicsOutlineMode = true,
    raidGraphicsOutlineMode = true,
    Outline = true,
    outlineModeShowLootEffectWhenDisabled = true,
    ShowQuestObjectHighlightEffect = true,
    renderScale = true,
    RaidRenderScale = true,
}

-- Explicitly reset bloom/post-process CVars that can clip bright outdoor zones (e.g. Mount Hyjal)
-- to yellow/green/white, without touching user display calibration (Gamma, Brightness, Contrast).
NS.SAFE_LIGHTING_RESET = {
    ffxGlow = 0,
    graphicsBloom = 0,
    raidGraphicsBloom = 0,
    bloomUserMult = 0,
    graphicsBloomUserMult = 0,
    raidGraphicsBloomUserMult = 0,
    specular = 1,
    componentSpecular = 1,
}

-- Menu rows shared by Forever (priority) and modern clients.
-- Note on Low & Potato lighting: graphicsLightMode, giQuality, specular, componentSpecular,
-- maxLightCount, and ffxGlow stay at the safe baseline (1 / 8) so interiors, caves, and night
-- zones never turn pitch black or suffer broken lighting.
NS.MENU_GRAPHICS = {
    potato = {
        graphicsShadowQuality = 0,
        graphicsLiquidDetail = 0,
        graphicsPBRLiquidDetail = 0,
        graphicsParticleDensity = 0,
        graphicsSSAO = 0,
        graphicsDepthEffects = 0,
        graphicsComputeEffects = 0,
        graphicsTextureResolution = 0,
        graphicsProjectedTextures = 0,
        graphicsSpellDensity = 0,
        graphicsLightMode = 1,
        graphicsViewDistance = 0,
        graphicsEnvironmentDetail = 0,
        graphicsGroundClutter = 0,
        raidGraphicsShadowQuality = 0,
        raidGraphicsLiquidDetail = 0,
        raidGraphicsPBRLiquidDetail = 0,
        raidGraphicsParticleDensity = 0,
        raidGraphicsSSAO = 0,
        raidGraphicsDepthEffects = 0,
        raidGraphicsComputeEffects = 0,
        raidGraphicsTextureResolution = 0,
        raidGraphicsViewDistance = 0,
        raidGraphicsEnvironmentDetail = 0,
        raidGraphicsGroundClutter = 0,
        raidGraphicsProjectedTextures = 0,
        raidGraphicsSpellDensity = 0,
        raidGraphicsLightMode = 1,
        spellClutter = 1,
        spellVisualDensityFilterSetting = 1,
        giQuality = 1,
        RAIDgiQuality = 1,
        projectedTextures = 0,
        RAIDprojectedTextures = 0,
        shadowMode = 0,
        shadowSoft = 0,
        shadowTextureSize = 1024,
        shadowNumCascades = 1,
        RAIDshadowMode = 0,
        RAIDshadowTextureSize = 1024,
        SSAO = 0,
        RAIDSSAO = 0,
        ssaoType = 0,
        waterDetail = 0,
        RAIDWaterDetail = 0,
        pbrLiquidDetail = 0,
        RAIDpbrLiquidDetail = 0,
        reflectionMode = 0,
        refraction = 0,
        RAIDrefraction = 0,
        rippleDetail = 0,
        RAIDrippleDetail = 0,
        particleDensity = 10,
        particleDetail = 0,
        particleMTDensity = 10,
        RAIDparticleDensity = 10,
        RAIDparticleMTDensity = 10,
        DepthBasedOpacity = 0,
        weatherDensity = 0,
        RAIDweatherDensity = 0,
        skyCloudLod = 0,
        volumeFog = 0,
        volumeFogLevel = 0,
        RAIDVolumeFogLevel = 0,
        sunShafts = 0,
        RAIDsunShafts = 0,
        -- horizonStart must stay below farclip or zone transitions strip atmospheric fog.
        farclip = 185,
        horizonClip = 185,
        horizonStart = 70,
        RAIDfarclip = 185,
        RAIDhorizonClip = 185,
        RAIDhorizonStart = 70,
        terrainLodDist = 50,
        terrainLodDoFDistance = 50,
        lodObjectCullDist = 15,
        RAIDterrainLodDist = 50,
        RAIDlodObjectCullDist = 15,
        groundEffectDensity = 16,
        groundEffectDist = 0,
        groundEffectFade = 15,
        RAIDgroundEffectDensity = 16,
        RAIDgroundEffectDist = 0,
        RAIDgroundEffectFade = 15,
        physicsLevel = 0,
        ffxGlow = 0,
        ResampleAlwaysSharpen = 0,
        ResampleQuality = 0,
        ResampleSharpness = 0.5,
        textureFilteringMode = 0,
        ffxAntiAliasingMode = 0,
        MSAAQuality = 0,
        VRSMode = 0,
        specular = 1,
        componentSpecular = 1,
        cameraDistanceMaxZoomFactor = 4.0,
        cameraFov = 90,
        clusteredShading = 0,
        RAIDclusteredShading = 0,
        maxLightCount = 8,
        entityLodDist = 1,
        RAIDentityLodDist = 1,
        entityShadowFadeScale = 10,
        RAIDentityShadowFadeScale = 10,
        wmoLodDist = 50,
        RAIDwmoLodDist = 50,
        doodadLodDist = 50,
        lodObjectFadeScale = 50,
        lodObjectCullSize = 30,
        lodObjectMinSize = 40,
        RAIDlodObjectCullSize = 30,
        doodadLodScale = 0,
        componentTextureLevel = 1,
        componentTexLoadLimit = 16,
        componentThread = 4,
        M2UseThreads = 1,
        bodyQuota = 100,
        worldBaseMip = 1,
        ffxDeath = 0,
    },
    low = {
        graphicsShadowQuality = 1,
        graphicsLiquidDetail = 1,
        graphicsPBRLiquidDetail = 1,
        graphicsParticleDensity = 1,
        graphicsSSAO = 0,
        graphicsDepthEffects = 1,
        graphicsComputeEffects = 0,
        graphicsTextureResolution = 1,
        graphicsProjectedTextures = 1,
        graphicsSpellDensity = 1,
        graphicsLightMode = 1,
        graphicsViewDistance = 2,
        graphicsEnvironmentDetail = 2,
        graphicsGroundClutter = 2,
        raidGraphicsShadowQuality = 1,
        raidGraphicsLiquidDetail = 1,
        raidGraphicsPBRLiquidDetail = 1,
        raidGraphicsParticleDensity = 1,
        raidGraphicsSSAO = 0,
        raidGraphicsDepthEffects = 1,
        raidGraphicsComputeEffects = 0,
        raidGraphicsTextureResolution = 1,
        raidGraphicsViewDistance = 2,
        raidGraphicsEnvironmentDetail = 2,
        raidGraphicsGroundClutter = 2,
        raidGraphicsProjectedTextures = 1,
        raidGraphicsSpellDensity = 1,
        raidGraphicsLightMode = 1,
        spellClutter = 1,
        spellVisualDensityFilterSetting = 1,
        giQuality = 1,
        RAIDgiQuality = 1,
        projectedTextures = 1,
        RAIDprojectedTextures = 1,
        shadowMode = 0,
        shadowSoft = 0,
        shadowTextureSize = 1024,
        shadowNumCascades = 1,
        RAIDshadowMode = 0,
        RAIDshadowTextureSize = 1024,
        SSAO = 0,
        RAIDSSAO = 0,
        ssaoType = 0,
        waterDetail = 1,
        RAIDWaterDetail = 1,
        pbrLiquidDetail = 1,
        RAIDpbrLiquidDetail = 1,
        reflectionMode = 0,
        refraction = 0,
        RAIDrefraction = 0,
        rippleDetail = 0,
        RAIDrippleDetail = 0,
        particleDensity = 25,
        particleDetail = 1,
        particleMTDensity = 20,
        RAIDparticleDensity = 25,
        RAIDparticleMTDensity = 20,
        DepthBasedOpacity = 0,
        weatherDensity = 1,
        RAIDweatherDensity = 1,
        skyCloudLod = 1,
        volumeFog = 0,
        volumeFogLevel = 0,
        RAIDVolumeFogLevel = 0,
        sunShafts = 0,
        RAIDsunShafts = 0,
        farclip = 1300,
        horizonClip = 1300,
        horizonStart = 500,
        RAIDfarclip = 1300,
        RAIDhorizonClip = 1300,
        RAIDhorizonStart = 500,
        terrainLodDist = 200,
        terrainLodDoFDistance = 200,
        lodObjectCullDist = 20,
        RAIDterrainLodDist = 200,
        RAIDlodObjectCullDist = 20,
        groundEffectDensity = 32,
        groundEffectDist = 60,
        groundEffectFade = 40,
        RAIDgroundEffectDensity = 32,
        RAIDgroundEffectDist = 60,
        RAIDgroundEffectFade = 40,
        physicsLevel = 1,
        ffxGlow = 0,
        ResampleAlwaysSharpen = 0,
        ResampleQuality = 1,
        ResampleSharpness = 0.5,
        textureFilteringMode = 1,
        ffxAntiAliasingMode = 0,
        MSAAQuality = 0,
        VRSMode = 0,
        specular = 1,
        componentSpecular = 1,
        cameraDistanceMaxZoomFactor = 4.0,
        cameraFov = 90,
        clusteredShading = 0,
        RAIDclusteredShading = 0,
        maxLightCount = 8,
        entityLodDist = 5,
        RAIDentityLodDist = 5,
        entityShadowFadeScale = 15,
        RAIDentityShadowFadeScale = 15,
        wmoLodDist = 200,
        RAIDwmoLodDist = 200,
        doodadLodDist = 200,
        lodObjectFadeScale = 80,
        lodObjectCullSize = 20,
        lodObjectMinSize = 20,
        RAIDlodObjectCullSize = 20,
        doodadLodScale = 50,
        componentTextureLevel = 1,
        componentTexLoadLimit = 16,
        componentThread = 4,
        M2UseThreads = 1,
        bodyQuota = 100,
        worldBaseMip = 1,
        ffxDeath = 0,
    },
    defaults = {
        graphicsShadowQuality = 2,
        graphicsLiquidDetail = 1,
        graphicsPBRLiquidDetail = 1,
        graphicsParticleDensity = 2,
        graphicsSSAO = 1,
        graphicsDepthEffects = 1,
        graphicsComputeEffects = 0,
        graphicsTextureResolution = 1,
        graphicsProjectedTextures = 1,
        graphicsSpellDensity = 1,
        graphicsLightMode = 1,
        graphicsViewDistance = 4,
        graphicsEnvironmentDetail = 4,
        graphicsGroundClutter = 4,
        raidGraphicsShadowQuality = 2,
        raidGraphicsLiquidDetail = 1,
        raidGraphicsPBRLiquidDetail = 1,
        raidGraphicsParticleDensity = 2,
        raidGraphicsSSAO = 1,
        raidGraphicsDepthEffects = 1,
        raidGraphicsComputeEffects = 0,
        raidGraphicsTextureResolution = 1,
        raidGraphicsViewDistance = 4,
        raidGraphicsEnvironmentDetail = 4,
        raidGraphicsGroundClutter = 4,
        raidGraphicsProjectedTextures = 1,
        raidGraphicsSpellDensity = 1,
        raidGraphicsLightMode = 1,
        spellClutter = 0,
        spellVisualDensityFilterSetting = 2,
        giQuality = 1,
        RAIDgiQuality = 1,
        projectedTextures = 1,
        RAIDprojectedTextures = 1,
        shadowMode = 1,
        shadowSoft = 0,
        shadowTextureSize = 1024,
        shadowNumCascades = 2,
        RAIDshadowMode = 1,
        RAIDshadowTextureSize = 1024,
        SSAO = 1,
        RAIDSSAO = 1,
        ssaoType = 1,
        waterDetail = 1,
        RAIDWaterDetail = 1,
        pbrLiquidDetail = 1,
        RAIDpbrLiquidDetail = 1,
        reflectionMode = 0,
        refraction = 1,
        RAIDrefraction = 1,
        rippleDetail = 0,
        RAIDrippleDetail = 0,
        particleDensity = 50,
        particleDetail = 1,
        particleMTDensity = 50,
        RAIDparticleDensity = 50,
        RAIDparticleMTDensity = 50,
        DepthBasedOpacity = 0,
        weatherDensity = 1,
        RAIDweatherDensity = 1,
        skyCloudLod = 2,
        volumeFog = 0,
        volumeFogLevel = 0,
        RAIDVolumeFogLevel = 0,
        sunShafts = 0,
        RAIDsunShafts = 0,
        farclip = 2600,
        horizonClip = 2600,
        horizonStart = 1000,
        RAIDfarclip = 2600,
        RAIDhorizonClip = 2600,
        RAIDhorizonStart = 1000,
        terrainLodDist = 400,
        terrainLodDoFDistance = 400,
        lodObjectCullDist = 30,
        RAIDterrainLodDist = 400,
        RAIDlodObjectCullDist = 30,
        groundEffectDensity = 64,
        groundEffectDist = 140,
        groundEffectFade = 70,
        RAIDgroundEffectDensity = 64,
        RAIDgroundEffectDist = 140,
        RAIDgroundEffectFade = 70,
        physicsLevel = 1,
        ffxGlow = 0,
        ResampleAlwaysSharpen = 0,
        ResampleQuality = 1,
        ResampleSharpness = 0.5,
        textureFilteringMode = 2,
        ffxAntiAliasingMode = 2,
        MSAAQuality = 0,
        VRSMode = 0,
        specular = 1,
        componentSpecular = 1,
        cameraDistanceMaxZoomFactor = 4.0,
        cameraFov = 90,
        clusteredShading = 0,
        RAIDclusteredShading = 0,
        maxLightCount = 8,
        entityLodDist = 5,
        RAIDentityLodDist = 5,
        entityShadowFadeScale = 20,
        RAIDentityShadowFadeScale = 20,
        wmoLodDist = 300,
        RAIDwmoLodDist = 300,
        doodadLodDist = 300,
        lodObjectFadeScale = 100,
        lodObjectCullSize = 15,
        lodObjectMinSize = 20,
        RAIDlodObjectCullSize = 15,
        doodadLodScale = 75,
        componentTextureLevel = 1,
        componentTexLoadLimit = 16,
        componentThread = 4,
        M2UseThreads = 1,
        bodyQuota = 100,
        worldBaseMip = 1,
        ffxDeath = 0,
    },
    balance = {
        graphicsShadowQuality = 3,
        graphicsLiquidDetail = 2,
        graphicsPBRLiquidDetail = 2,
        graphicsParticleDensity = 3,
        graphicsSSAO = 2,
        graphicsDepthEffects = 2,
        graphicsComputeEffects = 0,
        graphicsTextureResolution = 2,
        graphicsProjectedTextures = 1,
        graphicsSpellDensity = 1,
        graphicsLightMode = 1,
        graphicsViewDistance = 6,
        graphicsEnvironmentDetail = 6,
        graphicsGroundClutter = 6,
        raidGraphicsShadowQuality = 3,
        raidGraphicsLiquidDetail = 2,
        raidGraphicsPBRLiquidDetail = 2,
        raidGraphicsParticleDensity = 3,
        raidGraphicsSSAO = 1,
        raidGraphicsDepthEffects = 2,
        raidGraphicsComputeEffects = 0,
        raidGraphicsTextureResolution = 2,
        raidGraphicsViewDistance = 6,
        raidGraphicsEnvironmentDetail = 6,
        raidGraphicsGroundClutter = 6,
        raidGraphicsProjectedTextures = 1,
        raidGraphicsSpellDensity = 1,
        raidGraphicsLightMode = 1,
        spellClutter = 0,
        spellVisualDensityFilterSetting = 3,
        giQuality = 1,
        RAIDgiQuality = 1,
        projectedTextures = 1,
        RAIDprojectedTextures = 1,
        shadowMode = 2,
        shadowSoft = 1,
        shadowTextureSize = 1024,
        shadowNumCascades = 3,
        RAIDshadowMode = 1,
        RAIDshadowTextureSize = 1024,
        SSAO = 2,
        RAIDSSAO = 1,
        ssaoType = 1,
        waterDetail = 2,
        RAIDWaterDetail = 2,
        pbrLiquidDetail = 2,
        RAIDpbrLiquidDetail = 2,
        reflectionMode = 2,
        refraction = 1,
        RAIDrefraction = 1,
        rippleDetail = 1,
        RAIDrippleDetail = 1,
        particleDensity = 80,
        particleDetail = 2,
        particleMTDensity = 80,
        RAIDparticleDensity = 60,
        RAIDparticleMTDensity = 60,
        DepthBasedOpacity = 1,
        weatherDensity = 2,
        RAIDweatherDensity = 2,
        skyCloudLod = 3,
        volumeFog = 0,
        volumeFogLevel = 0,
        RAIDVolumeFogLevel = 0,
        sunShafts = 0,
        RAIDsunShafts = 0,
        farclip = 5000,
        horizonClip = 5000,
        horizonStart = 1800,
        RAIDfarclip = 5000,
        RAIDhorizonClip = 5000,
        RAIDhorizonStart = 1800,
        terrainLodDist = 600,
        terrainLodDoFDistance = 600,
        lodObjectCullDist = 50,
        RAIDterrainLodDist = 500,
        RAIDlodObjectCullDist = 50,
        groundEffectDensity = 128,
        groundEffectDist = 220,
        groundEffectFade = 180,
        RAIDgroundEffectDensity = 96,
        RAIDgroundEffectDist = 200,
        RAIDgroundEffectFade = 180,
        physicsLevel = 1,
        ffxGlow = 0,
        ResampleAlwaysSharpen = 1,
        ResampleQuality = 2,
        -- On Forever, ResampleSharpness is sharpening reduction (0 = sharpest, 2 = softest).
        ResampleSharpness = 0.15,
        textureFilteringMode = 4,
        ffxAntiAliasingMode = 2,
        MSAAQuality = 0,
        VRSMode = 0,
        specular = 1,
        componentSpecular = 1,
        cameraDistanceMaxZoomFactor = 4.0,
        cameraFov = 90,
        clusteredShading = 0,
        RAIDclusteredShading = 0,
        maxLightCount = 8,
        entityLodDist = 20,
        RAIDentityLodDist = 15,
        entityShadowFadeScale = 30,
        RAIDentityShadowFadeScale = 30,
        wmoLodDist = 500,
        RAIDwmoLodDist = 400,
        doodadLodDist = 500,
        lodObjectFadeScale = 120,
        lodObjectCullSize = 12,
        lodObjectMinSize = 10,
        RAIDlodObjectCullSize = 12,
        doodadLodScale = 100,
        componentTextureLevel = 0,
        componentTexLoadLimit = 32,
        componentThread = 8,
        M2UseThreads = 2,
        bodyQuota = 200,
        worldBaseMip = 0,
        ffxDeath = 0,
    },
    -- Modern / Forever Camelot: push every safe validated ceiling. renderScale is never set here.
    ultimate = {
        graphicsShadowQuality = 5,
        graphicsLiquidDetail = 3,
        graphicsPBRLiquidDetail = 3,
        graphicsParticleDensity = 5,
        graphicsSSAO = 4,
        graphicsDepthEffects = 3,
        graphicsComputeEffects = 0,
        graphicsTextureResolution = 2,
        graphicsProjectedTextures = 1,
        graphicsSpellDensity = 2,
        graphicsLightMode = 1,
        graphicsViewDistance = 9,
        graphicsEnvironmentDetail = 9,
        graphicsGroundClutter = 9,
        raidGraphicsShadowQuality = 5,
        raidGraphicsLiquidDetail = 3,
        raidGraphicsPBRLiquidDetail = 3,
        raidGraphicsParticleDensity = 5,
        raidGraphicsSSAO = 4,
        raidGraphicsDepthEffects = 3,
        raidGraphicsComputeEffects = 0,
        raidGraphicsTextureResolution = 2,
        raidGraphicsViewDistance = 9,
        raidGraphicsEnvironmentDetail = 9,
        raidGraphicsGroundClutter = 9,
        raidGraphicsProjectedTextures = 1,
        raidGraphicsSpellDensity = 2,
        raidGraphicsLightMode = 1,
        spellClutter = 0,
        spellVisualDensityFilterSetting = 4,
        giQuality = 1,
        RAIDgiQuality = 1,
        projectedTextures = 1,
        RAIDprojectedTextures = 1,
        shadowMode = 4,
        shadowSoft = 1,
        shadowTextureSize = 4096,
        shadowNumCascades = 4,
        RAIDshadowMode = 4,
        RAIDshadowTextureSize = 4096,
        SSAO = 4,
        RAIDSSAO = 4,
        ssaoType = 2,
        waterDetail = 3,
        RAIDWaterDetail = 3,
        pbrLiquidDetail = 3,
        RAIDpbrLiquidDetail = 3,
        reflectionMode = 3,
        refraction = 2,
        RAIDrefraction = 2,
        rippleDetail = 3,
        RAIDrippleDetail = 3,
        particleDensity = 100,
        particleDetail = 3,
        particleMTDensity = 100,
        RAIDparticleDensity = 100,
        RAIDparticleMTDensity = 100,
        DepthBasedOpacity = 1,
        weatherDensity = 3,
        RAIDweatherDensity = 3,
        skyCloudLod = 3,
        volumeFog = 1,
        volumeFogLevel = 3,
        RAIDVolumeFogLevel = 3,
        sunShafts = 2,
        RAIDsunShafts = 2,
        -- Keep horizonStart ~35% of farclip so flying across zones retains haze (never >= farclip).
        farclip = 10000,
        horizonClip = 10000,
        horizonStart = 2800,
        RAIDfarclip = 10000,
        RAIDhorizonClip = 10000,
        RAIDhorizonStart = 2800,
        terrainLodDist = 1500,
        terrainLodDoFDistance = 1000,
        lodObjectCullDist = 100,
        RAIDterrainLodDist = 1500,
        RAIDlodObjectCullDist = 100,
        groundEffectDensity = 256,
        groundEffectDist = 500,
        groundEffectFade = 500,
        RAIDgroundEffectDensity = 256,
        RAIDgroundEffectDist = 500,
        RAIDgroundEffectFade = 500,
        physicsLevel = 2,
        ffxGlow = 0,
        ResampleAlwaysSharpen = 1,
        ResampleQuality = 3,
        -- Forever clamps near 0.15 (0 = sharpest); keep crisp edges without ringing.
        ResampleSharpness = 0.15,
        textureFilteringMode = 5,
        ffxAntiAliasingMode = 4,
        MSAAQuality = 0,
        VRSMode = 0,
        specular = 1,
        componentSpecular = 1,
        cameraDistanceMaxZoomFactor = 4.0,
        cameraFov = 90,
        clusteredShading = 0,
        RAIDclusteredShading = 0,
        maxLightCount = 8,
        entityLodDist = 500,
        RAIDentityLodDist = 500,
        entityShadowFadeScale = 50,
        RAIDentityShadowFadeScale = 50,
        wmoLodDist = 1000,
        RAIDwmoLodDist = 1000,
        doodadLodDist = 1000,
        lodObjectFadeScale = 200,
        lodObjectCullSize = 14,
        lodObjectMinSize = 0,
        RAIDlodObjectCullSize = 14,
        doodadLodScale = 200,
        componentTextureLevel = 0,
        componentTexLoadLimit = 48,
        componentThread = 12,
        M2UseThreads = 3,
        bodyQuota = 250,
        worldBaseMip = 0,
        ffxDeath = 0,
    },
}

NS.COLOR = {
    sparkle = { 1.0, 0.88, 0.35, 1 },
}

-- World color tint overlays (MOD blend on WorldFrame, no CVars touched).
-- 0 = None / Disabled (default).
NS.TINTS = {
    [1] = { name = "Sepia", color = { 1, 0.82, 0.58 } },
    [2] = { name = "Warm", color = { 1, 0.88, 0.72 } },
    [3] = { name = "Cold", color = { 0.75, 0.88, 1 } },
    [4] = { name = "Night", color = { 0.55, 0.68, 1 } },
    [5] = { name = "Emerald", color = { 0.7, 1, 0.78 } },
    [6] = { name = "Dusk", color = { 1, 0.72, 0.88 } },
}

NS.FEATURES = {
    {
        key = "maxGrass",
        label = "Maximum grass & clutter",
        tip = "Ground clutter density and distance beyond the slider.",
        category = "world",
        ultimate = {
            graphicsGroundClutter = 9,
            raidGraphicsGroundClutter = 9,
            groundEffectDensity = 256,
            groundEffectDist = 500,
            groundEffectFade = 500,
            RAIDgroundEffectDensity = 256,
            RAIDgroundEffectDist = 500,
            RAIDgroundEffectFade = 500,
        },
        balance = {
            graphicsGroundClutter = 6,
            raidGraphicsGroundClutter = 6,
            groundEffectDensity = 128,
            groundEffectDist = 220,
            groundEffectFade = 180,
            RAIDgroundEffectDensity = 96,
            RAIDgroundEffectDist = 200,
            RAIDgroundEffectFade = 180,
        },
        low = {
            graphicsGroundClutter = 2,
            raidGraphicsGroundClutter = 2,
            groundEffectDensity = 32,
            groundEffectDist = 60,
            groundEffectFade = 40,
            RAIDgroundEffectDensity = 32,
            RAIDgroundEffectDist = 60,
            RAIDgroundEffectFade = 40,
        },
    },
    {
        key = "maxViewDistance",
        label = "Maximum view distance",
        tip = "How far terrain and objects draw.",
        category = "world",
        ultimate = {
            graphicsViewDistance = 9,
            raidGraphicsViewDistance = 9,
            farclip = 10000,
            horizonClip = 10000,
            horizonStart = 2800,
            RAIDfarclip = 10000,
            RAIDhorizonClip = 10000,
            RAIDhorizonStart = 2800,
        },
        balance = {
            graphicsViewDistance = 6,
            raidGraphicsViewDistance = 6,
            -- ~36% of farclip â€” natural haze at 4kâ€“6k view distances.
            farclip = 5000,
            horizonClip = 5000,
            horizonStart = 1800,
            RAIDfarclip = 5000,
            RAIDhorizonClip = 5000,
            RAIDhorizonStart = 1800,
        },
        low = {
            graphicsViewDistance = 2,
            raidGraphicsViewDistance = 2,
            farclip = 1300,
            horizonClip = 1300,
            horizonStart = 500,
            RAIDfarclip = 1300,
            RAIDhorizonClip = 1300,
            RAIDhorizonStart = 500,
        },
    },
    {
        key = "maxObjectDetail",
        label = "Maximum object & terrain detail",
        tip = "Terrain, building, creature, and sky LOD distances.",
        category = "world",
        ultimate = {
            graphicsEnvironmentDetail = 9,
            raidGraphicsEnvironmentDetail = 9,
            terrainLodDist = 1500,
            terrainLodDoFDistance = 1000,
            lodObjectCullDist = 100,
            entityLodDist = 500,
            wmoLodDist = 1000,
            RAIDwmoLodDist = 1000,
            doodadLodDist = 1000,
            lodObjectFadeScale = 200,
            lodObjectCullSize = 14,
            lodObjectMinSize = 0,
            RAIDlodObjectCullSize = 14,
            doodadLodScale = 200,
            skyCloudLod = 3,
            RAIDterrainLodDist = 1500,
            RAIDlodObjectCullDist = 100,
            RAIDentityLodDist = 500,
        },
        balance = {
            graphicsEnvironmentDetail = 6,
            raidGraphicsEnvironmentDetail = 6,
            terrainLodDist = 600,
            terrainLodDoFDistance = 600,
            lodObjectCullDist = 50,
            entityLodDist = 20,
            wmoLodDist = 500,
            RAIDwmoLodDist = 400,
            doodadLodDist = 500,
            lodObjectFadeScale = 120,
            lodObjectCullSize = 12,
            lodObjectMinSize = 10,
            RAIDlodObjectCullSize = 12,
            doodadLodScale = 100,
            skyCloudLod = 3,
            RAIDterrainLodDist = 500,
            RAIDlodObjectCullDist = 50,
            RAIDentityLodDist = 15,
        },
        low = {
            graphicsEnvironmentDetail = 2,
            raidGraphicsEnvironmentDetail = 2,
            terrainLodDist = 200,
            terrainLodDoFDistance = 200,
            lodObjectCullDist = 20,
            entityLodDist = 5,
            wmoLodDist = 200,
            RAIDwmoLodDist = 200,
            doodadLodDist = 200,
            lodObjectFadeScale = 80,
            lodObjectCullSize = 20,
            lodObjectMinSize = 20,
            RAIDlodObjectCullSize = 20,
            doodadLodScale = 50,
            skyCloudLod = 1,
            RAIDterrainLodDist = 200,
            RAIDlodObjectCullDist = 20,
            RAIDentityLodDist = 5,
        },
    },
    {
        key = "maxShadows",
        label = "Maximum shadows",
        tip = "Soft shadows, 4 cascades, and 4096 shadow map resolution. Heavy on FPS.",
        category = "lighting",
        ultimate = {
            shadowMode = 4,
            shadowSoft = 1,
            shadowTextureSize = 4096,
            shadowNumCascades = 4,
            graphicsShadowQuality = 5,
            raidGraphicsShadowQuality = 5,
            RAIDshadowMode = 4,
            RAIDshadowTextureSize = 4096,
            entityShadowFadeScale = 50,
            RAIDentityShadowFadeScale = 50,
        },
        balance = {
            shadowMode = 2,
            shadowSoft = 1,
            shadowTextureSize = 1024,
            shadowNumCascades = 3,
            graphicsShadowQuality = 3,
            raidGraphicsShadowQuality = 3,
            RAIDshadowMode = 1,
            RAIDshadowTextureSize = 1024,
            entityShadowFadeScale = 30,
            RAIDentityShadowFadeScale = 30,
        },
        low = {
            shadowMode = 0,
            shadowSoft = 0,
            shadowTextureSize = 1024,
            shadowNumCascades = 1,
            graphicsShadowQuality = 1,
            raidGraphicsShadowQuality = 1,
            RAIDshadowMode = 0,
            RAIDshadowTextureSize = 1024,
            entityShadowFadeScale = 15,
            RAIDentityShadowFadeScale = 15,
        },
    },
    {
        key = "maxSSAO",
        label = "Maximum SSAO / ambient occlusion",
        tip = "Contact shadows where objects meet the ground.",
        category = "lighting",
        ultimate = {
            SSAO = 4,
            ssaoType = 2,
            graphicsSSAO = 4,
            RAIDSSAO = 4,
            raidGraphicsSSAO = 4,
        },
        balance = {
            SSAO = 2,
            ssaoType = 1,
            graphicsSSAO = 2,
            RAIDSSAO = 1,
            raidGraphicsSSAO = 1,
        },
        low = {
            SSAO = 0,
            ssaoType = 0,
            graphicsSSAO = 0,
            RAIDSSAO = 0,
            raidGraphicsSSAO = 0,
        },
    },
    {
        key = "volumeFog",
        label = "Volumetric fog (on)",
        tip = "Volumetric fog for atmosphere (capped at safe lighting level).",
        category = "lighting",
        ultimate = {
            volumeFog = 1,
            volumeFogLevel = 3,
            RAIDVolumeFogLevel = 3,
        },
        balance = {
            volumeFog = 1,
            volumeFogLevel = 2,
            RAIDVolumeFogLevel = 2,
        },
        low = {
            volumeFog = 0,
            volumeFogLevel = 0,
            RAIDVolumeFogLevel = 0,
        },
    },
    {
        key = "sunShafts",
        label = "God rays / sun shafts",
        tip = "Light shafts through trees and windows. Ultimate uses the Forever max (2).",
        category = "lighting",
        ultimate = {
            sunShafts = 2,
            RAIDsunShafts = 2,
        },
        balance = {
            sunShafts = 1,
            RAIDsunShafts = 1,
        },
        low = {
            sunShafts = 0,
            RAIDsunShafts = 0,
        },
    },
    {
        key = "maxParticles",
        label = "Maximum particles & weather",
        tip = "Spell particles, weather density, physics, and depth-based transparency.",
        category = "effects",
        ultimate = {
            graphicsParticleDensity = 5,
            raidGraphicsParticleDensity = 5,
            particleDensity = 100,
            particleDetail = 3,
            particleMTDensity = 100,
            DepthBasedOpacity = 1,
            weatherDensity = 3,
            physicsLevel = 2,
            RAIDparticleDensity = 100,
            RAIDparticleMTDensity = 100,
            RAIDweatherDensity = 3,
        },
        balance = {
            graphicsParticleDensity = 3,
            raidGraphicsParticleDensity = 3,
            particleDensity = 80,
            particleDetail = 2,
            particleMTDensity = 80,
            DepthBasedOpacity = 1,
            weatherDensity = 2,
            physicsLevel = 1,
            RAIDparticleDensity = 60,
            RAIDparticleMTDensity = 60,
            RAIDweatherDensity = 2,
        },
        low = {
            graphicsParticleDensity = 1,
            raidGraphicsParticleDensity = 1,
            particleDensity = 25,
            particleDetail = 1,
            particleMTDensity = 20,
            DepthBasedOpacity = 0,
            weatherDensity = 1,
            physicsLevel = 1,
            RAIDparticleDensity = 25,
            RAIDparticleMTDensity = 20,
            RAIDweatherDensity = 1,
        },
    },
    {
        key = "maxWater",
        label = "Maximum water detail",
        tip = "Liquid detail, full scenery reflections, ripples, and refraction.",
        category = "effects",
        ultimate = {
            graphicsLiquidDetail = 3,
            raidGraphicsLiquidDetail = 3,
            graphicsPBRLiquidDetail = 3,
            raidGraphicsPBRLiquidDetail = 3,
            pbrLiquidDetail = 3,
            RAIDpbrLiquidDetail = 3,
            waterDetail = 3,
            reflectionMode = 3,
            refraction = 2,
            rippleDetail = 3,
            RAIDrippleDetail = 3,
            RAIDWaterDetail = 3,
            RAIDrefraction = 2,
        },
        balance = {
            graphicsLiquidDetail = 2,
            raidGraphicsLiquidDetail = 2,
            graphicsPBRLiquidDetail = 2,
            raidGraphicsPBRLiquidDetail = 2,
            pbrLiquidDetail = 2,
            RAIDpbrLiquidDetail = 2,
            waterDetail = 2,
            reflectionMode = 2,
            refraction = 1,
            rippleDetail = 1,
            RAIDrippleDetail = 1,
            RAIDWaterDetail = 2,
            RAIDrefraction = 1,
        },
        low = {
            graphicsLiquidDetail = 1,
            raidGraphicsLiquidDetail = 1,
            graphicsPBRLiquidDetail = 1,
            raidGraphicsPBRLiquidDetail = 1,
            pbrLiquidDetail = 1,
            RAIDpbrLiquidDetail = 1,
            waterDetail = 1,
            reflectionMode = 0,
            refraction = 0,
            rippleDetail = 0,
            RAIDrippleDetail = 0,
            RAIDWaterDetail = 1,
            RAIDrefraction = 0,
        },
    },
    {
        key = "projectedTextures",
        label = "Projected textures",
        tip = "Ground spell markers and projected textures.",
        category = "effects",
        ultimate = {
            graphicsProjectedTextures = 1,
            raidGraphicsProjectedTextures = 1,
            projectedTextures = 1,
            RAIDprojectedTextures = 1,
        },
        balance = {
            graphicsProjectedTextures = 1,
            raidGraphicsProjectedTextures = 1,
            projectedTextures = 1,
            RAIDprojectedTextures = 1,
        },
        low = {
            graphicsProjectedTextures = 1,
            raidGraphicsProjectedTextures = 1,
            projectedTextures = 1,
            RAIDprojectedTextures = 1,
        },
    },
    {
        key = "crispImage",
        label = "Crystal-clear image (no bloom + sharpen)",
        tip = "Disables bloom, keeps ResampleAlwaysSharpen on, leaves renderScale at your display setting.",
        category = "image",
        ultimate = {
            ffxGlow = 0,
            ResampleAlwaysSharpen = 1,
            ResampleQuality = 3,
            ResampleSharpness = 0.15,
            textureFilteringMode = 5,
            VRSMode = 0,
        },
        balance = {
            ffxGlow = 0,
            ResampleAlwaysSharpen = 1,
            ResampleQuality = 2,
            -- Forever clamps ResampleSharpness near 0.15 (0 = sharpest).
            ResampleSharpness = 0.15,
        },
        low = {
            ffxGlow = 0,
            ResampleAlwaysSharpen = 0,
            ResampleQuality = 1,
            ResampleSharpness = 0.5,
        },
    },
    {
        key = "extendedCamera",
        label = "Extended camera zoom",
        tip = "How far the camera can zoom out and FOV (4.0 / 90 on Forever; zero FPS cost).",
        category = "image",
        ultimate = {
            cameraDistanceMaxZoomFactor = 4.0,
            cameraFov = 90,
        },
        balance = { cameraDistanceMaxZoomFactor = 4.0 },
        low = { cameraDistanceMaxZoomFactor = 4.0 },
    },
    {
        key = "maxStreaming",
        label = "Maximum asset streaming",
        tip = "Component texture load limit, worker threads, and body quota for the modern client.",
        category = "image",
        ultimate = {
            componentTexLoadLimit = 48,
            componentThread = 12,
            M2UseThreads = 3,
            bodyQuota = 250,
        },
        balance = {
            componentTexLoadLimit = 32,
            componentThread = 8,
            M2UseThreads = 2,
            bodyQuota = 200,
        },
        low = {
            componentTexLoadLimit = 16,
            componentThread = 4,
            M2UseThreads = 1,
            bodyQuota = 100,
        },
    },
    {
        key = "colorfulDeath",
        label = "Colorful death screen",
        tip = "Keeps the world in color when you die (zero FPS cost).",
        category = "image",
        ultimate = { ffxDeath = 0 },
        balance = { ffxDeath = 0 },
        low = { ffxDeath = 0 },
    },
}

NS.RELOAD_OPTIONS = {
    showSoftTargetObjectIcons = "Show soft-target object/gather icons",
    showSoftTargetInteractIcons = "Show soft-target NPC/quest giver icons",
}

NS.FEATURE_BY_KEY = {}
NS.FEATURE_CVARS = {}
NS.SLIDER_CVARS = {}

-- Menu slider CVars (graphics* and raidGraphics*) must always be written BEFORE
-- raw engine CVars (groundEffectDensity, farclip, wmoLodDist, etc.), because
-- changing a slider CVar causes the WoW engine to overwrite its child raw CVars.
for _, menuBundle in pairs(NS.MENU_GRAPHICS) do
    for name in pairs(menuBundle) do
        if string.sub(name, 1, 8) == "graphics" or string.sub(name, 1, 12) == "raidGraphics" then
            NS.SLIDER_CVARS[name] = true
        end
    end
end

for i = 1, #NS.FEATURES do
    NS.FEATURE_BY_KEY[NS.FEATURES[i].key] = NS.FEATURES[i]
end

-- Build off bundles for defaults, low, and potato baselines.
local defaultsMenu = NS.MENU_GRAPHICS.defaults
local lowMenu = NS.MENU_GRAPHICS.low
local potatoMenu = NS.MENU_GRAPHICS.potato
for i = 1, #NS.FEATURES do
    local feature = NS.FEATURES[i]
    local off = {}
    local offLow = {}
    local offPotato = {}
    local function Collect(bundle)
        if not bundle then
            return
        end
        for name in pairs(bundle) do
            NS.FEATURE_CVARS[name] = true
            if string.sub(name, 1, 8) == "graphics" or string.sub(name, 1, 12) == "raidGraphics" then
                NS.SLIDER_CVARS[name] = true
            end
            if defaultsMenu[name] ~= nil then
                off[name] = defaultsMenu[name]
            end
            if lowMenu[name] ~= nil then
                offLow[name] = lowMenu[name]
            end
            if potatoMenu[name] ~= nil then
                offPotato[name] = potatoMenu[name]
            end
        end
    end
    Collect(feature.ultimate)
    Collect(feature.balance)
    Collect(feature.low)
    feature.off = off
    feature.offByBase = {
        defaults = off,
        low = offLow,
        potato = offPotato,
    }
    feature.potato = offPotato
end

-- These rows are the effect itself. OFF means off, not the Defaults level.
NS._featureOff = NS._featureOff or {}
NS._featureOff.volumeFog = {
    volumeFog = 0,
    volumeFogLevel = 0,
    RAIDVolumeFogLevel = 0,
}
NS.FEATURE_BY_KEY.volumeFog.off = NS._featureOff.volumeFog
NS.FEATURE_BY_KEY.volumeFog.offByBase = {
    defaults = NS._featureOff.volumeFog,
    low = NS._featureOff.volumeFog,
    potato = NS._featureOff.volumeFog,
}

NS._featureOff.sunShafts = {
    sunShafts = 0,
    RAIDsunShafts = 0,
}
NS.FEATURE_BY_KEY.sunShafts.off = NS._featureOff.sunShafts
NS.FEATURE_BY_KEY.sunShafts.offByBase = {
    defaults = NS._featureOff.sunShafts,
    low = NS._featureOff.sunShafts,
    potato = NS._featureOff.sunShafts,
}

NS._featureOff.projectedTextures = {
    graphicsProjectedTextures = 0,
    raidGraphicsProjectedTextures = 0,
    projectedTextures = 0,
    RAIDprojectedTextures = 0,
}
NS.FEATURE_BY_KEY.projectedTextures.off = NS._featureOff.projectedTextures
NS.FEATURE_BY_KEY.projectedTextures.offByBase = {
    defaults = NS._featureOff.projectedTextures,
    low = NS._featureOff.projectedTextures,
    potato = NS._featureOff.projectedTextures,
}

local featureOff = NS._featureOff

featureOff.extendedCamera = {
    cameraDistanceMaxZoomFactor = 1.9,
    cameraFov = 90,
}
NS.FEATURE_BY_KEY.extendedCamera.off = featureOff.extendedCamera
NS.FEATURE_BY_KEY.extendedCamera.offByBase = {
    defaults = featureOff.extendedCamera,
    low = featureOff.extendedCamera,
    potato = featureOff.extendedCamera,
}

featureOff.colorfulDeath = {
    ffxDeath = 1,
}
NS.FEATURE_BY_KEY.colorfulDeath.off = featureOff.colorfulDeath
NS.FEATURE_BY_KEY.colorfulDeath.offByBase = {
    defaults = featureOff.colorfulDeath,
    low = featureOff.colorfulDeath,
    potato = featureOff.colorfulDeath,
}

featureOff.maxStreaming = {
    componentTexLoadLimit = 16,
    componentThread = 4,
    M2UseThreads = 1,
    bodyQuota = 100,
}
NS.FEATURE_BY_KEY.maxStreaming.off = featureOff.maxStreaming
NS.FEATURE_BY_KEY.maxStreaming.offByBase = {
    defaults = featureOff.maxStreaming,
    low = featureOff.maxStreaming,
    potato = featureOff.maxStreaming,
}

-- Zero-FPS-cost quality-of-life features that stay MAX across every preset.
NS.ALWAYS_MAX_FEATURES = {
    extendedCamera = true,
    colorfulDeath = true,
}

NS.LOW_OFF_FEATURES = {
    maxSSAO = true,
    volumeFog = true,
    sunShafts = true,
    crispImage = true,
    maxStreaming = true,
}

NS.VALID_PROFILES = {
    ultimate = true,
    balance = true,
    defaults = true,
    low = true,
    potato = true,
    custom = true,
}

NS.VALID_BASE_PROFILES = {
    ultimate = true,
    balance = true,
    defaults = true,
    low = true,
    potato = true,
}

NS.DEFAULTS = {
    enabled = true,
    protect = false,
    profile = "ultimate",
    baseProfile = "ultimate",
    intensity = {},
    customCVars = {},
    -- Pre-addon live engine snapshot. Captured once before first apply and
    -- restored when Max Graphics is turned off so XiusCore toggles stay clean.
    engineBackup = {},
    tint = 0,
    tintStrength = 50,
    questItemSparkles = true,
    herbSparkles = true,
    oreSparkles = true,
    questObjectSparkles = false,
    showSoftTargetObjectIcons = false,
    showSoftTargetInteractIcons = false,
    chatMessages = true,
}

for i = 1, #NS.FEATURES do
    local key = NS.FEATURES[i].key
    NS.DEFAULTS[key] = true
    NS.DEFAULTS.intensity[key] = "ultimate"
end

local function CopyTableDeep(src, seen)
    if type(src) ~= "table" then
        return src
    end
    seen = seen or {}
    if seen[src] then
        return seen[src]
    end
    local copy = {}
    seen[src] = copy
    for k, v in pairs(src) do
        copy[k] = CopyTableDeep(v, seen)
    end
    return copy
end

function NS.InitDB()
    if type(XiusCoreDB) ~= "table" then
        XiusCoreDB = {}
    end
    -- One-time migration from legacy standalone XiusMaxGraphicsDB or XiusUIDB.graphics
    -- into XiusCoreDB.maxGraphics when not yet initialized.
    if type(XiusCoreDB.maxGraphics) ~= "table" or next(XiusCoreDB.maxGraphics) == nil then
        local legacy = type(_G.XiusMaxGraphicsDB) == "table" and next(_G.XiusMaxGraphicsDB) ~= nil and _G.XiusMaxGraphicsDB or nil
        if not legacy and type(XiusUIDB) == "table" and type(XiusUIDB.graphics) == "table" and next(XiusUIDB.graphics) ~= nil then
            legacy = XiusUIDB.graphics
        end
        if legacy then
            XiusCoreDB.maxGraphics = CopyTableDeep(legacy)
        elseif type(XiusCoreDB.maxGraphics) ~= "table" then
            XiusCoreDB.maxGraphics = {}
        end
    end
    local db = XiusCoreDB.maxGraphics
    if type(XiusUIDB) == "table" and not NS.StandaloneGraphicsLoaded() then
        XiusUIDB.graphics = db
    end
    for k, v in pairs(NS.DEFAULTS) do
        if db[k] == nil then
            if type(v) == "table" then
                local copy = {}
                for ck, cv in pairs(v) do
                    copy[ck] = cv
                end
                db[k] = copy
            else
                db[k] = v
            end
        end
    end
    if type(db.intensity) ~= "table" then
        db.intensity = {}
    end
    if type(db.customCVars) ~= "table" then
        db.customCVars = {}
    end
    if type(db.engineBackup) ~= "table" then
        db.engineBackup = {}
    end
    -- Drop illegal custom override entries so XiusCore sliders stay in sync.
    do
        local lighting = NS.SAFE_LIGHTING_RESET
        local protected = NS.PRESET_PROTECTED_CVARS
        for name, value in pairs(db.customCVars) do
            if type(name) ~= "string" or name == "" or tonumber(value) == nil
                or (lighting and lighting[name] ~= nil)
                or (protected and protected[name]) then
                db.customCVars[name] = nil
            end
        end
    end
    if not NS.VALID_PROFILES[db.profile] then
        db.profile = "ultimate"
    end
    if not NS.VALID_BASE_PROFILES[db.baseProfile] then
        if NS.VALID_BASE_PROFILES[db.profile] then
            db.baseProfile = db.profile
        else
            db.baseProfile = "ultimate"
        end
    end
    local defaultIntensity = "ultimate"
    if db.profile == "balance" or db.baseProfile == "balance" then
        defaultIntensity = "balance"
    elseif db.profile == "low" or db.baseProfile == "low" then
        defaultIntensity = "low"
    end
    -- Merge only missing keys. Never force-overwrite saved feature toggles on login
    -- (SetProfile owns full preset matrices; InitDB must stay non-destructive).
    for i = 1, #NS.FEATURES do
        local key = NS.FEATURES[i].key
        if db[key] == nil then
            if db.profile == "potato" then
                db[key] = false
            elseif db.profile == "defaults" then
                db[key] = key == "projectedTextures"
            elseif db.profile == "low" then
                db[key] = not (NS.LOW_OFF_FEATURES and NS.LOW_OFF_FEATURES[key])
            elseif db.profile == "balance" and (key == "volumeFog" or key == "sunShafts" or key == "maxStreaming") then
                db[key] = false
            else
                db[key] = true
            end
        else
            db[key] = db[key] and true or false
        end
        local intensity = db.intensity[key]
        if intensity ~= "ultimate" and intensity ~= "balance" and intensity ~= "low" and intensity ~= "off" then
            if db[key] then
                db.intensity[key] = defaultIntensity
            else
                db.intensity[key] = "off"
            end
        end
        if NS.ALWAYS_MAX_FEATURES and NS.ALWAYS_MAX_FEATURES[key] and db.profile ~= "custom" then
            db[key] = true
            db.intensity[key] = "ultimate"
        end
    end
    if db.profile == "defaults" and db.projectedTextures == nil then
        db.projectedTextures = true
        db.intensity.projectedTextures = "ultimate"
    end
    local tint = tonumber(db.tint) or 0
    tint = math.floor(tint + 0.5)
    if tint < 0 or tint > #NS.TINTS then
        tint = 0
    end
    db.tint = tint
    local tintStrength = tonumber(db.tintStrength)
    if tintStrength == nil then
        tintStrength = 50
    end
    tintStrength = math.max(0, math.min(100, math.floor(tintStrength / 5 + 0.5) * 5))
    db.tintStrength = tintStrength
    db.enabled = db.enabled ~= false
    db.protect = db.protect and true or false
    db.questItemSparkles = db.questItemSparkles ~= false
    db.herbSparkles = db.herbSparkles ~= false
    db.oreSparkles = db.oreSparkles ~= false
    db.questObjectSparkles = db.questObjectSparkles and true or false
    db.showSoftTargetObjectIcons = db.showSoftTargetObjectIcons and true or false
    db.showSoftTargetInteractIcons = db.showSoftTargetInteractIcons and true or false
    db.chatMessages = db.chatMessages ~= false
    NS.db = db
    -- Keep XiusCoreDB.maxGraphics and the XiusCore profile mirror identical.
    if type(XiusCoreDB) == "table" then
        XiusCoreDB.maxGraphics = db
    end
    if type(XiusUIDB) == "table" and not NS.StandaloneGraphicsLoaded() then
        XiusUIDB.graphics = db
    end
end

function NS.Print(msg)
    if NS.db and NS.db.chatMessages == false then
        return
    end
    print("|cffFFD100[Xius Max Graphics]|r " .. tostring(msg))
end

function NS.GetFeatureOffBundle(feature)
    if not feature then
        return nil
    end
    local base = NS.db and NS.db.baseProfile
    if feature.offByBase and base and feature.offByBase[base] then
        return feature.offByBase[base]
    end
    return feature.off
end

function NS.GetFeatureIntensity(key)
    local db = NS.db
    if not db or not db[key] then
        return "off"
    end
    if db.profile ~= "custom" and NS.ALWAYS_MAX_FEATURES and NS.ALWAYS_MAX_FEATURES[key] then
        return "ultimate"
    end
    if db.profile == "ultimate" or db.profile == "balance" then
        return db.profile
    end
    if db.profile == "potato" then
        return "off"
    end
    if db.profile == "defaults" then
        if key == "projectedTextures" then
            return "ultimate"
        end
        return "off"
    end
    if db.profile == "low" then
        if key == "projectedTextures" then
            return "ultimate"
        end
        if NS.LOW_OFF_FEATURES and NS.LOW_OFF_FEATURES[key] then
            return "off"
        end
        return "low"
    end
    local intensity = db.intensity and db.intensity[key]
    if intensity == "off" then
        return "off"
    end
    if intensity == "ultimate" or intensity == "balance" or intensity == "low" then
        return intensity
    end
    if db.baseProfile == "balance" then
        return "balance"
    elseif db.baseProfile == "low" then
        return "low"
    end
    return "ultimate"
end

function NS.ProfileDisplayName(profile)
    profile = profile or (NS.db and NS.db.profile) or "custom"
    if profile == "ultimate" then
        return "ULTIMATE"
    elseif profile == "balance" then
        return "BALANCE"
    elseif profile == "defaults" then
        return "DEFAULTS"
    elseif profile == "low" then
        return "LOW"
    elseif profile == "potato" then
        return "POTATO"
    elseif profile == "custom" then
        return "CUSTOM"
    end
    return string.upper(tostring(profile))
end

function NS.PresetChatName(profile)
    profile = profile or (NS.db and NS.db.profile) or "custom"
    if profile == "ultimate" then
        return "Ultimate"
    elseif profile == "balance" then
        return "Balance"
    elseif profile == "defaults" then
        return "Defaults"
    elseif profile == "low" then
        return "Low"
    elseif profile == "potato" then
        return "Potato"
    end
    return NS.ProfileDisplayName(profile)
end


--[[
    Fog / view-distance preset helpers.
    When horizonStart >= farclip, zone transitions disable horizon fog blending
    and distant terrain washes out. Keep horizonStart strictly below farclip.
]]

NS.Fog = NS.Fog or {}
local Fog = NS.Fog

-- Cap horizon fog start at this fraction of farclip (never reach equality).
Fog.MAX_RATIO = 0.40
-- Minimum gap between farclip and horizonStart (yards).
Fog.MIN_GAP = 40
-- Debounce for ZONE_CHANGED_NEW_AREA fog re-sync (seconds).
Fog.ZONE_DEBOUNCE = 0.25

Fog.NAMES = Fog.NAMES or {
    "farclip",
    "RAIDfarclip",
    "horizonClip",
    "RAIDhorizonClip",
    "horizonStart",
    "RAIDhorizonStart",
}

Fog.START_NAMES = Fog.START_NAMES or {
    horizonStart = "farclip",
    RAIDhorizonStart = "RAIDfarclip",
}

-- horizonStart must stay below farclip so WoW keeps atmospheric haze.
function NS.SafeHorizonStart(farclip, horizonStart)
    farclip = tonumber(farclip)
    horizonStart = tonumber(horizonStart)
    if not farclip or farclip <= 0 then
        return horizonStart
    end
    if not horizonStart then
        return nil
    end
    local gap = Fog.MIN_GAP
    local ratioCap = farclip * (Fog.MAX_RATIO or 0.40)
    local gapCap = farclip - gap
    if gapCap < gap then
        gapCap = farclip * 0.5
    end
    local maxStart = ratioCap
    if gapCap < maxStart then
        maxStart = gapCap
    end
    if maxStart < 1 then
        maxStart = 1
    end
    if horizonStart > maxStart then
        return math.floor(maxStart + 0.5)
    end
    return horizonStart
end

-- Clamp a single fog-related write against its companion farclip (live or provided).
function NS.SanitizeFogCVar(name, value, farclipHint)
    if type(name) ~= "string" then
        return value
    end
    local companion = Fog.START_NAMES[name]
    if not companion then
        return value
    end
    local farclip = tonumber(farclipHint)
    if not farclip and NS.GetCVarNumber then
        farclip = NS.GetCVarNumber(companion, nil)
    end
    if not farclip then
        local menu = NS.MENU_GRAPHICS
        local db = NS.db
        local row = menu and db and (menu[db.profile] or menu[db.baseProfile] or menu.ultimate)
        farclip = row and tonumber(row[companion])
    end
    local safe = NS.SafeHorizonStart(farclip, value)
    if safe == nil then
        return value
    end
    return safe
end

-- Rewrite horizonStart / RAIDhorizonStart inside a preset or feature bundle table.
function NS.SanitizeFogBundle(bundle)
    if type(bundle) ~= "table" then
        return bundle
    end
    if bundle.horizonStart ~= nil and bundle.farclip ~= nil then
        bundle.horizonStart = NS.SafeHorizonStart(bundle.farclip, bundle.horizonStart)
    end
    if bundle.RAIDhorizonStart ~= nil then
        local raidFar = bundle.RAIDfarclip or bundle.farclip
        bundle.RAIDhorizonStart = NS.SafeHorizonStart(raidFar, bundle.RAIDhorizonStart)
    end
    return bundle
end

function NS.SanitizeAllFogPresets()
    local menus = NS.MENU_GRAPHICS
    if type(menus) == "table" then
        for _, bundle in pairs(menus) do
            NS.SanitizeFogBundle(bundle)
        end
    end
    local features = NS.FEATURES
    if type(features) == "table" then
        for i = 1, #features do
            local feature = features[i]
            if feature then
                NS.SanitizeFogBundle(feature.ultimate)
                NS.SanitizeFogBundle(feature.balance)
                NS.SanitizeFogBundle(feature.low)
                NS.SanitizeFogBundle(feature.off)
                if type(feature.offByBase) == "table" then
                    for _, bundle in pairs(feature.offByBase) do
                        NS.SanitizeFogBundle(bundle)
                    end
                end
            end
        end
    end
    if type(NS.FALLBACK_CVARS) == "table" then
        NS.SanitizeFogBundle(NS.FALLBACK_CVARS)
    end
end

local function CopyFogFields(dst, src)
    if type(src) ~= "table" then
        return
    end
    local names = Fog.NAMES
    for i = 1, #names do
        local key = names[i]
        if src[key] ~= nil then
            dst[key] = src[key]
        end
    end
end

-- Active preset / feature targets for farclip + horizon fog CVars.
function NS.GetActiveFogTargets()
    local db = NS.db
    local out = {}
    if not db then
        return out
    end
    local menus = NS.MENU_GRAPHICS
    local profile = db.profile
    local baseName = db.baseProfile
    if profile == "custom" then
        baseName = (NS.VALID_BASE_PROFILES and NS.VALID_BASE_PROFILES[baseName] and baseName) or "ultimate"
        CopyFogFields(out, menus and menus[baseName])
        if type(db.customCVars) == "table" then
            CopyFogFields(out, db.customCVars)
        end
    else
        CopyFogFields(out, menus and (menus[profile] or menus.ultimate))
    end
    if NS.GetFeatureIntensity and NS.FEATURE_BY_KEY then
        local feature = NS.FEATURE_BY_KEY.maxViewDistance
        local intensity = NS.GetFeatureIntensity("maxViewDistance")
        if feature and intensity and intensity ~= "off" then
            local bundle = feature[intensity] or feature.ultimate
            CopyFogFields(out, bundle)
        elseif feature and intensity == "off" then
            local offBundle = (NS.GetFeatureOffBundle and NS.GetFeatureOffBundle(feature)) or feature.off
            CopyFogFields(out, offBundle)
        end
    end
    NS.SanitizeFogBundle(out)
    return out
end

-- True when any fog CVar name is in this set (for CVAR_UPDATE hooks if needed).
function NS.IsFogDistanceCVar(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    local names = Fog.NAMES
    for i = 1, #names do
        if names[i] == name then
            return true
        end
    end
    local lower = string.lower(name)
    for i = 1, #names do
        if string.lower(names[i]) == lower then
            return true
        end
    end
    return false
end

-- Clamp Config.lua preset tables as soon as this file loads.
NS.SanitizeAllFogPresets()
