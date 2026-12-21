local M = {}

-- Resolve the project root for the current buffer's filetype by searching
-- upward for language-specific marker files, falling back to the cwd.
-- Exposed on M so it can be unit-tested (also used as vim's
-- `test#project_root` callback).
function M.get_test_project_root()
	local ft = vim.bo.filetype
	local markers = {}

	-- Define markers for each language
	if ft == "javascript" or ft == "typescript" or ft == "typescriptreact" or ft == "javascriptreact" then
		markers = { "package.json" }
	elseif ft == "go" then
		markers = { "go.mod" }
	elseif ft == "ruby" then
		markers = { "Gemfile", ".ruby-version" }
	elseif ft == "python" then
		markers = { "setup.py", "pyproject.toml", "requirements.txt", "Pipfile" }
	elseif ft == "rust" then
		markers = { "Cargo.toml" }
	elseif ft == "java" or ft == "groovy" or ft == "kotlin" then
		markers = { "build.gradle", "build.gradle.kts", "pom.xml" }
	end

	-- Search for markers
	for _, marker in ipairs(markers) do
		local found = vim.fn.findfile(marker, ".;")
		if found ~= "" then
			return vim.fn.fnamemodify(found, ":h")
		end
	end

	-- Default: use current working directory
	return vim.fn.getcwd()
end

local function go_file_test_names()
	local names = {}
	local function add_test_name(name)
		for _, prefix in ipairs({ "Test", "Example", "Fuzz" }) do
			if vim.startswith(name, prefix) and not name:sub(#prefix + 1, #prefix + 1):match("%l") then
				table.insert(names, name)
				return
			end
		end
	end

	local parser = vim.treesitter.get_parser(0, "go")
	local tree = parser and parser:parse()[1]
	if tree then
		for node in tree:root():iter_children() do
			if node:type() == "function_declaration" then
				local name = node:field("name")[1]
				if name then
					add_test_name(vim.treesitter.get_node_text(name, 0))
				end
			end
		end
	else
		-- The Go parser may still be installing on first startup.
		for _, line in ipairs(vim.fn.getline(1, "$")) do
			local name = line:match("^%s*func%s+([%w_\128-\255]+)%s*%(")
			if name then
				add_test_name(name)
			end
		end
	end
	return names
end

local function test_this()
	vim.cmd("write")
	local file = vim.fn.expand("%:p")
	if vim.bo.filetype ~= "go" or vim.fn["test#determine_runner"](file) ~= "go#gotest" then
		vim.cmd("TestNearest")
		return
	end

	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	local position = { file = file, line = row, col = col + 1 }
	local nearest = vim.fn["test#base#nearest_test"](position, vim.g["test#go#patterns"])
	if #nearest.test > 0 or #nearest.namespace > 0 then
		vim.cmd("TestNearest")
		return
	end

	local names = go_file_test_names()
	if #names == 0 then
		vim.notify("No Go tests found in this file", vim.log.levels.WARN)
		return
	end
	-- Compile the package so tests can use helpers from other files, while
	-- selecting only the tests declared in this buffer.
	local filter = "^(" .. table.concat(names, "|") .. ")$"
	vim.fn["test#run"]("nearest", { "-run", vim.fn.shellescape(filter), vim.fn.shellescape(vim.fs.dirname(file)) })
end

-- Without a multiplexer, :Dispatch falls back to running the command
-- synchronously and popping open a quickfix window. That window shrinks the
-- rows available to every edgebar, and the agent sidebar's fixed-height view
-- (lua/tw/agent/edgy_config.lua) doesn't fit what's left, so edgy throws
-- "Failed to layout windows". Closing the sidebar first keeps it out of that
-- layout pass; it reopens once Dispatch returns, synchronous case or not.
function M.dispatch(cmd)
	local sidebar = require("tw.agent.sidebar")
	local was_open = sidebar.is_open()
	if was_open then
		sidebar.close()
	end
	local ok, err = pcall(vim.cmd, "Dispatch " .. cmd)
	if was_open then
		sidebar.open()
	end
	if not ok then
		error(err, 0)
	end
end

local function configure_vim_test()
	vim.g["test#custom_strategies"] = {
		claude = require("tw.agent").VimTestStrategy,
		tw_dispatch = M.dispatch,
	}
	vim.g["test#strategy"] = "tw_dispatch"
	vim.g["test#go#gotest#options"] = "-v"
	vim.g["test#javascript#jest#options"] = "--no-coverage"
	-- Custom project root function for better test runner detection
	vim.g["test#project_root"] = M.get_test_project_root
end

function M.setup()
	configure_vim_test()
	vim.api.nvim_create_user_command(
		"TestThis",
		test_this,
		{ desc = "Run the nearest test or the current Go test file" }
	)
end
return M
