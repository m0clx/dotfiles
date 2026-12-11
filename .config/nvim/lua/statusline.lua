_G.statusline = {}

---Total rewrite of highlight function. Thanks to @MariaSolOs for the original idea.
---Keeps track of the highlight groups I've already created.
---@type table
statusline.highlight_definitions = {}

---Cache del nombre de la rama de git (se obtiene de forma asíncrona).
---`name == nil` significa "todavía no hay resultado"; `name == ""` es "no es repo".
---@type { cwd: string?, name: string?, pending: string? }
statusline.branch_cache = {}

---Base highlight groups referenced directly by name in the statusline.
---They are (re)linked on setup and on every ColorScheme change.
---@type table<string, string>
statusline.base_highlights = {
	StatusLinePath = "Directory",
	StatusLineGitBranch = "Special",
	StatusLineLSP = "Special",
	StatusLineWordCount = "Comment",
	StatusLinePosition = "Comment",
	StatusLineSeparator = "Comment",
}

---Escape text so it is not interpreted as a statusline item (e.g. a literal %).
---@param s string
---@return string
local function escape(s)
	return (s:gsub("%%", "%%%%"))
end

---Resuelve un grupo de highlight / color hex a un número de color.
---@param hl_or_color string
---@param color_type? "bg"|"fg"
---@return integer? color
local function resolve_color(hl_or_color, color_type)
	if hl_or_color:sub(1, 1) == "#" then
		return tonumber(hl_or_color:sub(2), 16)
	end
	local src_hl = vim.api.nvim_get_hl(0, { name = hl_or_color })
	if src_hl.link then -- handle highlight links
		src_hl = vim.api.nvim_get_hl(0, { name = src_hl.link })
	end
	local normal_hl = vim.api.nvim_get_hl(0, { name = "Normal" })
	local key = (color_type == "bg") and "bg" or "fg"
	return src_hl[key] or normal_hl[key] or src_hl.fg or normal_hl.fg
end

---Luminancia relativa (0-255) para elegir texto oscuro/claro sobre un color.
---@param color integer
---@return boolean bright
local function is_bright(color)
	local r = math.floor(color / 0x10000) % 0x100
	local g = math.floor(color / 0x100) % 0x100
	local b = color % 0x100
	return (0.2126 * r + 0.7152 * g + 0.0722 * b) > 128
end

---Safely get an icon from mini.icons (it is an optional dependency).
---@param category string
---@param name string
---@return string icon, string hl, boolean|nil is_default
local function mini_get(category, name)
	local ok, MiniIcons = pcall(require, "mini.icons")
	if not ok then
		return "", "Special", true
	end
	local icon, hl, is_default = MiniIcons.get(category, tostring(name))
	return icon or "", hl or "Special", is_default
end

---¿El grupo no existe o quedó vacío tras un `:hi clear`? (hlexists devuelve 1
---también para grupos vaciados, así que hay que mirar sus atributos)
---@param hl_name string
---@return boolean
local function hl_is_empty(hl_name)
	return next(vim.api.nvim_get_hl(0, { name = hl_name })) == nil
end

---Crea/actualiza un grupo solo si la definición cambió o el grupo ya no existe.
---@param hl_name string
---@param def table
---@return string
local function ensure_highlight(hl_name, def)
	local changed = not vim.deep_equal(statusline.highlight_definitions[hl_name], def)
	statusline.highlight_definitions[hl_name] = def

	-- Skip nvim_set_hl on redraws when nothing changed and the group still exists
	if changed or hl_is_empty(hl_name) then
		statusline.create_or_update_hl(hl_name, def)
	end

	return hl_name
end

---@param name string
---@param hl_or_color string
---@param color_type? "bg"|"fg"
---@param bold? boolean
---@return string
function statusline.define_highlight(name, hl_or_color, color_type, bold)
	return ensure_highlight("Statusline" .. name, {
		kind = "fg",
		name = name,
		hl_or_color = hl_or_color,
		color_type = color_type,
		bold = bold,
	})
end

