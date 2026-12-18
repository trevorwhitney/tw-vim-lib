local very_lazy = require("tw.plugin-events").very_lazy()

return {
	{
		"folke/sidekick.nvim",
		event = very_lazy,
		cond = function()
			return require("tw.config").get().lsp_support
		end,
		dependencies = { "neovim/nvim-lspconfig" },
		opts = {
			cli = { watch = false },
			nes = {
				debounce = 200,
				-- A jump mark briefly leaves Insert mode and retriggers NES.
				jumplist = false,
				trigger = { events = { "TextChangedI", "TextChanged", "ModeChanged i:n", "User SidekickNesDone" } },
				clear = { events = { "TextChangedI" } },
			},
		},
		config = function(_, opts)
			local sidekick = require("sidekick")
			sidekick.setup(opts)
			local inline_completion = vim.lsp.inline_completion
			if inline_completion then
				vim.api.nvim_create_autocmd("LspAttach", {
					group = vim.api.nvim_create_augroup("TwCopilotInlineCompletion", { clear = true }),
					callback = function(event)
						local client = vim.lsp.get_client_by_id(event.data.client_id)
						if
							client
							and client.name == "copilot"
							and client:supports_method("textDocument/inlineCompletion", event.buf)
						then
							inline_completion.enable(true, { bufnr = event.buf })
						end
					end,
				})
			end
			vim.lsp.enable("copilot")
			vim.keymap.set("n", "<Tab>", function()
				if not sidekick.nes_jump_or_apply() then
					vim.api.nvim_feedkeys(vim.keycode("<C-i>"), "n", false)
				end
			end, { desc = "Jump to or apply next edit suggestion" })
			vim.keymap.set({ "n", "i" }, "<M-Tab>", function()
				local blink = package.loaded["blink.cmp"]
				if blink then
					blink.hide()
				end
				if not sidekick.nes_jump_or_apply() and inline_completion then
					inline_completion.get()
				end
			end, { desc = "Jump to or apply the Copilot prediction" })
			vim.keymap.set({ "n", "i" }, "<F6>", function()
				require("sidekick.nes").update()
			end, { desc = "Request a Copilot next edit" })
		end,
	},
	{
		"MeanderingProgrammer/render-markdown.nvim",
		ft = "markdown",
		opts = { latex = { enabled = false } },
	},
	{ "HakonHarnes/img-clip.nvim", event = very_lazy },
}
