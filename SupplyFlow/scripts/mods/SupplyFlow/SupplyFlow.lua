-- QAWX MODS | SupplyFlow 1.0.0
local mod = get_mod("SupplyFlow")
local Flow = mod:io_dofile("SupplyFlow/scripts/mods/SupplyFlow/SupplyFlow_flow")
local CLASS_NAME, METHOD = "HumanInputHandler", "fixed_update"
local EQUIPMENT, WIELDED = "PlayerUnitWeaponExtension", "on_slot_wielded"
local ACTIONS, STARTED = "ActionHandler", "start_action"
local active, disabled
local hooked, handle_step, slot_hook, start_hook
local EMPTY = {}
local RETURN_KEY = { slot_primary = "wield_1", slot_secondary = "wield_2" }
local BINDING = { deploy = "deploy_supplies", self = "use_stimm_self", ally = "use_stimm_ally" }
local incompatible = {
    action_one_pressed = true, action_two_pressed = true,
    action_one_release = true, action_two_release = true,
    quick_wield = true, wield_scroll_down = true, wield_scroll_up = true,
    wield_1 = true, wield_2 = true, wield_3 = true, wield_3_gamepad = true,
    wield_4 = true, wield_5 = true, weapon_reload_pressed = true,
    interact_pressed = true, interact_inspect_pressed = true,
    combat_ability_pressed = true, grenade_ability_pressed = true,
    weapon_extra_pressed = true, dodge = true, jump = true,
}
local holds = {
    "action_one_hold", "action_two_hold", "interact_hold", "weapon_reload_hold",
    "combat_ability_hold", "grenade_ability_hold", "weapon_extra_hold", "weapon_inspect_hold",
}

local function clock()
    return Managers.time:time("main")
end

local function log(request, reason)
    if request and request.debug then
        mod:info("SF | %s | %s | %s", request.flow.mode, request.flow.phase, reason)
    end
end

local function stop_listening_for_start(r)
    if r.awaiting then
        r.awaiting = nil
        mod:hook_disable(ACTIONS, STARTED)
    end
end

local function finish(reason)
    local old = active
    active, mod.update = nil, nil
    if old then
        mod:hook_disable(CLASS_NAME, METHOD)
        if old.events then
            mod:hook_disable(EQUIPMENT, WIELDED)
            stop_listening_for_start(old)
        end
        log(old, reason)
    end
end

-- These post-call observers never submit input. In particular a slot event
-- does not guarantee that the input collector can still read this frame.
local function wielded(weapon, slot)
    local r = active
    if not r or not r.events or weapon ~= r.weapon or r.data.is_resimulating
        or r.player.player_unit ~= r.unit or r.inventory.wielded_slot ~= slot then return end
    local s = r.flow
    if s.phase == "select" or s.phase == "ready" then
        if slot ~= s.slot then
            -- A manual detour can begin and end between two input samples.
            if r.equipped or slot ~= s.origin then finish("slot_changed") end
            return
        end
        local item = r.loadout:item_from_slot(slot)
        if not item then return end
        if item ~= r.item then return finish("item_changed") end
        if not r.equipped and r.debug then
            r.slot_frame = r.last_frame
            log(r, ("equipped slot_ms=%.2f"):format((clock() - r.measure) * 1000))
        end
        r.equipped = true
    elseif s.phase == "observe" and slot ~= s.slot then
        if slot ~= s.expected then return finish("slot_changed") end
        if s.seen and (r.return_sent or not r.loadout:item_from_slot(s.slot)) then
            if r.debug then
                local gap = r.start_frame and (" return_steps=%d"):format(r.last_frame - r.start_frame) or ""
                log(r, ("return_ms=%.2f request=%s%s"):format((clock() - r.measure) * 1000,
                    r.return_sent and "wield" or "none", gap))
            end
            finish("native_return")
        end
    end
end