---Bloque de color sólido (bg = color del grupo origen, fg = texto con contraste).
---Se usa para el chip del modo, tipo NvChad.
---@param name string
---@param hl_or_color string
---@return string
function statusline.define_block_highlight(name, hl_or_color)
	return ensure_highlight("Statusline" .. name, {
		kind = "block",
		name = name,
		hl_or_color = hl_or_color,
	})
end

---Texto con color y sin fondo (bg = NONE). Por defecto en bold.
---Se usa para el modo: cambia solo el color de la letra.
---@param name string
---@param hl_or_color string
---@param bold? boolean (por defecto true)
---@return string
function statusline.define_text_highlight(name, hl_or_color, bold)
	return ensure_highlight("Statusline" .. name, {
		kind = "text",
		name = name,
		hl_or_color = hl_or_color,
		bold = bold ~= false,
	})
end

-- Function to create or update a highlight
function statusline.create_or_update_hl(hl_name, def)
	local normal_hl = vim.api.nvim_get_hl(0, { name = "Normal" })

	if def.kind == "text" then
		-- Solo color de letra (+ bold), SIN fondo: hereda el bg de lo que haya detrás
		local color = resolve_color(def.hl_or_color, def.color_type) or normal_hl.fg
		vim.api.nvim_set_hl(0, hl_name, {
			fg = color and ("#%06x"):format(color) or nil,
			bg = nil,
			bold = def.bold ~= false,
		})
		return
	end

	if def.kind == "block" then
		local color = resolve_color(def.hl_or_color, def.color_type)
		if color == nil then
			color = normal_hl.fg or 0x888888
		end
		-- Texto oscuro sobre colores claros y claro sobre colores oscuros
		vim.api.nvim_set_hl(0, hl_name, {
			bg = ("#%06x"):format(color),
			fg = is_bright(color) and "#0b0d12" or "#ffffff",
			bold = true,
		})
		return
	end

	local bg_hl = vim.api.nvim_get_hl(0, { name = "StatusLine" })
	local fg_color

	if def.hl_or_color:sub(1, 1) == "#" then
		fg_color = def.hl_or_color
	else
		local color = resolve_color(def.hl_or_color, def.color_type)
		fg_color = color and ("#%06x"):format(color) or "#ffffff"
	end

	vim.api.nvim_set_hl(0, hl_name, {
		bg = (bg_hl.bg ~= nil) and ("#%06x"):format(bg_hl.bg) or normal_hl.bg,
		fg = fg_color,
		bold = def.bold or false,
	})
end

-- Function to reload all defined highlights
function statusline.reload_highlights()
	for hl_name, def in pairs(statusline.highlight_definitions) do
		statusline.create_or_update_hl(hl_name, def)
	end
	for hl_name, link in pairs(statusline.base_highlights) do
		vim.api.nvim_set_hl(0, hl_name, { link = link })
	end
end

-- Function to setup the module
function statusline.init()
	-- Link the base groups right away
	statusline.reload_highlights()

	-- Set up autocommand to reload highlights on colorscheme change
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = vim.api.nvim_create_augroup("StatuslineHighlightReload", { clear = true }),
		callback = statusline.reload_highlights,
	})

	statusline.attach_codecompanion_autocmd()

	-- Al volver a la ventana, refrescar la rama de git (puede haber cambiado)
	vim.api.nvim_create_autocmd({ "FocusGained", "DirChanged" }, {
		group = vim.api.nvim_create_augroup("StatuslineBranchRefresh", { clear = true }),
		callback = function()
			statusline.branch_cache = {}
		end,
	})
end

