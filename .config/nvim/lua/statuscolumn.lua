-- the bare bone of this statuscolumn plugin is borrowed from: LazyVim:
-- https://github.com/LazyVim/LazyVim
local M = {}

-- Expone el modulo como global para usarlo desde 'statuscolumn' y 'foldtext':
--   %!v:lua.statuscolumn.statuscolumn()
_G.statuscolumn = M

-- Highlight groups de la statuscolumn.
-- Se definen en funcion para poder volver a aplicarlas tras cada :colorscheme
-- (hi clear borra los grupos que creamos nosotros).
function M.define_highlights()
	-- highlight groups for the gradual line numbers highlight
	vim.api.nvim_set_hl(0, "LineNr0", { fg = "#a6c7e0", bold = true }) -- Current line (light blue)
	vim.api.nvim_set_hl(0, "LineNr1", { fg = "#8da6b6" }) -- Lines ±1 (teal)
	vim.api.nvim_set_hl(0, "LineNr2", { fg = "#c9b18a" }) -- Lines ±2 (golden brown)
	vim.api.nvim_set_hl(0, "LineNr3", { fg = "#8c6a87" }) -- Lines ±3 (muted pink)
	vim.api.nvim_set_hl(0, "LineNr4", { fg = "#53546d" }) -- Lines ±4 and beyond (dark purple)

	-- número de línea durante la selección visual
	vim.api.nvim_set_hl(0, "StatusColumnNumber", { link = "Constant" })
end

--This code below regarding statuscolumn was borrowed from LazyVim.
--credit to folke/LazyVim https://github.com/LazyVim/LazyVim
-- Returns a list of regular and extmark signs sorted by priority (low to high)
---@alias Sign {name:string, text:string, texthl:string, priority:number}

-- Returns a list of regular and extmark signs sorted by priority (low to high)
---@return Sign[]
---@param buf number
---@param lnum number
function M.get_signs(buf, lnum)
	-- Get regular signs
	---@type Sign[]
	local signs = {}

	-- Get extmark signs
	local extmarks = vim.api.nvim_buf_get_extmarks(
		buf,
		-1,
		{ lnum - 1, 0 },
		{ lnum - 1, -1 },
		{ details = true, type = "sign" }
	)
	for _, extmark in pairs(extmarks) do
		signs[#signs + 1] = {
			name = extmark[4].sign_hl_group or extmark[4].sign_name or "",
			text = extmark[4].sign_text,
			texthl = extmark[4].sign_hl_group,
			priority = extmark[4].priority,
		}
	end

	-- Sort by priority
	table.sort(signs, function(a, b)
		return (a.priority or 0) < (b.priority or 0)
	end)

	return signs
end

-- Cache de marcas: getmarklist() (global) es caro y se llama por cada línea que
-- se dibuja. TTL corto: cualquier cambio de marca se refleja en <250 ms.
local marks_cache = {}
local MARKS_TTL_MS = 250

---Marcas del buffer + globales, cacheadas por buffer
---@param buf number
---@return table
local function get_marks(buf)
	local now = vim.uv.hrtime() / 1000000
	local cached = marks_cache[buf]
	if cached and (now - cached.time) < MARKS_TTL_MS then
		return cached.list
	end

	local marks = vim.fn.getmarklist(buf)
	vim.list_extend(marks, vim.fn.getmarklist())
	marks_cache[buf] = { time = now, list = marks }
	return marks
end

---@return Sign?
---@param buf number
---@param lnum number
function M.get_mark(buf, lnum)
	for _, mark in ipairs(get_marks(buf)) do
		-- pos = {bufnum, lnum, col, off}
		if mark.pos[1] == buf and mark.pos[2] == lnum and mark.mark:match("[a-zA-Z]") then
			return { text = mark.mark:sub(2), texthl = "DiagnosticHint" }
		end
	end
	return nil
end

---@param sign? Sign
---@param len? number
function M.icon(sign, len)
	sign = sign or {}
	len = len or 2
	local text = vim.fn.strcharpart(sign.text or "", 0, len) ---@type string
	text = text .. string.rep(" ", len - vim.fn.strchars(text))
	return sign.texthl and ("%#" .. sign.texthl .. "#" .. text .. "%*") or text
end

