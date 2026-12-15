local mod = get_mod("SupplyFlow")

local function binding(id)
    return {
        setting_id = id, type = "keybind", default_value = {},
        keybind_global = false, keybind_trigger = "pressed",
        keybind_type = "function_call", function_name = id,
        tooltip = id .. "_description",
    }
end

return {
    name = mod:localize("mod_name"),
    description = mod:localize("mod_description"),
    is_togglable = true,
    options = { widgets = {
        binding("deploy_supplies"),
        binding("use_stimm_self"),
        binding("use_stimm_ally"),
        { setting_id = "diagnostics", type = "checkbox", default_value = false,
          tooltip = "diagnostics_description" },
    } },
}
