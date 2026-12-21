package.path = table.concat({
    "mod0/ue4ss/PalFactionTerritory0/Scripts/?.lua",
    package.path,
}, ";")

local Registry = require("pwft.registry")
local Progression = require("pwft.faction_progression")
local StrategicWorld = require("pwft.strategic_world")
local UniquePalCampaign = require("pwft.unique_pal_campaign")
local UniquePalBossProviderBus =
    require("pwft.unique_pal_boss_provider_bus")
local UniquePalBossNativeProduction =
    require("pwft.unique_pal_boss_native_production")

local world_pack = require("pwft_b7_unique_pals.strategic_world")
local campaign_pack =
    require("pwft_b7_unique_pals.unique_pal_campaign")
local native_bindings =
    require("pwft_b7_unique_pals.native_bindings")

local function valid_object(name)
    local object = { name = name, destroyed = false }
    function object:IsValid()
        return self.destroyed ~= true
    end
    function object:GetFullName()
        return self.name
    end
    function object:K2_DestroyActor()
        self.destroyCalls = (self.destroyCalls or 0) + 1
        self.destroyed = true
    end
    return object
end

local function character(name, id, flag, spawn_type, is_pal)
    local actor = valid_object(name)
    local individual = valid_object("Individual")
    function individual:GetCharacterID() return id end
    function individual:GetSpawnedCharacterType() return spawn_type end
    local component = valid_object("Component")
    component.IndividualParameter = individual
    actor.CharacterParameterComponent = component
    local static = valid_object("Static")
    static.IsPal = is_pal ~= false
    if flag then static[flag] = true end
    actor.StaticCharacterParameterComponent = static
    return actor
end

local function guid(seed)
    return {
        A = seed,
        B = seed + 1,
        C = seed + 2,
        D = seed + 3,
    }
end

