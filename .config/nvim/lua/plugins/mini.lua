-- mini.icons: iconos para la statusline (archivo, LSP, diagnósticos)
local ok_icons, mini_icons = pcall(require, "mini.icons")
if ok_icons then
	mini_icons.setup()
else
	vim.notify("mini.icons no está disponible", vim.log.levels.WARN)
end

-- mini.diff: resumen de cambios de git (add/change/delete) para la statusline
-- view.style = "sign": pinta ▒/± en la columna derecha de la statuscolumn.
-- No usamos "number" porque statuscolumn.lua colorea los números a mano con los
-- grupos LineNr0..4 y esa coloración tendría prioridad sobre la de mini.diff.
local ok_diff, mini_diff = pcall(require, "mini.diff")
if ok_diff then
	mini_diff.setup({ view = { style = "sign" } })
else
	vim.notify("mini.diff no está disponible", vim.log.levels.WARN)
end