local function started(handler, id, objects, name)
    local r = active
    if not r or not r.events or id ~= "weapon_action" or handler ~= r.weapon._action_handler
        or r.data.is_resimulating or r.player.player_unit ~= r.unit then return end
    local s = r.flow
    if s.phase ~= "observe" or s.seen or name ~= s.spec.action or not r.awaiting then return end
    local a = r.data:read_component("weapon_action")
    if r.inventory.wielded_slot ~= s.slot or a.slot_name ~= s.slot or a.current_action_name ~= name
        or a.template_name ~= r.template.name or r.loadout:item_from_slot(s.slot) ~= r.item
        or r.weapon:weapon_template() ~= r.template or not r.weapon:has_running_action() then return end
    -- Only a witnessed, local self-use can offer a normal switch after the
    -- effect. Unknown object layouts keep the game's automatic return.
    s.seen, r.running = true, a
    if r.return_item and type(objects) == "table" and a.used_input == "action_one_pressed"
        and a.action_context_id ~= nil and a.start_t ~= nil then
        local use = objects[name]
        if type(use) == "table" and use._player_unit == r.unit and use._did_use == false
            and use._action_settings == r.template.actions.action_use_self
            and type(use.allow_chain_actions) == "function" then
            r.syringe, r.context_id, r.action_start = use, a.action_context_id, a.start_t
        end
    end
    stop_listening_for_start(r)
    if r.debug then
        r.start_frame = r.last_frame
        log(r, ("accepted %s observed_ms=%.2f source=event start_steps=%d watch_effect=%s fixed_dt_ms=%.4f"):format(
            name, (clock() - r.measure) * 1000, r.last_frame - r.sent_frame, tostring(r.syringe ~= nil),
            (r.fixed_dt or 0) * 1000))
        if r.syringe and type(a.time_scale) == "number" and type(a.end_t) == "number" then
            log(r, ("action_scale=%.4f native_span_ms=%.2f"):format(a.time_scale, (a.end_t - a.start_t) * 1000))
        end
    end
end

local function listen_for_start(r)
    if start_hook then
        mod:hook_enable(ACTIONS, STARTED)
    else
        mod:hook_safe(ACTIONS, STARTED, started)
        start_hook = true
    end
    r.awaiting = true
end

local function observe_use(r, inventory)
    local s, weapon = r.flow, r.weapon
    if s.mode == "ally" or (s.origin ~= s.slot and s.origin ~= s.expected)
        or not mod.hook_safe or not weapon.on_slot_wielded or not weapon.has_running_action
        or not weapon._action_handler or not weapon._action_handler.start_action then return end
    if slot_hook then
        mod:hook_enable(EQUIPMENT, WIELDED)
    else
        mod:hook_safe(EQUIPMENT, WIELDED, wielded)
        slot_hook = true
    end
    r.events, r.inventory, r.equipped = true, inventory, s.origin == s.slot
end

local function allowed(player, unit, data, mode)
    if not player or player.player_unit ~= unit or not player:unit_is_alive()
        or not player:is_human_controlled() or data.is_resimulating then return false end
    local ui = Managers.ui
    local window = rawget(_G, "Window")
    if window and window.has_focus and not window.has_focus() then return false end
    if not ui or ui:using_input() or ui:chat_using_input() or ui:active_top_view()
        or ui:communication_wheel_active() then return false end
    local locks = ui:inputs_in_use()
    if next(locks) then return false end
    local state = data:read_component("character_state").state_name
    if state ~= "walking" and (state ~= "sprinting" or mode == "ally") then return false end
    local interactor = ScriptUnit.has_extension(unit, "interactor_system")
    return interactor and not interactor:is_interacting() and locks
end

-- Compare the DMF trigger to the live Ingame mapping. A different hotkey
-- pressed with the same slot key is still a manual intervention.
local function shares_key(s, input)
    local keys = mod:get(BINDING[s.mode])
    local key = type(keys) == "table" and keys[1]
    if type(key) ~= "string" or key == "" or not input.reverse_lookup then return false end
    local aliases = input:reverse_lookup(s.equip)
    if type(aliases) ~= "table" then return false end
    local mouse = key:match("^mouse (.+)$")
    local trigger = mouse and ("mouse_" .. mouse:gsub(" ", "_")) or ("keyboard_" .. key)
    for i = 1, #aliases do
        -- Native names can contain enablers before + and disablers after -.
        -- DMF and the game have evaluated the modifiers independently.
        local name = aliases[i]
        local chord = type(name) == "string" and name:match("([^+]+)$")
        if chord and chord:match("^[^%-]+") == trigger then
            return true
        end
    end
    return false
