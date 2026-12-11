-- Calling main neovim configuration
require("config.options")
require("config.auto-cmds")
require("config.keymaps")
require("statusline")
-- require("statuscolumn")

-- Setup vimpack
require("pack")

-- Calling plugins
require("plugins.autopairs")
require("plugins.conform")
require("plugins.telescope")
require("plugins.colorscheme")
require("plugins.rainbow")
require("plugins.treesitter")
require("plugins.blink")
require("plugins.mini")
require("plugins.neo-tree")
require("plugins.heirline")
require("plugins.hardtime")

-- Setup LSP
require("plugins.lsp.lsp-config")
require("plugins.lsp.mason")

-- Theme & Cursor Line
vim.cmd("colorscheme tokyonight-night")
vim.api.nvim_set_hl(0, "CursorLine", { bg = "NONE" })
vim.api.nvim_set_hl(0, "CursorLineNr", { fg = "#eeeeee", bold = false })
