local M = {}

function M.send(text, submit_after, pick, on_done)
	local function finish(delivered, err)
		if err then
			vim.notify(err, vim.log.levels.WARN)
		end
		if on_done then
			on_done(delivered)
		end
	end

	local ok, agents = pcall(require, "herdr-nvim.agents")
	if not ok then
		finish(false, "Herdr agent routing requires the herdr-nvim runtime")
		return
	end

	local live, err = agents.list()
	if not live or #live == 0 then
		finish(false, err or "No live agents found in this Herdr space")
		return
	end

	local function deliver(target)
		local sent, send_err = agents.send(target.pane_id, text, { submit = submit_after == true })
		finish(sent, send_err)
	end

	local in_tab = vim.tbl_filter(function(agent)
		return agent.same_tab
	end, live)
	if not pick and #in_tab == 1 then
		deliver(in_tab[1])
		return
	end

	local choices = not pick and #in_tab > 0 and in_tab or live
	vim.ui.select(choices, {
		prompt = "Send to Herdr agent",
		format_item = function(agent)
			return string.format("%s [%s] · %s", agent.title, agent.pane_id, agents.display(agent))
		end,
	}, function(choice)
		if not choice then
			finish(false)
			return
		end
		-- The terminal could have changed programs while the picker was open.
		local current, refresh_err = agents.list()
		for _, agent in ipairs(current or {}) do
			if agent.pane_id == choice.pane_id and agent.kind == choice.kind then
				deliver(agent)
				return
			end
		end
		finish(false, refresh_err or "The selected Herdr agent is no longer available")
	end)
end

return M