end

local function manual(handler, input, r, locks, frame)
    local s = r.flow
    -- Collect all competing inputs before considering a shared slot press.
    local names, buffered = handler._ephemeral_actions, handler._ephemeral_action_cache
    local pending = false
    for i = 1, #names do
        if buffered[i] and incompatible[names[i]] then
            if names[i] ~= s.equip or pending or (s.started and not r.repeated) then
                return true, nil, names[i]
            end
            pending = i
        end
    end
    if pending then
        if not shares_key(s, input) then return true, nil, "binding_mismatch" end
        r.shared = true
    end
    -- A new interact press takes priority above. A hold already down when the
    -- player requests a box or a self-injection is not a second press. The game
    -- still receives it, and allowed() rejects any actual interaction.
    local held = false
    for i = 1, #holds do
        local name = holds[i]
        if input:get_with_filters(name, locks) then
            if name ~= "interact_hold" or s.mode == "ally" then return true, nil, name end
            held = r.holding or (not s.started and frame > 1 and handler.get
                and handler:get(name, frame - 1) == true)
            if not held then return true, nil, name end
        end
    end
    r.holding = held
    return false, pending
end

-- A one-shot input source for the ordinary edge collector. Real input has
-- already been sampled. Do not query or replay any other edge in this pass.
local function edge_read(source, name, locks)
    if name ~= source.edge or next(locks) then return false end
    source.sampled = true
    return true
end

-- Only this local fixed step sees this facade. The unmodified service handles
-- every real key and all UI locks. No class, target or inventory data is edited.
local function aim_read(source, name, locks)
    local original = source.service:get_with_filters(name, locks)
    if name == "action_two_hold" and not next(locks) then return true end
    return original
end

local function watchdog(dt)
    local r = active
    if not r then return end
    r.silence = r.silence + dt
    if r.silence > 0.55 then finish("no_input") end
end

local function valid(x, input, raw)
    local weapon = x.weapon
    local handler = weapon._action_handler
    if handler and handler._block_actions then return false end
    if x.action == "none" and weapon.has_running_action and weapon:has_running_action() then return false end
    return weapon:action_input_is_currently_valid("weapon_action", input, raw, x.t)
end