-- Etiquetas del modo + color de la letra (sin fondo, en bold)
local mode_map = {
	-- stylua: ignore start
	["n"]      = { "NORMAL",   "Function"  },
	["nt"]     = { "NORMAL",   "Function"  },
	["ntT"]    = { "NORMAL",   "Function"  },
	["no"]     = { "PENDING",  "Keyword"   },
	["nov"]    = { "PENDING",  "Keyword"   },
	["noV"]    = { "PENDING",  "Keyword"   },
	["no\x16"] = { "PENDING",  "Keyword"   },
	["v"]      = { "VISUAL",   "Statement" },
	["V"]      = { "V-LINE",   "Statement" },
	["\x16"]   = { "V-BLOCK",  "Statement" },
	["s"]      = { "SELECT",   "Statement" },
	["S"]      = { "S-LINE",   "Statement" },
	["\x13"]   = { "S-BLOCK",  "Statement" },
	["i"]      = { "INSERT",   "String"    },
	["ic"]     = { "INSERT",   "String"    },
	["ix"]     = { "INSERT",   "String"    },
	["R"]      = { "REPLACE",  "Error"     },
	["Rc"]     = { "REPLACE",  "Error"     },
	["Rx"]     = { "REPLACE",  "Error"     },
	["Rv"]     = { "REPLACE",  "Error"     },
	["Rvc"]    = { "REPLACE",  "Error"     },
	["Rvx"]    = { "REPLACE",  "Error"     },
	["c"]      = { "COMMAND",  "Number"    },
	["cv"]     = { "COMMAND",  "Number"    },
	["r"]      = { "PROMPT",   "Number"    },
	["rm"]     = { "MORE",     "Number"    },
	["r?"]     = { "CONFIRM",  "Number"    },
	["!"]      = { "SHELL",    "Special"   },
	["t"]      = { "TERMINAL", "Special"   },
	-- stylua: ignore end
}

-- Modo actual: solo cambia el COLOR DE LA LETRA (bold, sin fondo).
-- Si prefieres el chip con fondo sólido, cambia esta línea por:
--   statusline.define_block_highlight("Mode" .. info[1], info[2])
---@return string
local function get_mode()
	local m = vim.api.nvim_get_mode().mode
	local info = mode_map[m] or mode_map[m:sub(1, 1)] or { "UNKNOWN", "Comment" }
	local hl = statusline.define_text_highlight("Mode" .. info[1], info[2])
	return string.format("%%#%s# %s", hl, info[1])
end

