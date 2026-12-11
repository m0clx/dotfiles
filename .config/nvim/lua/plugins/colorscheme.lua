-- NOTE : tokyonight
local transparent = true
local bg = "#011628"
local bg_dark = "#000004"
local bg_highlight = "#143652"
local bg_search = "#0A64AC"
local bg_visual = "#275378"
local fg = "#CBE0F0"
local fg_dark = "#B4D0E9"
local fg_gutter = "#627E97"
local border = "#547998"

require("tokyonight").setup({
	style = "night",
	transparent = transparent,

	styles = {
		comments = { italic = false },
		keywords = { italic = false },
		sidebars = transparent and "transparent" or "dark",
		floats = transparent and "transparent" or "dark",
	},
	on_colors = function(colors)
		colors.bg = transparent and colors.none or bg
		colors.bg_dark = transparent and colors.none or bg_dark
		colors.bg_float = bg_dark
		colors.bg_highlight = bg_highlight
		colors.bg_popup = bg_dark
		colors.bg_search = bg_search
		colors.bg_sidebar = transparent and colors.none or bg_dark
		colors.bg_statusline = transparent and colors.none or bg_dark
		colors.bg_visual = bg_visual
		colors.border = border
		colors.fg = fg
		colors.fg_dark = fg_dark
		colors.fg_float = fg
		colors.fg_gutter = fg_gutter
		colors.fg_sidebar = fg_dark
	end,
	on_highlights = function(hl, c)
		-- Statusline opaca con fondo propio (estilo imagen de referencia),
		-- aunque el resto de la UI esté transparente.
		hl.StatusLine = { bg = "NONE", fg = fg }
		hl.StatusLineNC = { bg = bg_dark, fg = c.fg_gutter }

		hl.LspInlayHint = {
			bg = "NONE",
			fg = c.fg_gutter,
		}
		hl.LspInlayHintParameter = {
			bg = "NONE",
			fg = c.fg_gutter,
		}
		hl.LspInlayHintType = {
			bg = "NONE",
			fg = c.fg_gutter,
		}
		hl.DiagnosticVirtualTextError = {
			bg = "NONE",
			fg = c.error,
		}
		hl.DiagnosticVirtualTextWarn = {
			bg = "NONE",
			fg = c.warning,
		}
		hl.DiagnosticVirtualTextInfo = {
			bg = "NONE",
			fg = c.info,
		}
		hl.DiagnosticVirtualTextHint = {
			bg = "NONE",
			fg = c.hint,
		}
	end,
})