-- Only a fresh DMF event can adopt a replacement. Repeats on the same
-- item are evidence of a shared binding for one fixed step, never a queue.
local function begin(mode)
    if disabled or not mod:is_enabled() then return end
    local prev = active
    if prev then
        if prev.player.player_unit ~= prev.unit or prev.data.is_resimulating or not prev.player:unit_is_alive() then
            return finish("unavailable")
        end
        local s = prev.flow
        -- Count only explicit DMF calls between local collections. A native
        -- slot edge sharing a key is not a second request.
        if s.phase == "select" or s.phase == "ready" or s.phase == "aiming" or prev.awaiting then
            if prev.pending_mode and prev.pending_mode ~= mode then
                -- Keep the conflict latched even for A, B, A.
                prev.pending_mode = "conflict"
                return
            end
            prev.pending_mode = mode
        end
        local same = mode == s.mode
        if same then
            prev.repeated = true
            if prev.debug and prev.awaiting then prev.fresh_at = clock() end
        end
        if s.phase == "returning" then
            if prev.data:read_component("inventory").wielded_slot ~= s.origin then return end
            finish("restored")
        elseif s.phase == "observe" or (same and mode ~= "ally") then
            local current = prev.loadout:item_from_slot(s.slot)
            local changed = current and current ~= prev.item
            if not changed and s.phase ~= "observe" then return end
            local slot = prev.data:read_component("inventory").wielded_slot
            if changed and same and slot == s.slot then
                finish("item_changed")
            else
                if slot ~= s.expected or (s.origin ~= slot and s.origin ~= s.slot) then return end
                if current == prev.item and (not s.seen or prev.actions:peek_next_input("weapon_action")
                    or prev.data:read_component("weapon_action").current_action_name ~= "none"
                    or (prev.weapon.has_running_action and prev.weapon:has_running_action())) then return end
                finish("native_return")
            end
        else
            return
        end
    end
    local now = clock()
    local player = Managers.player and Managers.player:local_player(1)
    local unit = player and player.player_unit
    if not unit or not player.input_handler then return end
    local data = ScriptUnit.has_extension(unit, "unit_data_system")
    local loadout = ScriptUnit.has_extension(unit, "visual_loadout_system")
    local weapon = ScriptUnit.has_extension(unit, "weapon_system")
    local actions = ScriptUnit.has_extension(unit, "action_input_system")
    if not data or not loadout or not weapon or not actions or actions._disabled
        or not allowed(player, unit, data, mode) then return end
    local inv = data:read_component("inventory")
    local origin, slot = inv.wielded_slot, Flow.slot(mode)
    local template = loadout:weapon_template_from_slot(slot)
    local origin_template = weapon:weapon_template()
    local flow = Flow.new(mode, origin, inv.previously_wielded_weapon_slot, origin_template and origin_template.name)
    local debug = mod:get("diagnostics")
    if not flow or not origin_template or not Flow.recognized(mode, template) or (origin ~= slot and not weapon:can_wield(slot)) then
        if debug then mod:info("SF | %s | rejected | item_or_origin (%s)", mode, template and template.name or "-") end
        return
    end
    local item = loadout:item_from_slot(slot)
    local original = origin == slot and item or loadout:item_from_slot(origin)
    if not item or not original then return end
    if mode == "self" and origin ~= slot and not template.actions.action_use_self.validate_target_func(unit) then
        if debug then mod:info("SF | self | rejected | self_invalid") end
        return
    end
    local r = {
        player = player, unit = unit, handler = player.input_handler,
        data = data, weapon = weapon, loadout = loadout, actions = actions,
        flow = flow, pending_mode = mode, debug = debug, silence = 0, start = now, measure = now,
        template = template, item = item, original = original,
        edge_source = { get_with_filters = edge_read },
        aim_source = mode == "ally" and { get_with_filters = aim_read },
        sample = { valid = valid, weapon = weapon },
    }
    -- Register lazily once the local input class exists. This also avoids
    -- ordering a deferred disable before DMF has installed the hook.
    if not hooked then
        mod:hook(CLASS_NAME, METHOD, handle_step)
        hooked = true
    else
        mod:hook_enable(CLASS_NAME, METHOD)
    end
    active = r
    mod.update = watchdog
    observe_use(r, inv)
    if r.events and mode == "self" and RETURN_KEY[flow.expected] then
        r.return_item = origin == flow.expected and original or loadout:item_from_slot(flow.expected)
    end
    log(r, template.name)
end

local function request(mode)
    local ok, err = pcall(begin, mode)
    if not ok then
        finish("api_error")
        mod:warning("SF | %s | %s", mode, tostring(err))
    end
end

function mod.deploy_supplies() request("deploy") end
function mod.use_stimm_self() request("self") end
function mod.use_stimm_ally() request("ally") end

-- A verified duplicate of our own selection can still be the parser's first
-- entry after the slot has changed. Only offer a normal press if both inputs
-- resolve at the root. The game alone decides how to handle its queue.
local function redundant_wield(r, x, action)
    local s, template = r.flow, r.template
    if not r.shared or s.mode == "ally" or x.queued ~= "wield" or x.raw ~= s.equip
        or action.slot_name ~= s.slot or action.template_name ~= template.name
        or (x.action ~= "none" and x.action ~= "action_wield") then return false end
    local root = template.action_input_hierarchy
    local equip = template.action_inputs.wield
    if type(root) ~= "table" or not equip or not equip.clear_input_queue then return false end
    local select_base, use_base = false, false
    for i = 1, #root do
        local entry = root[i]
        if type(entry) ~= "table" then return false end
        if entry.input == "wield" then select_base = entry.transition == "base"
        elseif entry.input == s.spec.input then use_base = entry.transition == "base" end
    end
    return select_base and use_base
