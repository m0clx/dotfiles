-- rainbow-delimiters: colorea paréntesis, llaves y corchetes por nivel de
-- anidamiento, como las "rainbow brackets" de VSCode.
local ok, rainbow = pcall(require, "rainbow-delimiters")
if not ok then
	vim.notify("rainbow-delimiters no está disponible", vim.log.levels.WARN)
	return
end

-- Ciclo de colores (mismos nombres que expone el plugin).
local colors = {
	RainbowDelimiterRed = "#f7768e",
	RainbowDelimiterYellow = "#e0af68",
	RainbowDelimiterBlue = "#7aa2f7",
	RainbowDelimiterMagenta = "#bb9af7",
	RainbowDelimiterOrange = "#ff9e64",
	RainbowDelimiterGreen = "#9ece6a",
	RainbowDelimiterCyan = "#7dcfff",
}

local function apply_highlights()
	for group, fg in pairs(colors) do
		vim.api.nvim_set_hl(0, group, { fg = fg })
	end
end

apply_highlights()
vim.api.nvim_create_autocmd("ColorScheme", {
	group = vim.api.nvim_create_augroup("RainbowDelimitersHighlights", { clear = true }),
	callback = apply_highlights,
})

vim.g.rainbow_delimiters = {
	-- global: el color depende del nivel de anidamiento en todo el archivo
	-- (es lo que hace VSCode). Con 'local' solo se colorea dentro de cada bloque.
	strategy = {
		[""] = "rainbow-delimiters.strategy.global",
	},
	query = {
		[""] = "rainbow-delimiters",
	},
	highlight = {
		"RainbowDelimiterRed",
		"RainbowDelimiterYellow",
		"RainbowDelimiterBlue",
		"RainbowDelimiterMagenta",
		"RainbowDelimiterOrange",
		"RainbowDelimiterGreen",
		"RainbowDelimiterCyan",
	},
}
