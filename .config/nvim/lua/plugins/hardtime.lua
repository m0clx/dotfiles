-- hardtime.nvim adaptado a mi layout jkl; (en vez de hjkl)
--
--   tecla  ->  movimiento nativo
--   j      ->  h  (izquierda)
--   k      ->  j  (abajo)
--   l      ->  k  (arriba)
--   ;      ->  l  (derecha)
--
-- Nota: mis mapas solo estan en modo normal y visual, asi que en
-- operator-pending (tras d/c/y) siguen mandando el hjkl nativo.

local hardtime = require("hardtime")

-- Los mensajes "You pressed the X key too soon! ..." los genera el propio
-- plugin (hardcodeados en el handler), asi que hay que reescribirlos aqui
-- en el callback: indican la direccion real de MI tecla.
local motion_msg = {
	["j"] = " Use b/B/ge/gE/F/T/0 to move left.",
	["h"] = " Use b/B/ge/gE/F/T/0 to move left.",
	["k"] = " Use [count]k or CTRL-D to scroll down.",
	["l"] = " Use [count]l or CTRL-U to scroll up.",
	[";"] = " Use w/W/e/E/f/t/$ to move right.",
}

hardtime.setup({
	-- Teclas restringidas: si las pulsas muchas veces seguidas te las bloquea.
	-- hardtime captura tus keymaps con nvim_get_keymap y devuelve el rhs, asi
	-- que al permitir la tecla el mapa j->h / ;->l se aplica igualmente.
	restricted_keys = {
		["j"] = { "n", "x" }, -- izquierda
		["k"] = { "n", "x" }, -- abajo
		["l"] = { "n", "x" }, -- arriba
		[";"] = { "n", "x" }, -- derecha
		["h"] = { "n", "x" }, -- h nativo (izquierda)
		["+"] = { "n", "x" },
		["gj"] = { "n", "x" },
		["gk"] = { "n", "x" },
		["<C-M>"] = { "n", "x" },
		["<C-N>"] = { "n", "x" },
		["<C-P>"] = { "n", "x" },
	},

	-- Pistas (hints). Se comparan contra las teclas QUE SE ESCRIBEN, no contra
	-- el movimiento resultante, por eso hay que traducirlas. Las que no
	-- aparecen aqui se mantienen tal cual vienen por defecto.
	hints = {
		-- asumen hjkl: desactivadas
		["%D1[hjkl]"] = false,
		["[kj][%^_]"] = false,
		["%D[j+]O"] = false,
		["[^fFtT]li"] = false,
		["[^dcy=]f.h"] = false,
		["[^dcy=]F.l"] = false,
		["[^dcy=]T.h"] = false,
		["[^dcy=]t.l"] = false,
		["V%d[kj][dcy=<>]"] = false,
		['V%d[kj]".[dy]'] = false,
		["V%d%d[kj][dcy=<>]"] = false,
		['V%d%d[kj]".[dy]'] = false,

		-- equivalentes con mi layout
		["%D1[hjkl;]"] = {
			message = function(keys)
				return "Use " .. keys:sub(3, 3) .. " instead of " .. keys:sub(2, 3)
			end,
			length = 3,
		},
		-- l = arriba, k = abajo
		["[lk][%^_]"] = {
			message = function(key)
				return "Use "
					.. (key:sub(1, 1) == "l" and "-" or "<CR> or +")
					.. " instead of "
					.. key
			end,
			length = 2,
		},
		-- k = abajo
		["%D[k+]O"] = {
			message = function(keys)
				return "Use o instead of " .. keys:sub(2)
			end,
			length = 3,
		},
		-- ; = derecha
		["[^fFtT];i"] = {
			message = function(keys)
				return "Use a instead of " .. keys:sub(2)
			end,
			length = 3,
		},
		-- tras f/F/t/T: j = izquierda, ; = derecha
		["[^dcy=]f.j"] = {
			message = function(keys)
				return "Use t" .. keys:sub(3, 3) .. " instead of " .. keys:sub(2)
			end,
			length = 4,
		},
		["[^dcy=]F.;"] = {
			message = function(keys)
				return "Use T" .. keys:sub(3, 3) .. " instead of " .. keys:sub(2)
			end,
			length = 4,
		},
		["[^dcy=]T.j"] = {
			message = function(keys)
				return "Use f" .. keys:sub(3, 3) .. " instead of " .. keys:sub(2)
			end,
			length = 4,
		},
		["[^dcy=]t.;"] = {
			message = function(keys)
				return "Use F" .. keys:sub(3, 3) .. " instead of " .. keys:sub(2)
			end,
			length = 4,
		},
		-- modo visual con conteo: l = arriba, k = abajo
		["V%d[lk][dcy=<>]"] = {
			message = function(keys)
				return "Use " .. keys:sub(4, 4) .. keys:sub(2, 3) .. " instead of " .. keys
			end,
			length = 4,
		},
		['V%d[lk]".[dy]'] = {
			message = function(keys)
				return "Use " .. keys:sub(4, 6) .. keys:sub(2, 3) .. " instead of " .. keys
			end,
			length = 6,
		},
		["V%d%d[lk][dcy=<>]"] = {
			message = function(keys)
				return "Use " .. keys:sub(5, 5) .. keys:sub(2, 4) .. " instead of " .. keys
			end,
			length = 5,
		},
		['V%d%d[lk]".[dy]'] = {
			message = function(keys)
				return "Use " .. keys:sub(4, 6) .. keys:sub(2, 3) .. " instead of " .. keys
			end,
			length = 7,
		},
	},

	callback = function(text)
		local key = text:match("^You pressed the (.-) key too soon!")
		if key and motion_msg[key] then
			text = "You pressed the "
				.. key
				.. " key too soon!"
				.. motion_msg[key]
		end
		vim.notify(text, vim.log.levels.WARN, { title = "Hardtime", timeout = 3000 })
	end,
})
