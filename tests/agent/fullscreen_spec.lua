local helpers = require("tests.agent.spec_helpers")

describe("fullscreen edgy opt-out", function()
	local agent, claude_mod

	before_each(function()
		agent, claude_mod = helpers.reset_and_mock(true)
		claude_mod.command = function()
			return "sleep 30"
		end
		pcall(vim.cmd, "enew")
	end)

	after_each(function()
		agent.agent_fullscreen = false
		for _, _, _, job_id in agent._iter_all_instances() do
			if job_id then
				pcall(vim.fn.jobstop, job_id)
			end
		end
		pcall(vim.cmd, "only")
	end)

	it("sets edgy_disable on the agent buffer when fullscreen", function()
		agent.agent_fullscreen = true
		agent.Open("opencode", nil, "current", 0)
		local inst = agent._get_instance("opencode", 0)
		assert.is_not_nil(inst)
		assert.is_true(vim.b[inst.buf].edgy_disable == true)
	end)

	it("does not set edgy_disable for a normal (non-fullscreen) open", function()
		agent.agent_fullscreen = false
		agent.Open("opencode", nil, "vsplit", 0)
		local inst = agent._get_instance("opencode", 0)
		assert.is_not_nil(inst)
		assert.is_not_true(vim.b[inst.buf].edgy_disable)
	end)

	it("clears edgy_disable when the fullscreen revert autocmd fires", function()
		require("tw.agent.commands").setup_autocmds(agent)
		agent.agent_fullscreen = true
		agent.Open("opencode", nil, "current", 0)
		local inst = agent._get_instance("opencode", 0)
		assert.is_true(vim.b[inst.buf].edgy_disable == true)

		vim.cmd("enew")
		vim.bo.buftype = ""
		vim.api.nvim_exec_autocmds("BufEnter", { buffer = vim.api.nvim_get_current_buf() })

		assert.is_false(vim.b[inst.buf].edgy_disable)
	end)

	it("shows the agent once after splitting a terminal off the fullscreen agent", function()
		require("tw.agent.commands").setup_autocmds(agent)
		agent.agent_fullscreen = true
		agent.Open("opencode", nil, "current", 0)
		local inst = agent._get_instance("opencode", 0)

		-- What `\t` runs: :terminal fires BufEnter while its buffer is still
		-- buftype="", which trips the revert with the agent still in the split.
		vim.cmd("20sp | terminal")

		local agent_wins = vim.tbl_filter(function(win)
			return vim.api.nvim_win_get_buf(win) == inst.buf
		end, vim.api.nvim_tabpage_list_wins(0))
		assert.are.equal(1, #agent_wins)
		assert.are.equal("terminal", vim.bo.buftype)
		pcall(vim.cmd, "bwipeout!")
	end)
end)

describe("visible agent fullscreen toggle", function()
	local agent, claude_mod, file_buf, editor_win, launches

	before_each(function()
		agent, claude_mod = helpers.reset_and_mock(true)
		launches = 0
		claude_mod.command = function()
			launches = launches + 1
			return "sleep 30"
		end
		vim.cmd("enew | only")
		file_buf = vim.api.nvim_get_current_buf()
		editor_win = vim.api.nvim_get_current_win()
		require("tw.agent.commands").setup_autocmds(agent)
	end)

	after_each(function()
		agent.agent_fullscreen = false
		for _, _, _, job_id in agent._iter_all_instances() do
			if job_id then
				pcall(vim.fn.jobstop, job_id)
			end
		end
		vim.cmd("enew | only")
		for _, buf in ipairs(vim.api.nvim_list_bufs()) do
			if vim.api.nvim_buf_get_name(buf):match("agent://") then
				pcall(vim.api.nvim_buf_delete, buf, { force = true })
			end
		end
	end)

	it("moves the visible nondefault instance from the editor without launching another session", function()
		vim.api.nvim_buf_set_lines(file_buf, 0, -1, false, { "unsaved edits" })
		agent.Open("codex", nil, "vsplit", 3)
		local inst = agent._get_instance("codex", 3)
		vim.api.nvim_set_current_win(editor_win)

		assert.is_true(agent.ToggleFullscreen())

		assert.equals(1, #vim.api.nvim_tabpage_list_wins(0))
		assert.equals(inst.buf, vim.api.nvim_get_current_buf())
		assert.equals(inst.job_id, agent.active_job_id)
		assert.equals(-1, vim.fn.jobwait({ inst.job_id }, 0)[1])
		assert.equals("codex", agent.active_mode)
		assert.equals(3, agent.active_index)
		assert.is_true(vim.b[inst.buf].edgy_disable)
		assert.same({ "unsaved edits" }, vim.api.nvim_buf_get_lines(file_buf, 0, -1, false))
		assert.equals(1, launches)
	end)

	it("toggles back to the previous file and the same agent once", function()
		vim.api.nvim_buf_set_lines(file_buf, 0, -1, false, { "one", "two", "three" })
		vim.api.nvim_win_set_cursor(editor_win, { 2, 1 })
		agent.Open("claude", nil, "vsplit", 2)
		local inst = agent._get_instance("claude", 2)
		agent.ToggleFullscreen()

		assert.is_true(agent.ToggleFullscreen())

		assert.equals(2, #vim.api.nvim_tabpage_list_wins(0))
		assert.equals(file_buf, vim.api.nvim_win_get_buf(editor_win))
		assert.same({ 2, 1 }, vim.api.nvim_win_get_cursor(editor_win))
		assert.equals(inst.buf, vim.api.nvim_get_current_buf())
		assert.equals(inst.job_id, agent.active_job_id)
		assert.is_false(agent.agent_fullscreen)
		assert.is_false(vim.b[inst.buf].edgy_disable)
		assert.equals(1, launches)
	end)

	it("prefers the focused panel over the most recently opened agent", function()
		agent.Open("codex", nil, "vsplit", 2)
		local focused = agent._get_instance("codex", 2)
		local focused_win = vim.api.nvim_get_current_win()
		agent.Open("claude", nil, "vsplit", 0)
		local other = agent._get_instance("claude", 0)
		vim.api.nvim_set_current_win(focused_win)

		agent.ToggleFullscreen()

		assert.equals(focused.buf, vim.api.nvim_get_current_buf())
		assert.equals(focused.job_id, agent.active_job_id)
		assert.equals(-1, vim.fn.jobwait({ other.job_id }, 0)[1])
		assert.equals(2, launches)
	end)

	it("uses the active visible panel when invoked from the editor", function()
		agent.Open("codex", nil, "vsplit", 1)
		agent.Open("claude", nil, "vsplit", 4)
		local inst = agent._get_instance("claude", 4)
		vim.api.nvim_set_current_win(editor_win)

		agent.ToggleFullscreen()

		assert.equals(inst.buf, vim.api.nvim_get_current_buf())
		assert.equals(inst.job_id, agent.active_job_id)
		assert.equals(2, launches)
	end)

	it("restores the split automatically when a file is opened", function()
		agent.Open("codex", nil, "vsplit", 3)
		local inst = agent._get_instance("codex", 3)
		agent.ToggleFullscreen()

		vim.api.nvim_set_current_buf(file_buf)

		assert.equals(2, #vim.api.nvim_tabpage_list_wins(0))
		assert.is_true(helpers.buf_visible(inst.buf))
		assert.equals(file_buf, vim.api.nvim_get_current_buf())
		assert.is_false(agent.agent_fullscreen)
		assert.is_false(vim.b[inst.buf].edgy_disable)
		assert.equals(1, launches)
	end)

	it("returns a startup fullscreen agent to a split without starting another session", function()
		vim.cmd("enew")
		agent.agent_fullscreen = true
		agent.Open("codex", nil, "current", 2)
		local inst = agent._get_instance("codex", 2)

		agent.ToggleFullscreen()

		assert.equals(2, #vim.api.nvim_tabpage_list_wins(0))
		assert.equals(inst.buf, vim.api.nvim_get_current_buf())
		assert.is_false(agent.agent_fullscreen)
		assert.is_false(vim.b[inst.buf].edgy_disable)
		assert.equals(1, launches)
	end)

	it("does not launch an agent when no panel is open", function()
		assert.is_false(agent.ToggleFullscreen())
		assert.equals(file_buf, vim.api.nvim_get_current_buf())
		assert.equals(0, launches)
	end)
end)

describe("fullscreen agent args", function()
	local agent, claude_mod, captured, captured_auto_permissions

	before_each(function()
		agent, claude_mod = helpers.reset_and_mock(true)
		captured = nil
		captured_auto_permissions = nil
		claude_mod.command = function(args, _mode, _context_directories, auto_permissions)
			captured = args
			captured_auto_permissions = auto_permissions
			return "sleep 30"
		end
		pcall(vim.cmd, "enew")
	end)

	after_each(function()
		agent.agent_fullscreen = false
		for _, _, _, job_id in agent._iter_all_instances() do
			if job_id then
				pcall(vim.fn.jobstop, job_id)
			end
		end
		pcall(vim.cmd, "only")
	end)

	-- OpenFullscreen defers the termopen to VimEnter when it runs during startup,
	-- which is where a headless `-c` command lands. Drive that path to completion
	-- so the assertions see the command that was actually built.
	local function wait_for_command()
		if vim.v.vim_did_enter == 0 then
			vim.api.nvim_exec_autocmds("VimEnter", {})
		end
		vim.wait(2000, function()
			return captured ~= nil
		end)
	end

	it("forwards extra args to the agent command line", function()
		agent.OpenFullscreen("opencode", "--prompt 'this is a test'")
		wait_for_command()

		assert.is_not_nil(captured)
		assert.equals("--prompt 'this is a test'", captured[#captured])
	end)

	for _, case in ipairs({
		{ "claude", "--resume session-123" },
		{ "codex", "resume session-123" },
		{ "opencode", "--session session-123" },
		{ "claude", "--continue" },
		{ "codex", "resume --last" },
		{ "opencode", "--continue" },
	}) do
		it("forwards explicit continuation: " .. case[1] .. " " .. case[2], function()
			require("tw.agent.commands").setup_user_commands(agent)
			vim.cmd("AgentFullscreen " .. case[1] .. " " .. case[2])
			wait_for_command()
			assert.equals(case[2], captured[#captured])
			assert.is_false(captured_auto_permissions)
		end)
	end

	it("passes no extra args when none are given", function()
		agent.OpenFullscreen("opencode")
		wait_for_command()

		assert.is_not_nil(captured)
		-- Only the project root that start_new_agent_job prepends for opencode.
		assert.equals(1, #captured)
	end)

	it("does not inject permission flags for fullscreen command launches", function()
		agent.OpenFullscreen("claude", "--model opus")
		wait_for_command()

		assert.is_false(captured_auto_permissions)
	end)

	it("emits TwAgentStarted after launching the fullscreen agent", function()
		local fired = false
		vim.api.nvim_create_autocmd("User", {
			pattern = "TwAgentStarted",
			once = true,
			callback = function()
				fired = true
			end,
		})

		agent.OpenFullscreen("opencode")
		wait_for_command()
		vim.wait(2000, function()
			return fired
		end)

		assert.is_true(fired)
	end)

	it("injects permission flags for in-editor launches", function()
		agent.Toggle("claude")
		wait_for_command()

		assert.is_true(captured_auto_permissions)
	end)

	it(":AgentFullscreen forwards everything after the mode verbatim", function()
		require("tw.agent.commands").setup_user_commands(agent)

		vim.cmd("AgentFullscreen opencode --prompt 'this is a test'")
		wait_for_command()

		assert.is_not_nil(captured)
		assert.equals("--prompt 'this is a test'", captured[#captured])
	end)

	it(":AgentFullscreen still accepts a bare mode", function()
		require("tw.agent.commands").setup_user_commands(agent)

		vim.cmd("AgentFullscreen opencode")
		wait_for_command()

		assert.is_not_nil(captured)
		assert.equals(1, #captured)
	end)
end)

describe("fullscreen focus keymaps", function()
	local agent, claude_mod

	before_each(function()
		agent, claude_mod = helpers.reset_and_mock(true)
		claude_mod.command = function()
			return "sleep 30"
		end
		pcall(vim.cmd, "only")
		pcall(vim.cmd, "enew")
	end)

	after_each(function()
		agent.agent_fullscreen = false
		for _, _, _, job_id in agent._iter_all_instances() do
			if job_id then
				pcall(vim.fn.jobstop, job_id)
			end
		end
		pcall(vim.cmd, "only")
	end)

	it("starts the requested instance alone without hijacking the file buffer", function()
		local file_buf = vim.api.nvim_get_current_buf()
		vim.api.nvim_buf_set_lines(file_buf, 0, -1, false, { "file contents" })
		vim.cmd("vsplit")

		agent._fullscreen_with_count_explicit("codex", 2, false)

		local inst = agent._get_instance("codex", 2)
		assert.is_not_nil(inst)
		assert.equals(1, #vim.api.nvim_tabpage_list_wins(0))
		assert.equals(inst.buf, vim.api.nvim_get_current_buf())
		assert.is_true(agent.agent_fullscreen)
		assert.is_true(vim.b[inst.buf].edgy_disable == true)
		assert.equals("", vim.bo[file_buf].buftype)
		assert.same({ "file contents" }, vim.api.nvim_buf_get_lines(file_buf, 0, -1, false))
	end)

	it("moves a running split instance into fullscreen", function()
		agent.Open("claude", nil, "vsplit", 0)
		local inst = agent._get_instance("claude", 0)
		vim.cmd("wincmd p")
		assert.equals(2, #vim.api.nvim_tabpage_list_wins(0))

		agent._fullscreen_with_count_explicit("claude", 0, false)

		assert.equals(1, #vim.api.nvim_tabpage_list_wins(0))
		assert.equals(inst.buf, vim.api.nvim_get_current_buf())
		assert.equals(inst.job_id, agent._get_instance("claude", 0).job_id, "reuses the running job")
		assert.is_true(vim.b[inst.buf].edgy_disable == true)
	end)

	it("rejects an index above 9", function()
		local original = vim.notify
		local notified
		vim.notify = function(msg)
			notified = msg
		end
		agent._fullscreen_with_count_explicit("claude", 10, false)
		vim.notify = original
		assert.is_nil(agent._get_instance("claude", 10))
		assert.is_false(agent.agent_fullscreen)
		assert.is_truthy(notified:find("0%-9"))
	end)

	it("reverts the fullscreen instance, not the default, when a file is opened", function()
		require("tw.agent.commands").setup_autocmds(agent)
		agent.default_mode = "claude"
		agent.Open("claude", nil, "vsplit", 0)
		local default = agent._get_instance("claude", 0)

		agent._fullscreen_with_count_explicit("codex", 1, false)
		local codex = agent._get_instance("codex", 1)

		vim.cmd("enew")
		vim.bo.buftype = ""
		vim.api.nvim_exec_autocmds("BufEnter", { buffer = vim.api.nvim_get_current_buf() })

		assert.is_true(helpers.buf_visible(codex.buf))
		assert.is_false(helpers.buf_visible(default.buf))
		assert.is_false(vim.b[codex.buf].edgy_disable)
	end)
end)