end

-- The native input buffer can accept a press at the end of a zero-length
-- draw. Do not predict a future end time or submit anything for a live draw.
local function finished_draw(r, action, t)
    local s, template = r.flow, r.template
    local draw = template.actions.action_wield
    local input = template.action_inputs[s.mode == "ally" and "aim" or s.spec.input]
    local handler = r.weapon._action_handler
    return draw and draw.total_time == 0 and action.end_t and action.end_t <= t
        and (not action.slot_name or action.slot_name == s.slot)
        and (input.buffer_time or 0) > 0 and not (handler and handler._block_actions)
end

local function sample(r, t)
    local s, x, data = r.flow, r.sample, r.data
    local action = data:read_component("weapon_action")
    local item = r.loadout:item_from_slot(s.slot)
    x.context_id, x.fresh = action.action_context_id, false
    x.t, x.slot = t, data:read_component("inventory").wielded_slot
    x.action, x.queued, x.raw = action.current_action_name, r.actions:peek_next_input("weapon_action")
    local preparing = s.phase == "select" or s.phase == "ready"
    if preparing and x.action == "action_unwield" then
        local switching = data:read_component("action_unwield")
        x.to = switching and switching.slot_to_wield
    end
    x.present, x.changed = item ~= nil, item ~= nil and item ~= r.item
    if (s.phase == "select" and x.slot == s.origin and (not s.sent or r.repeated))
        or s.phase == "restore" or s.phase == "recover"
        or (s.phase == "observe" and s.seen and not x.present and x.slot == s.expected
            and x.action == "none" and not x.queued
            and s.origin ~= s.expected and s.origin ~= s.slot) then
        x.origin_ok = r.loadout:item_from_slot(s.origin) == r.original and r.weapon:can_wield(s.origin)
    end
    x.matches, x.accepted, x.self_chain, x.syncing = false, false, false, false
    x.self_ok, x.buffer_draw = false, false
    if s.mode == "ally" then x.target, x.aim_ready = nil, false end
    if x.slot ~= s.slot or item ~= r.item then return x end
    local aiming = s.phase == "aiming"
    local observing = s.phase == "observe" and not s.seen
    -- A new key-down may replace a *discarded* press only. We must have
    -- witnessed the exact queue entry, then an empty queue, with no action
    -- start in between. Never replay a past press or use this for ally aim.
    if observing and r.awaiting and s.mode ~= "ally" and r.sent_context ~= nil then
        if x.context_id ~= r.sent_context or (x.queued and
            (x.queued ~= s.spec.input or x.raw ~= "action_one_pressed")) then
            r.sent_context = nil
        elseif x.queued then
            r.saw_input = true
        elseif r.saw_input and r.repeated and x.action == "none" and action.slot_name == s.slot
            and action.template_name == r.template.name and not r.weapon:has_running_action() then
            x.fresh = true
        end
    end
    -- Self-use can be offered as soon as the syringe is actually in hand.
    local drawing = x.action == "action_wield"
    if preparing and (x.action == "action_unwield" or (x.queued and not redundant_wield(r, x, action))) then
        return x
    end
    if not preparing and not aiming and not observing then return x end
    local actual = r.weapon:weapon_template()
    if actual ~= r.template then return x end
    if action.template_name ~= actual.name then
        x.syncing = preparing and x.action == "none" and action.template_name == "none"
        if not x.syncing or s.mode ~= "self" then return x end
    end
    if not r.weapon:can_wield(s.slot) then return x end
    x.matches = true
    -- Monitoring may have stopped on a manual pickup. A fresh shared
    -- shortcut must not reselect a slot that is still performing this use.
    if not s.started and s.phase == "ready" and s.mode ~= "ally" and x.action == s.spec.action
        and action.slot_name == s.slot and r.weapon.has_running_action and r.weapon:has_running_action() then
        x.in_progress = true
        return x
    end
    if drawing and (preparing or aiming) then x.buffer_draw = finished_draw(r, action, t) end
    if observing and x.action == s.spec.action then
        x.accepted = (not action.slot_name or action.slot_name == s.slot)
            and (not r.weapon.has_running_action or r.weapon:has_running_action())
        if r.debug and r.aim_start and x.accepted and action.start_t and action.start_t >= r.aim_start then
            x.aim_to_start_ms = (action.start_t - r.aim_start) * 1000
        end
    elseif (preparing or x.fresh) and s.mode == "self" then
        if x.action == "action_flair" then
            local flair = actual.actions.action_flair
            local chain = flair and flair.allowed_chain_actions and flair.allowed_chain_actions.use_self
            x.self_chain = chain and chain.action_name == s.spec.action
        end
        x.self_ok = actual.actions.action_use_self.validate_target_func(r.unit)
    elseif s.mode == "ally" and x.action == "action_aim" then
        local aim = actual.actions.action_aim
        local target = data:read_component("action_module_target_finder").target_unit_1
        if target and target ~= r.unit and HEALTH_ALIVE[target]
            and aim.validate_target_func(target) and actual.actions.action_use_ally.validate_target_func(target) then
            x.target = target
            -- The target finder runs during action_aim. Let the native
            -- use_ally validator decide when this live aim can chain.
            -- Keep the old guard if the live action cannot be identified.
            if not action.start_t or t < action.start_t then return x end
            if action.slot_name == s.slot and r.weapon.has_running_action then
                x.aim_ready = r.weapon:has_running_action()
            elseif not action.slot_name or action.slot_name == s.slot then
                x.aim_ready = t - action.start_t >= (aim.aim_ready_up_time or 0)
            end
            if r.debug and aiming then r.aim_start = action.start_t end
        end
    end
    return x
