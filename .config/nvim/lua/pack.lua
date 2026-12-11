vim.pack.add({
	{ src = "https://github.com/nvim-lua/plenary.nvim" }, --enabled (used by telescope & git_worktree.nvim)
	{ src = "https://github.com/nvim-treesitter/nvim-treesitter", branch = "main" }, --enabled

	{ src = "https://github.com/nvim-telescope/telescope.nvim", branch = "master" }, --enabled
	{ src = "https://github.com/windwp/nvim-autopairs" }, --enabled
	{ src = "https://github.com/stevearc/conform.nvim" },
	{ src = "https://github.com/folke/tokyonight.nvim" },
	{ src = "https://github.com/HiPhish/rainbow-delimiters.nvim" }, -- paréntesis y llaves de colores

	-- File explorer
	{ src = "https://github.com/MunifTanjim/nui.nvim" }, -- componentes de UI (neo-tree)
	{ src = "https://github.com/nvim-neo-tree/neo-tree.nvim", version = vim.version.range("3") }, --enabled
	{ src = "https://github.com/m4xshen/hardtime.nvim" },

	-- UI / statusline / tabline
	{ src = "https://github.com/echasnovski/mini.icons" },
	{ src = "https://github.com/echasnovski/mini.diff" },
	{ src = "https://github.com/rebelot/heirline.nvim" },
	{ src = "https://github.com/zeioth/heirline-components.nvim" },

	-- LSP stack
	{ src = "https://github.com/neovim/nvim-lspconfig" },
	{ src = "https://github.com/mason-org/mason.nvim" },
	{ src = "https://github.com/mason-org/mason-lspconfig.nvim" },
	{ src = "https://github.com/WhoIsSethDaniel/mason-tool-installer.nvim" },

	-- Completion
	{ src = "https://github.com/saghen/blink.cmp", version = "v1.10.2" },
	{ src = "https://github.com/L3MON4D3/LuaSnip", version = "v2.4.1" },
	{ src = "https://github.com/rafamadriz/friendly-snippets" },
	{ src = "https://github.com/kylechui/nvim-surround", version = vim.version.range("4.x") },
})
