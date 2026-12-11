local keymap = vim.keymap
local opts = { noremap = true, silent = true }

-- dont copy x
keymap.set("n", "x", '"_x', opts)

-- shortcuts
keymap.set("n", "<leader>w", "<cmd>w<CR>", opts)
keymap.set("n", "<leader>q", "<cmd>q<CR>", opts)
keymap.set("n", "<leader>wq", "<cmd>wq<CR>", opts)

-- select all
keymap.set("n", "<C-a>", "gg<S-v>G", opts)

-- move with  j k l ;
keymap.set({ "n", "v" }, "j", "h", opts)
keymap.set({ "n", "v" }, "k", "j", opts)
keymap.set({ "n", "v" }, "l", "k", opts)
keymap.set({ "n", "v" }, ";", "l", opts)

-- scroll lock
keymap.set("n", "<leader>to", function()
	vim.opt.scrolloff = 999 - vim.o.scrolloff
end)
