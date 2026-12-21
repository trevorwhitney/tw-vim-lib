return {
	{
		"saghen/blink.cmp",
		version = "1.*",
		event = { "InsertEnter", "CmdlineEnter" },
		dependencies = {
			{
				"L3MON4D3/LuaSnip",
				build = "make install_jsregexp",
				dependencies = { "rafamadriz/friendly-snippets" },
			},
			{ "saghen/blink.compat", version = "2.*", opts = {} },
			"davidsierradz/cmp-conventionalcommits",
		},
		opts = {
			enabled = function()
				if vim.b.completion ~= false and vim.startswith(vim.bo.filetype, "dapui_") then
					return "force"
				end
				return true
			end,
			fuzzy = { implementation = "lua" },
			completion = {
				list = { selection = { preselect = false, auto_insert = false } },
				menu = { auto_show = true, border = "rounded", direction_priority = { "n", "s" } },
				documentation = { auto_show = false },
				ghost_text = { enabled = false },
			},
			keymap = {
				preset = "default",
				["<Tab>"] = {
					"accept",
					function(cmp)
						local sidekick = package.loaded.sidekick
						local inline_completion = vim.lsp.inline_completion
						if
							(sidekick and sidekick.nes_jump_or_apply())
							or (inline_completion and inline_completion.get())
						then
							cmp.hide()
							return true
						end
					end,
					"select_and_accept",
					"snippet_forward",
					"fallback",
				},
			},
			snippets = { preset = "luasnip" },
			signature = { enabled = true, trigger = { enabled = false } },
			cmdline = {
				keymap = {
					["<Tab>"] = { "select_and_accept", "show_and_insert_or_accept_single" },
				},
				completion = { menu = { auto_show = true }, ghost_text = { enabled = false } },
			},
			sources = {
				default = { "lsp", "path", "snippets", "buffer" },
				per_filetype = {
					gitcommit = { inherit_defaults = true, "conventionalcommits" },
					["dap-repl"] = { "dap" },
					dapui_watches = { "dap" },
					dapui_hover = { "dap" },
				},
				providers = {
					conventionalcommits = { name = "conventionalcommits", module = "blink.compat.source" },
					dap = { name = "dap", module = "blink.compat.source" },
				},
			},
		},
		config = function(_, opts)
			require("luasnip.loaders.from_lua").lazy_load()
			require("luasnip.loaders.from_vscode").lazy_load()
			require("blink.cmp").setup(opts)
		end,
	},
	{
		"rcarriga/cmp-dap",
		ft = { "dap-repl", "dapui_watches", "dapui_hover" },
		dependencies = { "mfussenegger/nvim-dap", "saghen/blink.compat" },
	},
}
