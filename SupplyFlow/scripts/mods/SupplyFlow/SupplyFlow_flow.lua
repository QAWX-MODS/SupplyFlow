-- SupplyFlow 1.0.0 | QAWX MODS
-- One request. No game globals, timers, event subscriptions or input writes here.
local Flow = {}

local LARGE, SMALL = "slot_pocketable", "slot_pocketable_small"
local WEAPON = { slot_primary = true, slot_secondary = true }
local DIRECT = {
    slot_primary = "wield_1", slot_secondary = "wield_2",
    slot_pocketable = "wield_3", slot_pocketable_small = "wield_4",
}
local BOX = { medical_crate_pocketable = "place_deployable", ammo_cache_pocketable = "place_pickup" }
local STIMM = {
    syringe_corruption_pocketable = true, syringe_ability_boost_pocketable = true,
    syringe_speed_boost_pocketable = true, syringe_power_boost_pocketable = true,
}
local SPEC = {
    deploy = { slot = LARGE, input = "place", action = "action_place_complete" },
    self = { slot = SMALL, input = "use_self", action = "action_use_self" },
    ally = { slot = SMALL, input = "use_ally", action = "action_use_ally" },
}

function Flow.slot(mode)
    return SPEC[mode].slot
end

local function standard(slot, name)
    return (slot == LARGE and BOX[name]) or (slot == SMALL and STIMM[name])
end

local function accepts(template, name, key, value)
    local def = template.action_inputs and template.action_inputs[name]
    local seq = def and def.input_sequence
    return seq and #seq == 1 and seq[1].input == key and seq[1].value == (value ~= false)
end

-- Validate both the identity and the input contract. Unknown variants stay manual.
function Flow.recognized(mode, template)
    local spec = SPEC[mode]
    if not template or not standard(spec.slot, template.name) then return false end
    local actions = template.actions
    local use = actions and actions[spec.action]
    if not use or use.start_input ~= spec.input or not use.remove_item_from_inventory
        or not accepts(template, spec.input, "action_one_pressed") then return false end
    if mode == "deploy" then return use.kind == BOX[template.name] end
    if use.kind ~= "use_syringe" or type(use.validate_target_func) ~= "function" then return false end
    if mode == "self" then return use.self_use == true end
    local aim = actions.action_aim
    local chain = aim and aim.allowed_chain_actions and aim.allowed_chain_actions.use_ally
    return use.self_use == false and use.self_use_if_no_target == false
        and use.exit_without_target == true and aim and aim.kind == "target_ally"
        and aim.start_input == "aim" and aim.stop_input == "aim_release"
        and chain and chain.action_name == spec.action
        and type(aim.validate_target_func) == "function"
        and accepts(template, "aim", "action_two_hold")
        and accepts(template, "aim_release", "action_two_hold", false)
end

function Flow.new(mode, origin, previous_weapon, origin_name)
    if not WEAPON[origin] and not standard(origin, origin_name) then return nil end
    local slot = SPEC[mode].slot
    return {
        mode = mode, slot = slot, origin = origin, spec = SPEC[mode], equip = DIRECT[slot],
        expected = WEAPON[origin] and origin or previous_weapon,
        phase = origin == slot and "ready" or "select",
    }
end

local function enter(s, phase, now)
    s.phase, s.since = phase, now
end

local function stop(reason)
    return nil, false, reason
end

local function recover(s, x, reason)
    if s.origin == s.slot then return stop(reason) end
    s.cause = reason
    enter(s, "recover", x.t)
    -- Releasing aim goes through the normal hold=false path first.
    return nil, false
end

local function send_use(s, x)
    enter(s, "observe", x.t)
    return "action_one_pressed", s.mode == "ally"
end

-- Both an immediate and a later return must pass the same native checks.
local function try_return(s, x, elapsed)
    local phase, action = s.phase, x.action
    local idle = action == "none"
    local from = phase == "restore" and s.expected or s.slot
    if x.slot ~= from or not x.origin_ok then return stop("return_unsafe") end
    if phase == "recover" and not x.present then return stop("native_wait") end
    if elapsed > 1.1 then return stop("return_refused") end
    if not idle and action ~= "action_wield" and action ~= "action_aim" then
        return stop("interrupted")
    end
    if x.queued and x.queued ~= "aim_release" then return stop("busy") end
    if idle and not x.queued and x:valid("wield", DIRECT[s.origin]) then
        s.return_from = from
        enter(s, "returning", x.t)
        return DIRECT[s.origin], false
    end
end

