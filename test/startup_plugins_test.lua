local H = dofile("test/harness.lua")
local test, eq = H.test, H.eq

_G.vim = {
	env = {},
	v = { argv = { "nvim" } },
}

local events = require("tw.plugin-events")

test("normal launches retain VeryLazy events", function()
	eq("VeryLazy", events.very_lazy(), "normal startup event")
end)

test("plugin specs remain inspectable outside Neovim", function()
	local current_vim = vim
	_G.vim = nil
	eq("VeryLazy", events.very_lazy(), "plain Lua event")
	_G.vim = current_vim
end)

test("fullscreen launches wait for the agent process", function()
	vim.v.argv = { "nvim", "+AgentFullscreen opencode" }
	eq("User TwAgentStarted", events.very_lazy(), "fullscreen startup event")
	vim.v.argv = { "nvim" }
end)

test("fullscreen callbacks register for TwAgentStarted", function()
	local registration
	vim.v.argv = { "nvim", "+AgentFullscreen opencode" }
	vim.api = {
		nvim_create_autocmd = function(event, opts)
			registration = { event = event, opts = opts }
		end,
	}

	events.on_very_lazy(function() end)
	eq("User", registration.event, "autocmd event")
	eq("TwAgentStarted", registration.opts.pattern, "autocmd pattern")
	vim.v.argv = { "nvim" }
end)

test("Sidekick uses the LSP without a separate Copilot plugin or CLI watching", function()
	local plugins = dofile("lua/tw/plugins/ai.lua")
	local sidekick_count = 0
	for _, plugin in ipairs(plugins) do
		local name = plugin[1] or ""
		eq(nil, name:match("[Cc]opilot"), "Copilot plugin " .. name)
		eq(nil, name:match("cursortab"), "Sweep plugin " .. name)
		if name == "folke/sidekick.nvim" then
			sidekick_count = sidekick_count + 1
			eq("neovim/nvim-lspconfig", plugin.dependencies[1], "Copilot LSP configuration dependency")
			eq(false, plugin.opts.cli.watch, "CLI file watching")
			eq(false, plugin.opts.nes.jumplist, "prediction jumps preserve the pending edit in Insert mode")
		end
	end
	eq(1, sidekick_count, "Sidekick plugin count")
end)

test("Copilot inline completion enables the buffer scope on attach", function()
	local spec = dofile("lua/tw/plugins/ai.lua")[1]
	local previous_vim, previous_sidekick = vim, package.loaded.sidekick
	local on_attach
	local activations = {}
	local supports_inline = true
	local client = {
		id = 1,
		name = "other",
		supports_method = function(_, method)
			return supports_inline and method == "textDocument/inlineCompletion"
		end,
	}
	_G.vim = {
		api = {
			nvim_create_augroup = function() end,
			nvim_create_autocmd = function(_, opts)
				on_attach = opts.callback
			end,
		},
		keymap = { set = function() end },
		lsp = {
			enable = function() end,
			get_client_by_id = function()
				return client
			end,
			inline_completion = {
				enable = function(enabled, filter)
					activations[#activations + 1] = { enabled = enabled, filter = filter }
				end,
			},
		},
	}
	package.loaded.sidekick = { setup = function() end }
	spec.config(spec, spec.opts)
	local event = { buf = 42, data = { client_id = 1 } }
	on_attach(event)
	client.name = "copilot"
	supports_inline = false
	on_attach(event)
	supports_inline = true
	on_attach(event)
	_G.vim, package.loaded.sidekick = previous_vim, previous_sidekick

	eq(1, #activations, "only a Copilot client with inline support enables it")
	eq(true, activations[1].enabled, "inline completion enabled")
	eq(event.buf, activations[1].filter.bufnr, "attached buffer")
	eq(nil, activations[1].filter.client_id, "buffer enablement requires a buffer-only filter")
end)

test("Blink Tab gives predictions priority over an unselected menu", function()
	local spec = dofile("lua/tw/plugins/cmp.lua")[1]
	local keys = spec.opts.keymap["<Tab>"]
	local previous_vim, previous_sidekick = vim, package.loaded.sidekick
	local selected, next_edit, inline = true, true, true
	local calls = {}
	local cmp = {
		accept = function()
			return selected
		end,
		hide = function()
			calls[#calls + 1] = "hide"
		end,
	}
	package.loaded.sidekick = {
		nes_jump_or_apply = function()
			calls[#calls + 1] = "next edit"
			return next_edit
		end,
	}
	_G.vim = {
		lsp = {
			inline_completion = {
				get = function()
					calls[#calls + 1] = "inline"
					return inline
				end,
			},
		},
	}
	local function press_tab()
		for _, key in ipairs(keys) do
			if type(key) == "function" then
				if key(cmp) then
					return "prediction"
				end
			elseif not cmp[key] or cmp[key]() then
				return key
			end
		end
	end
	local accepted_menu = press_tab()
	selected = false
	local accepted_edit = press_tab()
	next_edit = false
	local accepted_inline = press_tab()
	inline = false
	local accepted_first = press_tab()
	_G.vim, package.loaded.sidekick = previous_vim, previous_sidekick

	eq("accept", accepted_menu, "accept a highlighted completion first")
	eq("prediction", accepted_edit, "an unselected menu yields to the next edit")
	eq("prediction", accepted_inline, "inline completion is the next fallback")
	eq("select_and_accept", accepted_first, "accept the first menu item when no prediction is available")
	eq(
		"next edit,hide,next edit,inline,hide,next edit,inline",
		table.concat(calls, ","),
		"hide the menu on prediction success"
	)
end)

test("DAP add-ons do not load at startup", function()
	local plugins = dofile("lua/tw/plugins/dap.lua")
	for _, plugin in ipairs(plugins) do
		local deferred = plugin.lazy == true
			or plugin.event ~= nil
			or plugin.cmd ~= nil
			or plugin.keys ~= nil
			or plugin.ft ~= nil
		eq(true, deferred, "deferred DAP plugin " .. tostring(plugin[1]))
	end
end)

test("tmux navigator loads lazily only inside tmux", function()
	vim.v.argv = { "nvim" }
	local plugins = dofile("lua/tw/plugins/navigation.lua")
	local navigator
	for _, plugin in ipairs(plugins) do
		if plugin[1] == "christoomey/vim-tmux-navigator" then
			navigator = plugin
			break
		end
	end

	eq("VeryLazy", navigator.event, "navigator startup event")
	vim.env.TMUX = nil
	eq(false, navigator.cond(), "outside tmux")
	vim.env.TMUX = "/tmp/tmux-501/default,1,0"
	eq(true, navigator.cond(), "inside tmux")
end)

H.finish("Startup plugin tests")