local function create_runtime(options)
    options = options or {}
    local progression = Progression.create(Registry.progression)
    local world = StrategicWorld.create(progression)
    assert(world:register_pack(world_pack).ok)
    local bus
    local campaign = UniquePalCampaign.create(
        progression,
        world,
        {
            playerId = "local-player",
            onChange = function(event)
                if bus ~= nil then
                    bus:handle_campaign_event(event)
                end
            end,
        }
    )
    assert(campaign:register_pack(campaign_pack).ok)
    bus = UniquePalBossProviderBus.create(campaign)

    local hooks = {}
    local logs = {}
    local notifications = {}
    local spawn_count = 0
    local actors = {}
    local handles = {}
    local scheduled_callbacks = {}
    local synchronous_initialization_result
    local service
    service = UniquePalBossNativeProduction.create(
        bus,
        campaign,
        {
            enabled = true,
            automaticSchedulerEnabled = false,
            tickIntervalMs = 60000,
            spawnResolveDelaysMs = { 1, 2 },
            spawnOffset = { X = 1200, Y = 0, Z = 80 },
            buildId = "24575825",
            providerId =
                "pwft.native.unique-pal-boss.production",
            authoritySource =
                "pwft.native.unique-pal-boss.authority",
            playerId = "local-player",
        },
        {
            logger = function(message) logs[#logs + 1] = message end,
            adapters = {
                registerHook = function(path, first, second)
                    hooks[path] = { first = first, second = second }
                    return #hooks + 1, #hooks + 2
                end,
                schedule = function(_, callback)
                    if options.deferScheduled == true then
                        scheduled_callbacks[#scheduled_callbacks + 1] =
                            callback
                    else
                        callback()
                    end
                    return true
                end,
                runInGameThread = function(callback)
                    callback()
                    return true
                end,
                notify = function(message)
                    notifications[#notifications + 1] = message
                    return true
                end,
                spawnBoss = function(binding)
                    if options.spawnBlocked == true then
                        return nil, "spec-native-context-not-ready"
                    end
                    spawn_count = spawn_count + 1
                    local actor = valid_object(
                        binding.expectedActorClassKey
                            .. " Actor_" .. tostring(spawn_count)
                    )
                    if options.synchronousInitializeOnSpawn == true then
                        local individual = valid_object(
                            "SynchronousUniquePalIndividual"
                        )
                        function individual:GetCharacterID()
                            -- UE4SS returns an opaque FName userdata on the
                            -- live Build 24575825 hook, not a Lua string.
                            return {}
                        end
                        function individual:GetSpawnedCharacterType()
                            return 2
                        end
                        local component = valid_object(
                            "SynchronousUniquePalComponent"
                        )
                        component.IndividualParameter = individual
                        actor.CharacterParameterComponent = component
                        actor.StaticCharacterParameterComponent =
                            valid_object("SynchronousUniquePalStatic")
                        actor.StaticCharacterParameterComponent.IsPal = true
                        actor.StaticCharacterParameterComponent
                            .IsBoss_Database = true
                        synchronous_initialization_result = service
                            :observe_initialized_character(actor, component)
                        assert(synchronous_initialization_result.ok)
                        assert(actor.destroyed == false)
                    end
                    local handle = valid_object(
                        "Handle_" .. tostring(spawn_count)
                    )
                    handle.actor = actor
                    handle.individualId = {
                        PlayerUId = guid(spawn_count),
                        InstanceId = guid(spawn_count + 100),
                    }
                    function handle:GetIndividualID()
                        return self.individualId
                    end
                    function handle:TryGetIndividualActor()
                        return self.actor
                    end
                    actors[binding.uniquePalId] = actor
                    handles[binding.uniquePalId] = handle
                    return handle
                end,
                resolveActor = function(handle)
                    return handle.actor
                end,
                applyBalance = function(_, balance)
                    assert(balance.profileId == "raid-slab")
                    assert(balance.level == 80)
                    assert(balance.healthMultiplier == 12)
                    assert(balance.damageMultiplier == 2.5)
                    assert(balance.captureAllowed == true)
                    return true, "spec-balance-readback"
                end,
                captureBoss = function()
                    return true
                end,
                weakenBoss = function(actor, binding)
                    assert(actor ~= nil)
                    assert(binding.uniquePalId ~= nil)
                    return true, "spec-current-hp-one"
                end,
            },
        }
    )
    local activated = service:activate(native_bindings)
    assert(activated.ok, tostring(activated.reason))
    assert(activated.bindingCount == 5)
    return {
        progression = progression,
        world = world,
        campaign = campaign,
        bus = bus,
        service = service,
        hooks = hooks,
        logs = logs,
        notifications = notifications,
        actors = actors,
        handles = handles,
        synchronousInitializationResult = function()
            return synchronous_initialization_result
        end,
        flushScheduled = function()
            local safety = 0
            while #scheduled_callbacks > 0 do
                safety = safety + 1
                assert(safety < 100,
                    "scheduled callback loop did not settle")
                local callback = table.remove(scheduled_callbacks, 1)
                callback()
            end
        end,
    }
end

-- Exercise the server callback with no new configuration fields.
local outside = create_runtime()
local ready_hook = outside.hooks[
    "/Script/Pal.PalCharacterParameterComponent:OnInitializedCharacter"
].first
local outsiders = {
    character("BP_ElecPanda_Gym_C Tower", "GYM_ElecPanda", "IsTowerBoss_Database"),
    character("BP_SheepBall_BOSS_C Wild", "BOSS_SheepBall", "IsBoss_Database"),
    character("BP_Quest_C Quest", "QuestBoss", nil, 7),
    character("BP_OtherMod_C DigimonFixture", "ModBoss", nil, 2),
    character("BP_Raid_C Raid", "Raid", "IsRaidBoss_Database"),
    character("BP_Predator_C Predator", "Predator", "IsPredatorBoss_Database"),
    character("BP_Unknown_C", nil, "IsBoss_Database"),
}
-- All five event species can independently spawn outside the campaign.
for _, binding in ipairs(native_bindings.bindings) do
    table.insert(outsiders, character(
        binding.expectedActorClassKey .. " External",
        binding.bossCharacterId, "IsBoss_Database"
    ))
end
for _, actor in ipairs(outsiders) do
    ready_hook(actor.CharacterParameterComponent, actor)
    assert(not actor.destroyCalls, "destroyed external Boss: " .. actor.name)
    assert(not outside.service:observe_capture(actor).ok)
    assert(not outside.service:observe_death(actor).ok)
end
local outside_status = outside.service:status()
assert(outside_status.preservedBossCount == #outsiders)
assert(outside_status.suppressedBossCount == 0)
assert(outside_status.activeRecordCount == 0)
assert(outside_status.onlyActiveUniqueBossesAllowed == false)
assert(table.concat(outside.logs, "\n"):match("BOSS_PRESERVED [^\n]*BP_ElecPanda_Gym_C"))
for _, actor in ipairs({
    character("Ordinary", "SheepBall", nil, 1),
    character("NPC", "NPC", "IsBoss_Database", 2, false),
    character("Player", "Player", nil, 7, false),
    valid_object("ParametersNotReady"),
}) do
    ready_hook(actor.CharacterParameterComponent, actor)
    assert(not actor.destroyCalls)
end
assert(outside.service:status().preservedBossCount == #outsiders)
assert(outside.service:unbind_world("outside-test").ok)
ready_hook(outsiders[1].CharacterParameterComponent, outsiders[1])
assert(outside.service:status().preservedBossCount == #outsiders)
for _, actor in ipairs(outsiders) do assert(not actor.destroyCalls) end

local synchronous_runtime = create_runtime({
    synchronousInitializeOnSpawn = true,
})
assert(synchronous_runtime.service:force_open(
    "pwft.unique.anubis"
).ok)
local synchronous_observation =
    synchronous_runtime:synchronousInitializationResult()
-- SpawnNPCForServer has not returned a handle yet. The early observation
-- must neither assume ownership nor kill the pending Boss.
assert(synchronous_observation.preserved and not synchronous_observation.uniquePalId)
assert(synchronous_runtime.service:status().spawnConfirmedCount == 1)
local anubis = synchronous_runtime.actors["pwft.unique.anubis"]
local resolved = synchronous_runtime.service:observe_initialized_character(anubis)
assert(resolved.uniquePalId == "pwft.unique.anubis")
assert(synchronous_runtime.service:status().allowedUniqueBossCount == 1)

local capture_runtime = create_runtime()
local capture_service = capture_runtime.service
local capture_opened = capture_service:force_open(
    "pwft.unique.anubis"
)
assert(capture_opened.ok, tostring(capture_opened.reason))
assert(capture_runtime.campaign:campaign_status(
    "pwft.unique.anubis"
).phase == "open")
assert(capture_service:status().spawnConfirmedCount == 1)
assert(capture_service:status().activeRecordCount == 1)
assert(capture_service:status().hooksRegistered == true)
assert(capture_service:status().hookCount == 3)
assert(capture_runtime.bus:status().activeBindingCount == 5)
assert(capture_runtime.bus:boss_spawn_policy("Anubis").ok)
assert(capture_runtime.bus:boss_spawn_policy("SheepBall").suppressNativeBossSpawn == false)
local captured = capture_service:capture_active(
    "pwft.unique.anubis"
)
assert(captured.ok and captured.reason
    == "unique-pal-captured-by-player")
assert(capture_runtime.world:unique_pal_status(
    "pwft.unique.anubis"
).owner.kind == "player")
assert(capture_service:status().captureConfirmedCount == 1)
assert(not capture_runtime.actors["pwft.unique.anubis"].destroyCalls)

local defeat_runtime = create_runtime()
assert(defeat_runtime.service:force_open(
    "pwft.unique.anubis"
).ok)
local weakened = defeat_runtime.service:weaken_active(
    "pwft.unique.anubis"
)
assert(weakened.ok and weakened.currentHp == 1)
local defeated = defeat_runtime.service:observe_death(
    defeat_runtime.actors["pwft.unique.anubis"]
)
assert(defeated.ok and defeated.reason
    == "unique-pal-boss-defeated-without-ownership-transfer")
assert(defeat_runtime.world:unique_pal_status(
    "pwft.unique.anubis"
).owner.kind == "wild")
assert(defeat_runtime.service:status().defeatConfirmedCount == 1)
assert(not defeat_runtime.actors["pwft.unique.anubis"].destroyCalls)

-- Even a name collision during spawn cannot bind an external actor.
local pending = create_runtime({ deferScheduled = true })
local id = "pwft.unique.anubis"
assert(pending.service:force_open(id).ok)
local own = pending.actors[id]
local twin = character(own.name, "Boss_Anubis", "IsBoss_Database")
function own:GetAddress() return 123 end
function twin:GetAddress() return 456 end
assert(pending.service:observe_initialized_character(twin).preserved)
pending.flushScheduled()
assert(pending.service:observe_initialized_character(twin).preserved)
assert(not pending.service:observe_death(twin).ok)
assert(not pending.service:observe_capture(twin).ok)
assert(pending.campaign:campaign_status(id).phase == "open")
assert(pending.service:spawn_suppression_probe("BOSS_SheepBall").ok)
assert(pending.service:status().spawnRequestCount == 1)
assert(pending.service:force_timeout(id).ok)
assert(own.destroyCalls == 1 and not twin.destroyCalls)
assert(pending.service:unbind_world("already-closed").ok)
assert(own.destroyCalls == 1 and not twin.destroyCalls)

-- A second UE4SS wrapper with the same live address can still settle it.
local wrappers = create_runtime()
assert(wrappers.service:force_open(id).ok)
local second = valid_object("OtherWrapper")
function second:GetAddress() return 789 end
wrappers.actors[id].GetAddress = second.GetAddress
assert(wrappers.service:observe_death(second).ok)

-- Unload cannot switch to a different actor after the original went away.
local replaced = create_runtime()
assert(replaced.service:force_open(id).ok)
replaced.actors[id].destroyed = true
replaced.handles[id].actor = twin
assert(replaced.service:unbind_world("replaced").ok)
assert(not twin.destroyCalls)

-- An unexpected class returned before resolution is left alone, including
-- when a delayed callback runs after unload.
for _, before_unload in ipairs({ true, false }) do
    local mismatched = create_runtime({ deferScheduled = true })
    assert(mismatched.service:force_open(id).ok)
    mismatched.handles[id].actor = outsiders[1]
    if before_unload then mismatched.flushScheduled() end
    assert(mismatched.service:unbind_world("mismatched").ok)
    mismatched.flushScheduled()
    assert(not outsiders[1].destroyCalls)
    assert(mismatched.service:status().spawnConfirmedCount == 0)
end

local timeout_runtime = create_runtime()
assert(timeout_runtime.service:force_open(
    "pwft.unique.anubis"
).ok)
local timed_out = timeout_runtime.service:force_timeout(
    "pwft.unique.anubis"
)
assert(timed_out.ok, tostring(timed_out.reason))
assert(timeout_runtime.world:unique_pal_status(
    "pwft.unique.anubis"
).owner.kind == "faction")
assert(timeout_runtime.service:status().timeoutConfirmedCount == 1)
assert(timeout_runtime.service:status().cleanupCount == 1,
    string.format(
        "timeout cleanup missing: cleanup=%d active=%d notifications=%d campaignError=%s busPending=%d",
        timeout_runtime.service:status().cleanupCount,
        timeout_runtime.service:status().activeRecordCount,
        timeout_runtime.service:status().notificationCount,
        tostring(timeout_runtime.campaign:status()
            .lastNotificationError),
        timeout_runtime.bus:status().pendingDeliveryCount
    ))

local before_generation = timeout_runtime.bus:status().worldGeneration
assert(timeout_runtime.service:unbind_world("spec-unload").ok)
assert(timeout_runtime.bus:unbind_world("spec-unload").ok)
assert(timeout_runtime.bus:status().worldGeneration
    == before_generation + 1)
assert(timeout_runtime.service:status().active == false)
assert(timeout_runtime.service:status().bindingCount == 0)

-- A spawn request may become activation-pending immediately before a map
-- change. Rebinding the next world generation must retry that exact event
-- after all five bindings are restored, without scheduling a second opening.
local rebound_options = {
    deferScheduled = true,
    spawnBlocked = true,
}
local rebound_runtime = create_runtime(rebound_options)
local pending_open = rebound_runtime.service:force_open(
    "pwft.unique.anubis"
)
assert(pending_open.ok)
assert(rebound_runtime.campaign:campaign_status(
    "pwft.unique.anubis"
).phase == "activation-pending")
assert(rebound_runtime.bus:status().pendingDeliveryCount == 1)
assert(rebound_runtime.service:status().activeRecordCount == 0)
assert(rebound_runtime.service:unbind_world("spec-pending-unload").ok)
assert(rebound_runtime.bus:unbind_world("spec-pending-unload").ok)
rebound_options.spawnBlocked = false
local rebound = rebound_runtime.service:activate(native_bindings)
assert(rebound.ok, tostring(rebound.reason))
rebound_runtime.flushScheduled()
assert(rebound_runtime.campaign:campaign_status(
    "pwft.unique.anubis"
).phase == "open")
assert(rebound_runtime.service:status().spawnConfirmedCount == 1)
assert(rebound_runtime.service:status().activeRecordCount == 1)
assert(rebound_runtime.bus:status().pendingDeliveryCount == 0)

assert(#capture_runtime.notifications >= 3)
print("PASS B7 native Boss hooks preserve external Bosses, bind exact event actors, and isolate capture, defeat, timeout, cleanup and world changes")
