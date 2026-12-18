describe("Herdr sends", function()
	local agent, comments, available, sent, choose
	local saved_select, saved_notify, saved_agents

	local tab_agent = { pane_id = "t1", same_tab = true, kind = "codex" }
	local other_agent = { pane_id = "t2", same_tab = false, kind = "claude" }
	local second_tab_agent = { pane_id = "t3", same_tab = true, kind = "claude" }

	before_each(function()
		agent = require("tests.agent.spec_helpers").reset_and_mock()
		agent.herdr_mode = true
		comments = require("tw.agent.comments")
		comments.clear()
		saved_select, saved_notify = vim.ui.select, vim.notify
		saved_agents = package.loaded["herdr-nvim.agents"]
		available, sent, choose = {}, nil, nil
		package.loaded["herdr-nvim.agents"] = {
			list = function()
				return available
			end,
			send = function(pane, text, opts)
				sent = { pane, text, opts.submit }
				return true
			end,
		}
		vim.ui.select = function(_, _, callback)
			choose = callback
		end
		vim.notify = function() end
	end)

	after_each(function()
		comments.clear()
		vim.ui.select, vim.notify = saved_select, saved_notify
		package.loaded["herdr-nvim.agents"] = saved_agents
	end)

	it("sends file and selection references to the sole agent in the tab without submitting", function()
		available = { other_agent, tab_agent }
		vim.cmd("edit README.md")
		local path = vim.api.nvim_buf_get_name(0)
		agent.SendFile()
		assert.same({ "t1", "@" .. path .. " ", false }, sent)
		vim.cmd("normal! ggVj")
		agent.SendSelection()
		assert.same({ "t1", "@" .. path .. ":1-2 ", false }, sent)
		assert.is_nil(choose)
		assert.is_nil(agent._get_instance(agent.default_mode, 0))
	end)

	it("lists agents from the whole space after a count or when there is no sibling agent", function()
		local choices
		vim.ui.select = function(items, _, callback)
			choices = items
			callback(other_agent)
		end
		available = { other_agent }
		agent._send_with_count("SendFile", 0, "@/checkout/file.lua ")
		assert.same({ other_agent }, choices)
		assert.same({ "t2", "@/checkout/file.lua ", false }, sent)

		available = { tab_agent, other_agent }
		agent._send_with_count("SendOpenBuffers", 1, "open files")
		assert.same(available, choices)
		assert.same({ "t2", "open files", true }, sent)
	end)

	it("keeps review comments after cancel or a stale target and clears only delivered comments", function()
		available = { tab_agent, second_tab_agent, other_agent }
		local buf = vim.api.nvim_get_current_buf()
		comments._commit_comment(buf, "/checkout/file.lua", 1, 1, "Fix this")
		comments.flush(0)
		choose(nil)
		assert.equals(1, #comments._batch)

		comments.flush(0)
		available = { second_tab_agent }
		choose(tab_agent)
		assert.is_nil(sent)
		assert.equals(1, #comments._batch)

		available = { tab_agent, second_tab_agent }
		comments.flush(0)
		comments._commit_comment(buf, "/checkout/file.lua", 1, 1, "Added during the picker")
		choose(second_tab_agent)
		assert.same({ "t3", "@/checkout/file.lua:1\nFix this", false }, sent)
		assert.equals(1, #comments._batch)
		assert.equals("Added during the picker", comments._batch[1].body)
	end)
end)