-- Icono + NOMBRE del archivo (la ruta la aporta el directorio de la derecha)
---@return string
local function get_filename()
	if vim.bo.filetype == "intro" then
		return ""
	end
	-- Solo buffers con ruta real (evita nombres vacíos / scratch / terminals)
	local file = vim.fn.expand("%:p")
	if file == "" or vim.bo.buftype ~= "" then
		return ""
	end

	-- Path relativo al CWD: lo deja disponible por compatibilidad (arrow.nvim, etc.)
	local cwd = vim.uv.cwd() --[[@as string]]
	local relative_path = file
	if cwd ~= "" and file:sub(1, #cwd + 1) == cwd .. "/" then
		relative_path = file:sub(#cwd + 2)
	end
	vim.b.filename_statusline = relative_path

	local name = vim.fn.fnamemodify(file, ":t")
	local icon, hl, is_default = mini_get("file", name)
	icon = is_default and "" or icon
	hl = statusline.define_highlight("Fileicon", hl)

	local icon_part = (icon ~= "") and (icon .. " ") or ""
	return string.format(" %%#%s#%s%%#StatusLine#%s ", hl, icon_part, escape(name))
end

---Nombre de la rama actual, cacheado por cwd y obtenido de forma asíncrona.
---Se puede sobreescribir definiendo `vim.b.git_branch`.
---@return string
local function get_branch()
	local explicit = vim.b.git_branch
	if explicit then
		return explicit
	end

	local cwd = vim.uv.cwd() --[[@as string]]
	local cache = statusline.branch_cache
	-- Cache por cwd: también cachea el "no soy un repo" (name == "") para no
	-- lanzar un proceso `git` en cada redraw
	if cache.cwd == cwd and cache.name ~= nil then
		return cache.name
	end
	-- Ya hay una petición en curso para este cwd: no lanzar otra
	if cache.pending == cwd then
		return ""
	end
	cache.pending = cwd

	vim.system({ "git", "-C", cwd, "rev-parse", "--abbrev-ref", "HEAD" }, { text = true }, function(obj)
		local out = (obj.stdout or ""):gsub("%s+$", "")
		local branch = (obj.code == 0 and out ~= "") and out or ""

		local current = statusline.branch_cache
		if current.pending == cwd then
			current.pending = nil
		end
		-- Evita pisar el resultado si el cwd cambió mientras esperábamos
		if vim.uv.cwd() ~= cwd then
			return
		end
		current.cwd = cwd
		current.name = branch
		vim.schedule(function()
			vim.cmd("redrawstatus")
		end)
	end)

	-- Resultado todavía no disponible (asíncrono)
	return ""
end

---@return string
local function get_git_status()
	local minidiff = vim.b.minidiff_summary
	local branch_name = get_branch()
	if branch_name == "" and not minidiff then
		return ""
	end
	if not minidiff then
		return string.format("%%#StatusLineGitBranch#  %s ", escape(branch_name))
	end
	-- this is a modfified logic from NvChad statusline ui (thank you) to show only if > 0.
	-- Define custom highlight groups for git status

	local added_hl = statusline.define_highlight("GitAdded", "MiniDiffSignAdd")
	local changed_hl = statusline.define_highlight("GitChanged", "MiniDiffSignChange")
	local removed_hl = statusline.define_highlight("GitRemoved", "MiniDiffSignDelete")
	-- Use the new highlight groups
	local added = minidiff.add and minidiff.add ~= 0 and string.format("%%#%s# +%d", added_hl, minidiff.add) or ""
	local changed = minidiff.change
			and minidiff.change ~= 0
			and string.format("%%#%s# ~%d", changed_hl, minidiff.change)
		or ""
	local removed = minidiff.delete
			and minidiff.delete ~= 0
			and string.format("%%#%s# -%d", removed_hl, minidiff.delete)
		or ""
	return string.format("%%#StatusLineGitBranch#  %s %s%s%s", escape(branch_name), added, changed, removed)
end

-- Function to get the LSP status
---@return string
local function get_lsp_status()
	-- Solo los clientes adjuntos al buffer actual
	local clients = vim.lsp.get_clients({ bufnr = 0 })
	if #clients == 0 then
		return ""
	end
	local names = {}
	for _, client in ipairs(clients) do
		table.insert(names, escape(client.name))
	end
	return string.format(" %%#StatusLineLSP#LSP ~ %s ", table.concat(names, ", "))
end

-- ============================================================
-- Componentes OPCIONALES: no forman parte del layout actual
--   layout: [modo] [archivo] [git] || [diag] [LSP] [Ln,Col] [dir]
-- Para usarlos, agrégalos en statusline.build()
-- ============================================================

local function python_env()
	if vim.bo.filetype == "python" then
		local venv = os.getenv("CONDA_DEFAULT_ENV") or os.getenv("VIRTUAL_ENV")
		if venv then
			-- Check if venv is in .virtualenvs directory
			if string.match(venv, "/%.virtualenvs/") then
				venv = vim.fn.fnamemodify(venv, ":t")
			else
				-- Get parent directory of .venv
				venv = vim.fn.fnamemodify(venv, ":h:t")
			end
			return string.format("%%#StatusLineLSP# [󰩪 %s]", venv)
		end
	end
	return ""
end

local function getDiffSource()
	local buf_id = vim.api.nvim_get_current_buf()
	local diff_summary = vim.b[buf_id].minidiff_summary
	if not diff_summary then
		return ""
	end

	local diff_source = diff_summary.source_name

	local diffIcon = {
		git = " ",
		codecompanion = " ", -- 
	}

	return string.format("%%#StatusLineLSP#%s", diffIcon[diff_source] or "")
end

local model_patterns = {
	{
		match = "claude",
		handle = function(model)
			local variant = model:match("claude%-3%-5%-(%w+)") or model:match("claude%-3%-(%w+)")
			return variant and variant:gsub("sonnet", "sonnet3.5"):gsub("haiku", "haiku3") or model
		end,
	},
	{
		match = "llama",
		handle = function(model)
			local version, size = model:match("llama%-(%d+%.%d)%-(%w+)")
			return version and string.format("llama-%s-%s", version, size) or model
		end,
	},
	{
		match = "gpt%-4o",
		handle = function(model)
			return model == "gpt-4o-mini" and model or "gpt-4o"
		end,
	},
	{
		match = "o1%-",
		handle = function(model)
			return model
		end,
	},
}

local function truncate_model_name(model)
	for _, pattern in ipairs(model_patterns) do
		if model:match(pattern.match) then
			return pattern.handle(model)
		end
	end
	return model
end

-- Table to store LLM information for each buffer
---@type table
local llm_info = {}
local processing = false

---Registra (una sola vez) los autocmds de CodeCompanion que alimentan la statusline.
---Nota: esto se llama desde `statusline.init()`, NUNCA dentro del render.
function statusline.attach_codecompanion_autocmd()
	local group = vim.api.nvim_create_augroup("StatuslineCodeCompanion", { clear = true })
	vim.api.nvim_create_autocmd("User", {
		group = group,
		pattern = {
			"CodeCompanionChatAdapter",
			"CodeCompanionChatModel",
			"CodeCompanionRequest*",
		},
		callback = function(args)
			if args.match == "CodeCompanionRequestStarted" then
				processing = true
			elseif args.match == "CodeCompanionRequestFinished" then
				processing = false
			elseif not vim.tbl_isempty(args.data) then
				local bufnr = args.data.bufnr
				llm_info[bufnr] = llm_info[bufnr] or {}
				if args.match == "CodeCompanionChatAdapter" and args.data.adapter then
					llm_info[bufnr].name = args.data.adapter.name
				elseif args.match == "CodeCompanionChatModel" and args.data.model then
					llm_info[bufnr].model = truncate_model_name(args.data.model)
				end
			end
			vim.cmd("redrawstatus")
		end,
	})
end

-- Function to get the LLM status for CodeCompanion
---@return string
local function get_codecompanion_status()
	local bufnr = vim.api.nvim_get_current_buf()
	local info = llm_info[bufnr]

	if not info or not info.name then
		return ""
	end

	local icon, hl
	if processing then
		icon = "✨"
		hl = statusline.define_highlight("CodeCompanionProcessing", "Special")
	else
		local got_icon, got_hl, is_default = mini_get("lsp", info.name)
		-- la categoría "lsp" de mini.icons es de *kinds*, no de clientes:
		-- si no hay icono propio usamos el nombre del adapter como texto
		icon = is_default and info.name or got_icon
		hl = statusline.define_highlight("CodeCompanionLSP", got_hl)
	end

	local llm_name = string.format("%%#%s#%s%%*", hl, icon or info.name)
	local model_info = info.model and ("- " .. info.model) or ""
	local status = llm_name .. model_info
	return vim.bo.filetype == "codecompanion" and string.format("%%#StatusLineLSP#|%s|", status) or ""
end

-- Function to get diagnostics count with improved efficiency
---@return string
local function get_diagnostics()
	if not vim.diagnostic.is_enabled() or vim.bo.filetype == "intro" then
		return ""
	end
	local diagnostics = vim.diagnostic.get(0)
	if #diagnostics == 0 then
		return ""
	end

	---@type table<number, number>
	local counts = { 0, 0, 0, 0 }
	for _, d in ipairs(diagnostics) do
		counts[d.severity] = (counts[d.severity] or 0) + 1
	end

	-- Iconos definidos por el usuario/colorscheme (vim.diagnostic.config().signs.text)
	local signs = (vim.diagnostic.config().signs or {}).text or {}
	local severities = { "Error", "Warn", "Info", "Hint" }
	local result = {}

	for i, severity in ipairs(severities) do
		if counts[i] > 0 then
			local hl = statusline.define_highlight(severity, "Diagnostic" .. severity)
			-- signs.text trae un espacio de relleno: lo quitamos y lo añadimos nosotros
			local icon = (signs[i] or severity:sub(1, 1)):gsub("%s+$", "")
			table.insert(result, string.format("%%#%s#%s %d", hl, escape(icon), counts[i]))
		end
	end

	return " " .. table.concat(result, " ")
end

-- Function to get word count for markdown files
---@return string
local function get_word_count()
	if vim.bo.filetype == "markdown" or vim.bo.filetype == "codecompanion" then
		if vim.fn.expand("%:p:h") == vim.fn.expand("$HOME/.local/share/nvim/parrot/chats") then
			---@type number, integer, integer, integer
			local word_count, line_count, char_count, token_count
			word_count = vim.fn.wordcount().words
			line_count = vim.fn.line("$")
			char_count = vim.fn.line2byte(line_count + 1) - 1
			token_count = math.floor(char_count / 4) -- approximate token count, assuming 4 characters per token
			return string.format(" %%#StatusLineWordCount#%d words, %d tokens ", word_count, token_count)
		else
			local word_count = vim.fn.wordcount().words
			return string.format(" %%#StatusLineWordCount#%d words ", word_count)
		end
	end
	return ""
end

--- TODO: refactor this to use the new APIs from Arrow
---@return string
local function arrow_knot()
	-- Check if arrow.nvim is loaded
	if vim.g.arrow_enabled == nil then
		return ""
	end
	---@type table, string, table, boolean
	local index_keys, current_file, arrow_files, file_in_arrow
	index_keys = { "a", "f", "g" } -- Define the index keys
	current_file = vim.b.filename_statusline
	arrow_files = vim.g.arrow_filenames or {}
	-- Check if current file is in the Arrow list
	file_in_arrow = false
	for _, filename in ipairs(arrow_files) do
		if filename == current_file then
			file_in_arrow = true
			break -- Found it, no need to continue the loop
		end
	end

	if not file_in_arrow then
		return ""
	end -- Only proceed if file is in the list
	local total_items = #arrow_files

	if total_items == 0 then
		return ""
	end

	local icon = { "󱡁 " }
	for index = 1, math.min(total_items, #index_keys) do -- Iterate up to a maximum of 3 (whatever is less)
		local hl
		if arrow_files[index] == current_file then
			hl = statusline.define_highlight("ArrowCurrentFile", "Error", nil, true)
		else
			hl = "StatusLine"
		end

		table.insert(icon, string.format("%%#%s#%s", hl, index_keys[index]))
	end

	return table.concat(icon, "")
end

-- funtion for seprator
---@param sep string
---@param hl string
---@param func function
---@return string
local function get_sep(sep, hl, func)
	local content = func()
	if content == "" then
		return ""
	end
	return string.format("%%#%s#%s", hl, sep)
end

-- Ln, Col (formato "Ln 1, Col 5")
---@return string
local function get_line_col()
	local cursor = vim.api.nvim_win_get_cursor(0)
	return string.format(" %%#StatusLinePosition#Ln %d, Col %d ", cursor[1], cursor[2] + 1)
end

-- Nombre del directorio de trabajo (extremo derecho)
---@return string
local function get_dir()
	local cwd = vim.uv.cwd()
	if not cwd or cwd == "" then
		return ""
	end
	local name = vim.fn.fnamemodify(cwd, ":t")
	if name == "" then
		name = cwd -- raíz del filesystem
	end
	-- Para directorios mini.icons siempre devuelve una carpeta (aunque sea la genérica)
	local icon, hl = mini_get("directory", name)
	hl = statusline.define_highlight("DirIcon", hl)
	local icon_part = (icon ~= "") and (icon .. " ") or ""
	return string.format(" %%#%s#%s%%#StatusLinePath#%s ", hl, icon_part, escape(name))
end

-- Setup the statusline
function statusline.active()
	local ok, out = pcall(statusline.build)
	if ok then
		return out
	end
	-- Nunca dejar la statusline rota: mostrar el error y seguir funcionando
	vim.schedule(function()
		vim.notify("[statusline] " .. tostring(out), vim.log.levels.ERROR)
	end)
	return "%#ErrorMsg# statusline error %#StatusLine#"
end

---Layout actual:
---  IZQUIERDA: [modo] [archivo] [git]
---  DERECHA  : [diag] [LSP] [Ln,Col] [directorio]
---@return string
function statusline.build()
	local left = table.concat({
		get_mode(),
		"%<", -- si no cabe, se trunca a partir de aquí (nombre de archivo)
		get_filename(),
		get_git_status(),
	})
	local right = table.concat({
		get_diagnostics(),
		get_lsp_status(),
		get_line_col(),
		get_dir(),
	})
	return left .. "%=" .. right
end

-- Init: highlights base + autocmds, y activar la statusline
statusline.init()
vim.o.statusline = "%!v:lua.statusline.active()"
return statusline
