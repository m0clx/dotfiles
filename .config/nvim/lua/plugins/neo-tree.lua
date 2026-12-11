-- NOTE : neo-tree (explorador de archivos)
-- Estética: fondo transparente, sin guías de indentación, sin columnas de
-- más y símbolos de git en ASCII.

-- En este config j/k/l/; están re-mapeados (k = abajo, l = arriba,
-- j = izquierda, ; = derecha), así que el árbol define sus propios
-- movimientos. `normal!` evita volver a pasar por los mapas globales.
local function move(key)
	return function()
		vim.cmd("normal! " .. key)
	end
end

require("neo-tree").setup({
	popup_border_style = "single",
	enable_git_status = true,
	enable_diagnostics = true,

	-- comandos propios, disponibles en todas las fuentes
	commands = {
		cursor_down = move("j"),
		cursor_up = move("k"),
		-- igual que "focus_preview", pero sin re-enviar la tecla
		-- cuando no hay preview abierto
		preview_focus = function()
			local preview = require("neo-tree.sources.common.preview")
			if preview.is_active() then
				preview.focus()
			end
		end,
	},

	default_component_configs = {
		indent = {
			indent_size = 2,
			padding = 1,
			with_markers = false, -- sin guías "│"
			with_expanders = true, -- / por defecto
		},
		icon = {
			-- usa mini.icons (ya instalado) en vez de nvim-web-devicons
			provider = function(icon, node)
				if node.type ~= "file" then
					return
				end
				local ok, mini = pcall(require, "mini.icons")
				if not ok then
					return
				end
				local text, hl = mini.get("file", node.name)
				icon.text = text or icon.text
				icon.highlight = hl or icon.highlight
			end,
		},
		git_status = {
			symbols = {
				added = "+",
				deleted = "x",
				modified = "~",
				renamed = ">",
				untracked = "?",
				ignored = "◌",
				unstaged = "!",
				staged = "",
				conflict = "=",
			},
		},
	},

	window = {
		position = "left",
		width = 30,
		mappings = {
			["k"] = "cursor_down",
			["l"] = "cursor_up",
			["j"] = "close_node", -- izquierda: colapsar
			[";"] = "open", -- derecha: abrir/expandir
			["<C-p>"] = "preview_focus",
		},
	},

	filesystem = {
		follow_current_file = { enabled = true },
		use_libuv_file_watcher = true,
		window = {
			-- OJO: si este valor solo tiene índices numéricos (una "lista"),
			-- vim.tbl_deep_extend REEMPLAZA los defaults en vez de fusionarlos,
			-- así que aquí se repiten todas las teclas por defecto.
			fuzzy_finder_mappings = {
				["<down>"] = "move_cursor_down",
				["<up>"] = "move_cursor_up",
				["<C-n>"] = "move_cursor_down",
				["<C-p>"] = "move_cursor_up",
				["<Esc>"] = "close",
				["<S-CR>"] = "close_keep_filter",
				["<C-CR>"] = "close_clear_filter",
				["<C-w>"] = { "<C-S-w>", raw = true },
				{
					n = {
						-- "none" deja pasar el mapa global (j = izquierda)
						["j"] = "none",
						["k"] = "move_cursor_down",
						["l"] = "move_cursor_up",
						["<esc>"] = "close",
						["<S-CR>"] = "close_keep_filter",
						["<C-CR>"] = "close_clear_filter",
					},
				},
			},
		},
	},
})

-- Fondo transparente: neo-tree vuelve a crear sus grupos de resaltado en
-- cada :colorscheme, así que los nuestros se aplican al final de ese evento.
local function transparent_background()
	local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
	local border = vim.api.nvim_get_hl(0, { name = "FloatBorder", link = false })
	local fg = normal.fg or "#CBE0F0"
	local border_fg = border.fg or fg
	local set = vim.api.nvim_set_hl

	set(0, "NeoTreeNormal", { fg = fg, bg = "NONE" })
	set(0, "NeoTreeNormalNC", { fg = fg, bg = "NONE" })
	set(0, "NeoTreeCursorLine", { bg = "NONE" })
	set(0, "NeoTreeEndOfBuffer", { fg = "NONE", bg = "NONE" })
	set(0, "NeoTreeWinSeparator", { fg = border_fg, bg = "NONE" })
	set(0, "NeoTreeFloatNormal", { fg = fg, bg = "NONE" })
	set(0, "NeoTreeFloatBorder", { fg = border_fg, bg = "NONE" })
end

transparent_background()
vim.api.nvim_create_autocmd("ColorScheme", {
	group = vim.api.nvim_create_augroup("NeoTreeTransparency", { clear = true }),
	callback = transparent_background,
})

-- <leader>e alterna el árbol y, al abrirlo, sitúa el archivo actual
vim.keymap.set("n", "<leader>e", "<cmd>Neotree toggle reveal<cr>", {
	silent = true,
	desc = "Alternar el explorador de archivos",
})
