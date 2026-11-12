local M = {}

local SANDBOX_WRAPPER = vim.fn.expand("~/.config/sandbox-exec/run-sandboxed.sh")
local sandbox_available = vim.fn.executable(SANDBOX_WRAPPER) == 1
local sandbox_warned = false

-- Pass --docker to the sandbox wrapper so the sandboxed agent gets Docker
-- access through its policy-enforcing proxy. Set to false to give sessions no
-- Docker access at all.
local SANDBOX_DOCKER = true

local AUTOMATIC_PERMISSION_FLAGS = {
	claude = { "--dangerously-skip-permissions" },
	codex = { "--approve-for-me" },
}

local AUTOMATIC_PERMISSION_CONFLICTS = {
	claude = { "--dangerously-skip-permissions" },
	codex = {
		"--approve-for-me",
		"--dangerously-bypass-approvals-and-sandbox",
		"--yolo",
		"--full-auto", -- Legacy approval preset, no longer accepted by Codex 0.160.
		"--ask-for-approval",
		"-a",
		"--sandbox",
		"-s",
	},
}

local function has_permission_conflict(args, command_name)
	for _, arg in ipairs(args) do
		for _, flag in ipairs(AUTOMATIC_PERMISSION_CONFLICTS[command_name] or {}) do
			if arg == flag or arg:sub(1, #flag + 1) == flag .. "=" then
				return true
			end
		end
	end
	return false
end

local get_command_path = function(command_name)
	local handle = io.popen(table.concat({ "command", "-v", command_name }, " "))
	local command_path = ""
	if handle then
		local result = handle:read("*a")
		if result then
			command_path = result:gsub("\n", "")
		end
		handle:close()
	end

	return command_path
end

-- Build command for any AI coding assistant (claude, codex, opencode)
-- context_directories: table of {[abs_path] = true} for sandbox --add-dirs
function M.command(args, command_name, context_directories, automatic_permissions)
	command_name = command_name or "claude"
	local command_path = get_command_path(command_name)
	if command_path == "" then
		vim.api.nvim_err_writeln(command_name .. " executable not found in PATH")
		return
	end

	if type(args) == "string" then
		args = { args }
	elseif type(args) ~= "table" then
		args = {}
	end

	local command = {}

	-- Sandbox wrapper (if available)
	if sandbox_available then
		table.insert(command, SANDBOX_WRAPPER)
		table.insert(command, "--agent=" .. command_name)
		if SANDBOX_DOCKER then
			table.insert(command, "--docker")
		end

		-- --add-dirs for context directories (sorted for determinism)
		if context_directories and not vim.tbl_isempty(context_directories) then
			local dirs = vim.tbl_keys(context_directories)
			table.sort(dirs)
			table.insert(command, vim.fn.shellescape("--add-dirs=" .. table.concat(dirs, ":")))
		end
	else
		if not sandbox_warned then
			vim.notify(
				"Sandbox wrapper not found: " .. SANDBOX_WRAPPER .. " — running agent without sandbox",
				vim.log.levels.WARN
			)
			sandbox_warned = true
		end
	end

	-- Agent binary
	table.insert(command, command_path)

	if command_name == "opencode" then
		table.insert(command, "--mini")
	end

	local flags = automatic_permissions ~= false and AUTOMATIC_PERMISSION_FLAGS[command_name] or nil
	if flags and not has_permission_conflict(args, command_name) then
		for _, flag in ipairs(flags) do
			table.insert(command, flag)
		end
	end

	-- Caller-provided args
	for _, arg in ipairs(args) do
		table.insert(command, arg)
	end

	return table.concat(command, " ")
end

return M
