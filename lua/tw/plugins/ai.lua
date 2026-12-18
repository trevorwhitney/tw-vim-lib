local very_lazy = require("tw.plugin-events").very_lazy()

return {
	{
		"cursortab/cursortab.nvim",
		event = very_lazy,
		build = "cd server && go build",
		opts = {
			provider = { type = "sweep", url = "http://127.0.0.1:8000" },
			keymaps = { accept = false, partial_accept = false },
		},
		config = function(_, opts)
			local cursortab = require("cursortab")
			cursortab.setup(opts)
			vim.keymap.set("n", "<Tab>", function()
				if cursortab.accept() then
					return ""
				end
				return "<Tab>"
			end, { expr = true, desc = "Accept or jump to predicted edit" })
		end,
	},
	{
		"MeanderingProgrammer/render-markdown.nvim",
		ft = "markdown",
		opts = { latex = { enabled = false } },
	},
	{ "HakonHarnes/img-clip.nvim", event = very_lazy },
}
