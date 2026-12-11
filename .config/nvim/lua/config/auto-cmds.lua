-- Highlight when yanking (copying) text
vim.api.nvim_create_autocmd("TextYankPost", {
	group = vim.api.nvim_create_augroup("highlight_yank", { clear = true }),
	callback = function()
		vim.highlight.on_yank({
			higroup = "IncSearch", -- The highlight group to use (e.g., IncSearch, Visual)
			timeout = 200, -- Duration of the highlight in milliseconds
		})
	end,
})
