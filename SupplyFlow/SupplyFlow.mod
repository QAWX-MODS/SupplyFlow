-- QAWX MODS | SupplyFlow
return {
    packages = {},
    run = function()
        local create = assert(rawget(_G, "new_mod"), "SupplyFlow requires Darktide Mod Framework")
        local base = "SupplyFlow/scripts/mods/SupplyFlow/SupplyFlow"
        create("SupplyFlow", {
            mod_script = base,
            mod_data = base .. "_data",
            mod_localization = base .. "_localization",
        })
    end,
}