end

-- Only after manual() proved that the physical edge was this DMF shortcut.
local function coalesce(handler, r, pending)
    handler._ephemeral_action_cache[pending] = false
    if r.debug and not r.repeated then log(r, "slot_coalesced " .. r.flow.equip) end
end

-- Offer one edge to the normal collector. No action is started here.
local function collect(r, handler, service, locks, edge, now)
    if next(locks) or not service:actions()[edge] or service:get_with_filters(edge, locks) then
        return "conflict"
    end
    local source = r.edge_source
    source.edge, source.sampled, source.type = edge, false, service.type
    handler:pre_update(0, now, source, EMPTY)
    if not source.sampled then return "edge_rejected" end
end

-- A standard self-stimm can allow a normal wield after applying its
-- effect. Never compute an unlock time or call an action/animation API.
-- Private object references are read-only and optional. Abandon the offer
-- on ambiguity, replacement, any other input, or a stale context.
local function after_effect(r, handler, service, locks, item, t, now)
    local use, a, weapon = r.syringe, r.running, r.weapon
    if a.action_context_id ~= r.context_id or a.start_t ~= r.action_start or item ~= r.item then
        r.syringe = nil
        return
    end
    if use._did_use ~= true then return end
    if r.debug and not r.effect_logged then
        r.effect_logged = true
        log(r, ("effect_seen_ms=%.2f effect_steps=%d"):format((now - r.measure) * 1000,
            r.last_frame - r.start_frame))
    end
    local s, actions = r.flow, weapon._action_handler
    local reg = actions and actions._registered_components
    local data = reg and reg.weapon_action
    local slot = s.expected
    local key = RETURN_KEY[slot]
    if not key or service ~= r.service or not data or data.running_action ~= use or actions._block_actions
        or use._action_settings ~= r.template.actions.action_use_self
        or a.slot_name ~= s.slot or a.template_name ~= r.template.name
        or r.inventory.previously_wielded_weapon_slot ~= slot or r.loadout:item_from_slot(slot) ~= r.return_item
        or weapon:weapon_template() ~= r.template or not weapon:can_wield(slot)
        or r.actions:peek_next_input("weapon_action") then
        r.syringe = nil
        if r.debug then log(r, "return_fallback") end
        return
    end
    if not use:allow_chain_actions()
        or not weapon:action_input_is_currently_valid("weapon_action", "wield", key, t) then return end
    r.syringe = nil
    local failure = collect(r, handler, service, locks, key, now)
    if failure then return finish(failure) end
    r.return_sent = true
    if r.debug then
        log(r, ("return_requested %s request_ms=%.2f request_steps=%d"):format(key,
            (now - r.measure) * 1000, r.last_frame - r.start_frame))
    end
