local H = dofile("test/harness.lua")
local test, eq, eq_list = H.test, H.eq, H.eq_list

local mappings = {}
local directions = {}
local normal_commands = {}

_G.vim = {
	b = {},
	wo = { diff = false },
	v = { count1 = 1 },
	keymap = {
		set = function(_, keys, callback, opts)
			mappings[keys] = { callback = callback, buffer = opts.buffer }
		end,
	},
	cmd = setmetatable({
		normal = function(opts)
			eq(true, opts.bang)
			normal_commands[#normal_commands + 1] = opts[1]
		end,
	}, { __call = function() end }),
}

package.preload.gitsigns = function()
	return {
		setup = function(config)
			config.on_attach(1)
		end,
		nav_hunk = function(direction)
			directions[#directions + 1] = direction
		end,
	}
end

package.preload["which-key"] = function()
	return { add = function() end }
end

require("tw.plugins.git")[2].config()

test("hunk mappings survive Diffview removing its buffer-local mappings", function()
	eq(nil, mappings["]c"].buffer)
	eq(nil, mappings["[c"].buffer)
end)

test("tracked buffers use Gitsigns to navigate hunks", function()
	vim.b.gitsigns_status_dict = {}
	vim.wo.diff = false
	directions, normal_commands = {}, {}
	mappings["]c"].callback()
	mappings["[c"].callback()
	eq_list({ "next", "prev" }, directions)
	eq_list({}, normal_commands)
end)

test("native diff windows and buffers without Gitsigns use native navigation", function()
	vim.b.gitsigns_status_dict = {}
	vim.wo.diff = true
	vim.v.count1 = 2
	directions, normal_commands = {}, {}
	mappings["]c"].callback()
	vim.wo.diff = false
	vim.b.gitsigns_status_dict = nil
	vim.v.count1 = 1
	mappings["[c"].callback()
	eq_list({ "2]c", "1[c" }, normal_commands)
	eq_list({}, directions)
end)

H.finish("Git hunk navigation tests")