-- The fourth result forwards a verified shared slot edge only when this
-- step actually needs one selection. Failures leave physical input alone.
-- Deadlines only give up. None of them authorizes consumption.
function Flow.step(s, x)
    local now, phase, action = x.t, s.phase, x.action
    if not s.started then s.started, s.since = now, now end
    if now < s.since or now - s.started > 6 then return stop("timeout") end
    local elapsed = now - s.since
    local held = x.slot == s.slot
    local idle = action == "none"
    if x.changed then return stop("item_changed") end

    if phase == "returning" then
        if x.slot == s.origin then return stop("restored") end
        if x.slot ~= s.return_from or elapsed > 1 then return stop("return_stopped") end
        return
    end

    -- Read both halves of the native queue entry. "wield" alone does
    -- not identify the destination. Never consume, drop or reorder it.
    local same_wield = x.queued == "wield" and x.raw == s.equip
    local drawing = action == "action_wield"
    local switching = action == "action_unwield" and x.to == s.slot
    -- Selection has one destination. Observe an existing switch, otherwise
    -- submit at most one selection per press. Once held, use the same path as an item
    -- that was in hand when the shortcut arrived.
    if phase == "select" or phase == "ready" then
        if not x.present then return stop("unavailable") end
        if x.queued and not same_wield then return stop("busy") end
        if action == "action_unwield" and not switching then return stop("busy") end
    end
    if phase == "select" then
        if held then
            enter(s, "ready", now)
            phase, elapsed = "ready", 0
        else
            if elapsed > 1.6 then return stop("equip_timeout") end
            if x.slot ~= s.origin and not (s.sent and x.slot == "none") then return stop("slot_changed") end
            if switching or same_wield or x.slot == "none" then
                s.sent = true
                return
            end
            -- For all three shortcuts the weapon's current native chain decides
            -- whether a first selection is allowed, including during a reload.
            if not idle and not drawing and (s.sent or not WEAPON[s.origin]) then return stop("busy") end
            -- An idle, unchanged origin can mean the first selection was lost.
            -- Only another physical press can retry selection, never use.
            if s.sent and not (x.repeated and idle) then return end
            if not x.origin_ok then return stop("unavailable") end
            if not x:valid("wield", s.equip) then
                if drawing and elapsed <= 0.65 then return end
                return stop("wield_refused")
            end
            s.sent = true
            if x.native then return nil, false, nil, true end
            return s.equip, false
        end
    end
    if phase == "ready" then
        if not held then return stop("slot_changed") end
        if not (idle or drawing or switching or x.self_chain) then return stop("busy") end
        local transition = drawing or switching or same_wield or x.syncing
        local ready = x.self_ok or (s.mode ~= "self" and (x.buffer_draw or (idle and x.matches)))
        if transition and not ready then
            if elapsed > 1 then return stop("transition_timeout") end
            return
        end
        if not x.matches then return stop("template_changed") end
        if elapsed > 1 then return recover(s, x, "use_refused") end
        if s.mode == "ally" then
            if x.buffer_draw or x:valid("aim", "action_two_hold") then
                enter(s, "aiming", now)
                return nil, true
            end
        elseif s.mode == "self" and not x.self_ok then
            return recover(s, x, "self_invalid")
        elseif x.buffer_draw or x:valid(s.spec.input, "action_one_pressed") then
            return send_use(s, x)
        elseif drawing or x.syncing or same_wield then
            return
        end
        -- Only a switch already in progress may need its native unlock.
        -- Do not keep a rejected idle shortcut until a later opportunity.
        if s.origin == s.slot or x.self_chain then return stop("use_refused") end
        return
    elseif phase == "observe" then
        if x.fresh and held and x.present and x.matches and idle and not x.queued
            and (s.mode == "deploy" or (s.mode == "self" and x.self_ok))
            and x:valid(s.spec.input, "action_one_pressed") then
            return send_use(s, x)
        end
        if held and action == s.spec.action then
            if x.accepted then s.seen = true end
            return
        end
        if not held then
            if x.slot == s.origin and not x.present then
                return stop(s.seen and "native_return" or "use_unconfirmed")
            end
            if x.slot == "none" and elapsed < 3 then return end
            if x.slot ~= s.expected or not WEAPON[x.slot] then return stop("slot_changed") end
            if x.present then
                -- A completed return can precede inventory replication.
                -- Do not keep a weapon locked behind an inventory timeout.
                if s.seen and idle and not x.queued and (WEAPON[s.origin] or s.origin == s.slot) then
                    return stop("weapon_idle")
                end
                if s.seen and elapsed < 3 then return end
                return stop("unconfirmed")
            end
            -- The game restores a weapon. A different standard pocketable may
            -- have been held at the start. Only restore after witnessed use.
            if not s.seen then return stop("use_unconfirmed") end
            if WEAPON[s.origin] or s.origin == s.slot then
                return stop("native_return")
            end
            if x.queued and x.queued ~= "aim_release" then return stop("busy") end
            enter(s, "restore", now)
            if idle and not x.queued and x.origin_ok then return try_return(s, x, 0) end
            return
        end
        if not x.present then
            if elapsed > 3 then return stop("native_wait") end
            return
        end
        local pending_draw = not s.seen and drawing and (s.mode == "self"
            or (s.mode == "deploy" and x.queued == s.spec.input and x.raw == "action_one_pressed"))
        local pending_flair = not s.seen and s.mode == "self" and action == "action_flair"
        if not idle and action ~= "action_aim" and not pending_draw and not pending_flair then
            return stop("interrupted")
        end
        if not s.seen and elapsed < 0.55 then
            return nil, s.mode == "ally" and x.matches and action == "action_aim" and x.target == s.target
        end
        if x.queued then return stop("busy") end
        return recover(s, x, s.seen and "use_cancelled" or "use_unconfirmed")
    elseif phase == "restore" or phase == "recover" then
        return try_return(s, x, elapsed)
    elseif phase == "aiming" then
        if not held or not x.present then return stop("slot_changed") end
        if not x.matches then return stop("template_changed") end
        if elapsed > 1.45 then return recover(s, x, "no_target") end
        if x.queued and x.queued ~= "aim" and not same_wield then return stop("busy") end
        if action ~= "action_aim" then
            if s.aim_seen or not (idle or (drawing and x.buffer_draw)) then return stop("aim_interrupted") end
            return nil, true
        end
        s.aim_seen = true
        if s.target and x.target ~= s.target then return recover(s, x, "target_lost") end
        -- Lock the first valid target. A pending native input takes priority.
        if x.target and not s.target then s.target = x.target end
        if s.target and x.aim_ready and not x.queued and x:valid("use_ally", "action_one_pressed") then
            return send_use(s, x)
        end
        return nil, true
    end
    return stop("invalid_phase")
end

return Flow