function M.foldtext()
	-- Fuera de un fold (o con foldmethod = manual) no hay nada que dibujar
	if vim.v.foldstart <= 0 or vim.v.foldend < vim.v.foldstart then
		return vim.fn.foldtext()
	end

	local start_line = vim.api.nvim_buf_get_lines(0, vim.v.foldstart - 1, vim.v.foldstart, false)[1] or ""
	local end_line = vim.api.nvim_buf_get_lines(0, vim.v.foldend - 1, vim.v.foldend, false)[1] or ""

	start_line = start_line:gsub("\t", string.rep(" ", vim.bo.tabstop))
	end_line = end_line:gsub("^%s*(.-)%s*$", "%1")

	local fold_length = vim.v.foldend - vim.v.foldstart + 1
	local indent = string.match(start_line, "^%s*")
	local fold_icon = "▼ "
	local fold_info = string.format(" [%d lines] ", fold_length)

	-- clamp: en ventanas estrechas no daría anchuras negativas
	local max_width = math.max(vim.api.nvim_win_get_width(0) - #indent - #fold_icon - #fold_info - 5, 10)
	local truncated_start = string.sub(start_line, #indent + 1, max_width)
	local truncated_end = string.sub(end_line, -20)

	local fold_line = string.format("%s%s%s...%s%s", indent, fold_icon, truncated_start, truncated_end, fold_info)

	return fold_line
end

---Número de líneas visuales que ocupa `lnum` (para dibujar los indicadores ├ / └)
---@param win number ventana que se está dibujando
---@param buf number
---@param lnum number
---@return number
local function get_num_wraps(win, buf, lnum)
	return vim.api.nvim_win_call(win, function()
		local winwidth = vim.api.nvim_win_get_width(0)
		local has_number = vim.wo.number or vim.wo.relativenumber
		local numberwidth = has_number and vim.wo.numberwidth or 0
		local signwidth = (vim.wo.signcolumn ~= "no") and 2 or 0
		-- 'foldcolumn' es una cadena ("0", "auto", "auto:2"): no siempre es número
		local foldwidth = tonumber(vim.wo.foldcolumn) or 0
		local bufferwidth = math.max(winwidth - numberwidth - signwidth - foldwidth - 4, 1)

		local line = vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false)[1] or ""
		return math.floor(vim.fn.strdisplaywidth(line) / bufferwidth)
	end)
end

function M.get_visual_range()
	local start_line = vim.fn.line("v")
	local end_line = vim.fn.line(".")
	-- Swap if selection is made upwards
	if start_line > end_line then
		start_line, end_line = end_line, start_line
	end
	return { start_line, end_line }
end

function M.statuscolumn()
	-- g:statusline_winid solo está definido durante la evaluación del statuscolumn;
	-- si no está (llamada manual), usamos la ventana actual.
	local win = vim.g.statusline_winid or 0
	if win == 0 or not vim.api.nvim_win_is_valid(win) then
		win = vim.api.nvim_get_current_win()
	end
	local buf = vim.api.nvim_win_get_buf(win)
	local is_file = vim.bo[buf].buftype == ""
	local show_signs = vim.wo[win].signcolumn ~= "no"

	-- Components array represents the three parts of the statuscolumn:
	-- [1] = left side (signs/marks)
	-- [2] = middle (line numbers)
	-- [3] = right side (git signs/fold icons)
	local components = { "", "", "" } -- left, middle, right

	if show_signs then
		local signs = M.get_signs(buf, vim.v.lnum)
		---@type Sign?,Sign?,Sign?
		local left, right, fold
		for _, s in ipairs(signs) do
			if s.name and (s.name:find("GitSign") or s.name:find("MiniDiffSign")) then
				right = s
			else
				left = s
			end
		end

		-- Left: mark or non-git sign
		components[1] = M.icon(M.get_mark(buf, vim.v.lnum) or left)
		-- Right: fold icon or git sign (only if file)
		components[3] = is_file and M.icon(fold or right) or ""
	end

	-- They show when either number or relativenumber is true
	local is_num = vim.wo[win].number
	local is_relnum = vim.wo[win].relativenumber

	if vim.v.virtnum < 0 then
		components[2] = "%=│ " -- Truncated lines
	elseif vim.v.virtnum > 0 and (is_num or is_relnum) then
		local num_wraps = get_num_wraps(win, buf, vim.v.lnum)
		components[2] = "%=" .. (vim.v.virtnum == num_wraps and "└ " or "├ ") -- Wrapped lines
	elseif is_num or is_relnum then
		local number_component = ""
		local mode = vim.fn.mode()

		-- Gradual line number highlighting
		-- NOTE: si prefieres sin color gradual, sustituye `gradual` por "" (o por "%#LineNr#")
		local gradual = "%#LineNr#"
		if is_relnum then
			local rel_num = math.abs(vim.v.relnum)
			if vim.v.relnum == 0 then
				gradual = "%#LineNr0#" -- Current line (bold)
			elseif rel_num == 1 then
				gradual = "%#LineNr1#"
			elseif rel_num == 2 then
				gradual = "%#LineNr2#"
			elseif rel_num == 3 then
				gradual = "%#LineNr3#"
			else
				gradual = "%#LineNr4#" -- ±4 y más lejos
			end
		end

		-- visual mode highlighting
		if mode:match("[vV]") then
			local v_range = M.get_visual_range()
			local is_in_range = vim.v.lnum >= v_range[1] and vim.v.lnum <= v_range[2]
			-- en la selección se resalta; fuera de ella mantiene el color gradual
			number_component = is_in_range and "%#StatusColumnNumber#" or gradual
		else
			number_component = gradual
		end

		if vim.fn.has("nvim-0.11") == 1 then
			number_component = number_component .. "%l"
		else
			if vim.v.relnum == 0 then
				number_component = number_component .. (is_num and "%l" or "%r")
			else
				number_component = number_component .. (is_relnum and "%r" or "%l")
			end
		end
		components[2] = "%=" .. number_component .. " "
	else
		components[2] = "%= "
	end

	return table.concat(components, "")
end

---Activa la statuscolumn y el foldtext, y vuelve a aplicar los highlights en
---cada :colorscheme (hi clear borra los grupos que creamos nosotros).
function M.setup()
	M.define_highlights()

	vim.api.nvim_create_autocmd("ColorScheme", {
		group = vim.api.nvim_create_augroup("StatusColumnHighlights", { clear = true }),
		callback = M.define_highlights,
	})

	-- 'statuscolumn' y 'foldtext' esperan una expresión estilo statusline
	vim.o.statuscolumn = "%!v:lua.statuscolumn.statuscolumn()"
	vim.o.foldtext = "%!v:lua.statuscolumn.foldtext()"
end

M.setup()

return M
