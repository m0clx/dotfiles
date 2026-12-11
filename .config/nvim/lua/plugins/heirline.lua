local status_ok_heirline, heirline = pcall(require, "heirline")
local status_ok_components, lib = pcall(require, "heirline-components.all")

if not status_ok_heirline or not status_ok_components then
	return
end

local opts = {
	tabline = { -- UI upper bar
		lib.component.tabline_conditional_padding(),
		lib.component.tabline_buffers({ hl = { bold = false } }),
		lib.component.fill({ hl = { bg = "tabline_bg" } }),
		lib.component.tabline_tabpages({ hl = { bold = false } }),
	},
}

lib.init.subscribe_to_events()
heirline.load_colors(lib.hl.get_colors())
heirline.setup(opts)

local map = vim.keymap.set
local options = { noremap = true, silent = true }

map("n", "<Tab>", ":bnext<CR>", options)
map("n", "<leader>c", ":bdelete<CR>", options)