end

local function advance(r, handler, t, frame, service)
    if r.pending_mode then
        if r.pending_mode == "conflict" then
            if r.flow.phase ~= "observe" then return finish("shortcut_conflict") end
            -- An earlier press already belongs to the game. Keep watching
            -- it, but never treat these conflicting calls as a fresh retry.
            r.repeated, r.fresh_at = nil, nil
            log(r, "shortcut_conflict")
        end
        r.pending_mode = nil
    end
    local now = clock()
    if r.last_frame and frame <= r.last_frame then return finish("frame_changed") end
    if now < r.start or now - r.start > 7 or now - (r.last_tick or r.start) > 0.55 then
        return finish("expired")
    end
    r.silence, r.last_tick, r.last_frame = 0, now, frame
    if not service or service:is_null_service() or service.type ~= "Ingame"
        or handler ~= r.player.input_handler or Managers.player:local_player(1) ~= r.player
        or ScriptUnit.has_extension(r.unit, "action_input_system") ~= r.actions or r.actions._disabled
        or handler:in_panic() then return finish("unavailable") end
    local locks = allowed(r.player, r.unit, r.data, r.flow.mode)
    if not locks then return finish("unavailable") end
    local s = r.flow
    local cancel, pending, key = manual(handler, service, r, locks, frame)
    if cancel then
        if r.debug then log(r, "input " .. key) end
        return finish("manual")
    end
    -- Preserve all manual and state checks, including shared button edges.
    -- The optional return only consults the queue after the effect.
    if r.running then
        if r.inventory.wielded_slot == s.slot
            and r.running.current_action_name == s.spec.action and t >= s.since and t - s.started <= 6 then
            local item = r.loadout:item_from_slot(s.slot)
            if item and item ~= r.item then return finish("item_changed") end
            -- Consumption may remove the item before the animation ends.
            -- Do not let a shared repeat reselect the spent slot.
            if pending then coalesce(handler, r, pending) end
            r.repeated = nil
            if r.syringe then after_effect(r, handler, service, locks, item, t, now) end
            return
        end
        if r.running.current_action_name ~= s.spec.action then r.running, r.syringe = nil, nil end
    end
    if r.return_sent then
        -- No more commands after the single return request. An accepted
        -- switch can briefly be in action_unwield before the slot event.
        if r.inventory.wielded_slot == s.expected then return finish("native_return") end
        if r.inventory.wielded_slot == s.slot and not pending
            and r.data:read_component("weapon_action").current_action_name == "action_unwield" then
            local sw = r.data:read_component("action_unwield")
            if sw and sw.slot_to_wield == s.expected then
                r.repeated = nil
                return
            end
        end
        return finish("return_handoff")
    end
    local old, seen = s.phase, s.seen
    local x = sample(r, t)
    if x.in_progress then
        if pending then coalesce(handler, r, pending) end
        return finish("already_running")
    end
    x.native, x.repeated = pending, r.repeated
    if pending and s.started then
        local spent = old == "observe" and s.seen and x.slot == s.slot and x.action == s.spec.action
        if (not x.present and not spent) or x.changed or old == "returning" or old == "restore" or old == "recover" then
            return finish("manual")
        end
    end
    local edge, aim, reason, forward = Flow.step(s, x)
    if r.awaiting and (s.seen or s.phase ~= "observe") then stop_listening_for_start(r) end
    if r.debug then
        if x.queued and x.queued ~= r.last_queue then
            log(r, "queue=" .. x.queued .. " raw=" .. tostring(x.raw))
        end
        r.last_queue = x.queued
    end
    if reason then
        if r.debug and reason == "busy" then reason = "busy action=" .. tostring(x.action) end
        return finish(reason)
    end
    -- A single native selection is enough even during an existing draw.
    -- Never clear the physical edge on failed validation or collection.
    if r.debug then
        if forward then log(r, ("native_buffered %s select_ms=%.2f"):format(s.equip, (now - r.measure) * 1000)) end
        if not seen and s.seen then
            local gap = x.aim_to_start_ms and (" aim_to_start_ms=%.2f"):format(x.aim_to_start_ms) or ""
            log(r, ("accepted %s observed_ms=%.2f%s"):format(s.spec.action, (now - r.measure) * 1000, gap))
        end
        if old ~= s.phase and not edge and not x.native then log(r, s.cause or "step") end
    end
    if (edge or aim) and r.service ~= service then
        -- Preserve the read interface for any other handlers on this chain.
        local fallback = { __index = service }
        setmetatable(r.edge_source, fallback)
        if r.aim_source then setmetatable(r.aim_source, fallback) end
        r.service = service
    end
    if edge then
        local failure = collect(r, handler, service, locks, edge, now)
        if failure then return finish(failure) end
        if r.events and edge == "action_one_pressed" then
            if x.fresh and r.debug then
                -- New diagnostic origin only. Never extend the watchdog.
                r.measure, r.slot_frame = r.fresh_at or now, nil
                log(r, "new_press " .. r.template.name)
            end
            r.sent_context, r.saw_input, r.sent_frame = x.context_id, nil, frame
            if not r.awaiting then listen_for_start(r) end
        end
        if r.debug then
            local path = x.fresh and "fresh_press" or x.queued == "wield" and "shared_wield"
                or x.buffer_draw and "draw_buffer" or "direct"
            local gap = r.slot_frame and edge == "action_one_pressed"
                and (" slot_frame_delta=%d"):format(frame - r.slot_frame) or ""
            if r.aim_start and edge == "action_one_pressed" then
                gap = gap .. (" aim_ms=%.2f aim_ref_ms=%.2f"):format((t - r.aim_start) * 1000,
                    (r.template.actions.action_aim.aim_ready_up_time or 0) * 1000)
            end
            log(r, ("sampled %s command_ms=%.2f path=%s%s"):format(edge, (now - r.measure) * 1000, path, gap))
        end
    end
    if pending and not forward then
        -- Only this isolated local DMF-confirmed slot edge. Never the queue.
        coalesce(handler, r, pending)
    end
    r.repeated = nil
    if aim then
        local source = r.aim_source
        source.service, source.type = service, service.type
        return source
    end
end

handle_step = function(original, handler, dt, t, frame, service, ...)
    local r = active
    if r and r.handler == handler then
        if r.debug and not r.fixed_dt then r.fixed_dt = dt end
        local ok, substitute = pcall(advance, r, handler, t, frame, service)
        if not ok then
            finish("api_error")
            mod:warning("SF | fixed_update | %s", tostring(substitute))
        elseif substitute then
            service = substitute
        end
    end
    return original(handler, dt, t, frame, service, ...)
end

function mod.on_enabled()
    disabled = false
    if active then
        finish("reset")
    elseif hooked then
        mod:hook_disable(CLASS_NAME, METHOD)
    end
    if slot_hook then mod:hook_disable(EQUIPMENT, WIELDED) end
    if start_hook then mod:hook_disable(ACTIONS, STARTED) end
end

function mod.on_disabled()
    disabled = true
    finish("disabled")
end

function mod.on_game_state_changed()
    finish("state_changed")
end

function mod.on_unload()
    mod.on_disabled()
end
