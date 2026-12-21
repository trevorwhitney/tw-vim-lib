local M = {}

local function configureGitsigns()
	local gitsigns = require("gitsigns")

	-- Diffview uses buffer-local mappings on shared file buffers and removes them on detach.
	local function map_hunk(keys, direction, desc)
		vim.keymap.set("n", keys, function()
			if vim.wo.diff or not vim.b.gitsigns_status_dict then
				vim.cmd.normal({ vim.v.count1 .. keys, bang = true })
			else
				gitsigns.nav_hunk(direction)
			end
		end, { desc = desc })
	end

	map_hunk("]c", "next", "Next Git hunk")
	map_hunk("[c", "prev", "Previous Git hunk")

	gitsigns.setup({
		current_line_blame = true,
		-- highlight numbers instead of using the sign column
		signcolumn = false,
		numhl = true,
		-- Show staged hunk signs, enables stage_hunk() to toggle (unstage) staged hunks
		signs_staged_enable = true,
		on_attach = function()
			local keymap = {
				{
					"<leader>gS",
					"<cmd>lua require('gitsigns').stage_buffer()<cr>",
					desc = "Stage Buffer",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gU",
					"<cmd>lua require('gitsigns').reset_buffer_index()<cr>",
					desc = "Reset Buffer Index",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gW",
					"<cmd>Gwrite!<cr>",
					desc = "Git write",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gX",
					"<cmd>lua require('gitsigns').reset_buffer()<cr>",
					desc = "Reset Buffer",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gb",
					"<cmd>lua require('gitsigns').blame_line({ full = true })<cr>",
					desc = "Blame",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gc",
					"<cmd>lua require('gitsigns').toggle_current_line_blame()<cr>",
					desc = "Toggle Current Line Blame",
					nowait = false,
					remap = false,
				},
				{
					"<leader>go",
					"<cmd>lua require('tw.git').browseCurrentLine()<cr>",
					desc = "Open Current Line in Browser",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gp",
					"<cmd>lua require('gitsigns').preview_hunk()<cr>",
					desc = "Preview Hunk",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gs",
					"<cmd>lua require('gitsigns').stage_hunk()<cr>",
					desc = "Stage Hunk",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gu",
					"<cmd>lua require('gitsigns').undo_stage_hunk()<cr>",
					desc = "Undo Stage Hunk",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gw",
					"<cmd>Gwrite<cr>",
					desc = "Git write",
					nowait = false,
					remap = false,
				},
				{
					"<leader>gx",
					"<cmd>lua require('gitsigns').reset_hunk()<cr>",
					desc = "Reset Hunk",
					nowait = false,
					remap = false,
				},
				{
					"ih",
					"<cmd>lua require('gitsigns').select_hunk()<cr>",
					desc = "Select In Hunk",
					mode = "o",
					nowait = false,
					remap = false,
				},

				{
					"go",
					":'<,'>GBrowse<cr>",
					desc = "Open in Browser",
					mode = "x",
					nowait = false,
					remap = false,
				},
				{
					"ih",
					"<cmd>lua require('gitsigns').select_hunk()<cr>",
					desc = "Select In Hunk",
					mode = "x",
					nowait = false,
					remap = false,
				},
			}

			local whichkey = require("which-key")
			whichkey.add(keymap)
		end,
	})
end

local pending_jump_to_hunk = false

local diffview_highlights = {
	inline = {
		{ "DiffviewDiffDelete", "DiffDelete" },
	},
	inline_github = {
		{ "DiffviewDiffDelete", "DiffDelete" },
		{ "DiffviewDiffUnifiedDeleteInline", "TwDiffviewDeleteText" },
		{ "DiffviewDiffUnifiedAddInline", "TwDiffviewAddText" },
		-- Diffview+ before v0.40 used these groups on modified new lines.
		{ "DiffviewDiffChange", "DiffAdd" },
		{ "DiffviewDiffTextInline", "TwDiffviewAddText" },
	},
	a = {
		{ "DiffChange", "DiffDelete" },
		{ "DiffText", "TwDiffviewDeleteText" },
	},
	b = {
		{ "DiffChange", "DiffAdd" },
		{ "DiffText", "TwDiffviewAddText" },
	},
}

local function set_diffview_highlights(winid, ctx)
	local github_theme = (vim.g.colors_name or ""):match("^github_")
	local highlights
	if ctx.layout_name:match("^diff1_inline") and ctx.symbol == "b" then
		-- Enhanced highlighting uses a dim deletion group for split filler.
		highlights = github_theme and diffview_highlights.inline_github or diffview_highlights.inline
	elseif ctx.layout_name:match("^diff2_") and github_theme then
		highlights = diffview_highlights[ctx.symbol]
	end
	if not highlights then
		return
	end

	local winhl = vim.wo[winid].winhl or ""
	for _, mapping in ipairs(highlights) do
		local replacement = mapping[1] .. ":" .. mapping[2]
		local count
		winhl, count = winhl:gsub(mapping[1] .. ":[^,]*", replacement, 1)
		if count == 0 then
			winhl = winhl .. (winhl == "" and "" or ",") .. replacement
		end
	end
	vim.wo[winid].winhl = winhl
end

function M.setupDiffview()
	local actions = require("diffview.actions")
	require("diffview").setup({
		-- Lines unique to the old buffer are removals, even though Vim labels them DiffAdd.
		enhanced_diff_hl = true,
		view = {
			default = { layout = "diff1_inline" },
			file_history = { layout = "diff1_inline" },
			cycle_layouts = {
				default = { "diff1_inline", "diff2_horizontal" },
			},
			inline = {
				style = "unified",
				deletion_highlight = "full_width",
				fold_unchanged = true,
			},
		},
		hooks = {
			-- After staging/reverting a hunk, diffview refreshes and re-enters
			-- the diff buffer windows. Jump to the next change when that happens.
			diff_buf_win_enter = function(_bufnr, winid, ctx)
				set_diffview_highlights(winid, ctx)
				if pending_jump_to_hunk and ctx.symbol == "b" then
					pending_jump_to_hunk = false
					vim.schedule(function()
						local gs = require("gitsigns")
						pcall(gs.nav_hunk, "next", { wrap = false })
					end)
				end
			end,
		},
		keymaps = {
			view = {
				-- Stage hunk and move to next (mimics - in file panel)
				["-"] = function()
					local ok, gs = pcall(require, "gitsigns")
					if ok then
						pending_jump_to_hunk = true
						gs.stage_hunk()
					else
						vim.cmd("normal! dp")
						vim.cmd("normal! ]c")
					end
				end,
				-- Revert current hunk (mimics X in file panel)
				["X"] = function()
					local ok, gs = pcall(require, "gitsigns")
					if ok then
						pending_jump_to_hunk = true
						gs.reset_hunk()
					else
						vim.cmd("normal! do")
						vim.cmd("normal! ]c")
					end
				end,
				-- Disable diffview's default conflict keymaps that shadow agent keymaps (<leader>c*)
				-- Remap "choose ours" from co/cO to cu/cU
				{ "n", "<leader>co", false },
				{ "n", "<leader>cO", false },
				{
					"n",
					"<leader>cu",
					actions.conflict_choose("ours"),
					{ desc = "Choose the OURS version of a conflict" },
				},
				{
					"n",
					"<leader>cU",
					actions.conflict_choose_all("ours"),
					{ desc = "Choose the OURS version of a conflict for the whole file" },
				},
				-- Remap "choose base" from cb/cB to cs/cS (source/baSe)
				{ "n", "<leader>cb", false },
				{ "n", "<leader>cB", false },
				{
					"n",
					"<leader>cs",
					actions.conflict_choose("base"),
					{ desc = "Choose the BASE version of a conflict" },
				},
				{
					"n",
					"<leader>cS",
					actions.conflict_choose_all("base"),
					{ desc = "Choose the BASE version of a conflict for the whole file" },
				},
			},
		},
	})
end

function M.setup()
	configureGitsigns()

	-- Register keymaps that don't depend on gitsigns globally so they work
	-- even on blank or non-git-tracked buffers (e.g. right after opening Vim).
	require("which-key").add({
		{
			"<leader>g",
			group = "Git",
			nowait = false,
			remap = false,
		},
		{
			"<leader>gd",
			function()
				require("tw.telescope-git-diff").git_diff_picker()
			end,
			desc = "Diff (Commit Picker)",
			nowait = false,
			remap = false,
		},
		{
			"<leader>gD",
			function()
				require("tw.telescope-git-diff").git_diff_picker_current_file()
			end,
			desc = "Diff Current File (Commit Picker)",
			nowait = false,
			remap = false,
		},
		{
			"<leader>gf",
			function()
				vim.cmd("DiffviewFileHistory %")
			end,
			desc = "File History",
			nowait = false,
			remap = false,
		},
		{
			"<leader>gh",
			function()
				vim.cmd("DiffviewFileHistory")
			end,
			desc = "History",
			nowait = false,
			remap = false,
		},
	})

	-- Make :Git always open in a full-width split at the bottom
	vim.cmd([[
    cnoreabbrev <expr> Git (getcmdtype() == ':' && getcmdline() =~ '^Git$') ? 'botright Git' : 'Git'
  ]])
end

local pending_gpp = {}

function M.gpp()
	local git_dir = vim.fn.exists("*FugitiveGitDir") == 1 and vim.fn.FugitiveGitDir() or ""
	local root
	if git_dir ~= "" then
		root = vim.fn.FugitiveWorkTree(git_dir)
	else
		root = vim.fs.root(0, ".git") or vim.fs.root(vim.fn.getcwd(), ".git")
	end
	if not root or root == "" then
		vim.notify("Gpp requires a Git worktree", vim.log.levels.WARN)
		return
	end
	if pending_gpp[root] then
		vim.notify("Gpp is already running for this worktree", vim.log.levels.WARN)
		return
	end

	local caller_path = vim.env.VRNSH_ORIGINAL_PATH
	local env
	if caller_path and caller_path ~= "" then
		env = { PATH = caller_path }
	end

	vim.cmd("botright new")
	local buf = vim.api.nvim_get_current_buf()
	vim.bo[buf].bufhidden = "wipe"
	local started, job = pcall(vim.fn.jobstart, "git pull --rebase && git push", {
		cwd = root,
		term = true,
		env = env,
		on_exit = vim.schedule_wrap(function()
			pending_gpp[root] = nil
			vim.cmd.checktime()
			if git_dir ~= "" then
				vim.fn.FugitiveDidChange(git_dir)
			end
		end),
	})
	if not started or job <= 0 then
		vim.api.nvim_buf_delete(buf, { force = true })
		local message = "Could not start the Gpp terminal"
		if not started then
			message = message .. "\n" .. tostring(job)
		end
		vim.notify(message, vim.log.levels.ERROR)
		return
	end
	pending_gpp[root] = true
	vim.cmd.startinsert()
end

local pending_branch_diffs = {}

local function open_labeled_diff(label, args)
	local diffview = require("diffview")
	local diffview_lib = require("diffview.lib")
	local previous_view = diffview_lib.get_current_view()
	diffview.open(args)
	local view = diffview_lib.get_current_view()
	if view and view ~= previous_view then
		vim.t[view.tabpage].tw_diff_label = label
	end
end

function M.openBranchDiff()
	local root = vim.fs.root(0, ".git") or vim.fs.root(vim.fn.getcwd(), ".git")
	if not root then
		vim.notify("Branch diff requires a Git worktree", vim.log.levels.WARN)
		return
	end
	if pending_branch_diffs[root] then
		return
	end
	pending_branch_diffs[root] = true

	local function git(args, on_exit)
		local started = pcall(vim.system, vim.list_extend({ "git" }, args), {
			cwd = root,
			text = true,
			env = { GIT_TERMINAL_PROMPT = "0" },
		}, vim.schedule_wrap(on_exit))
		if not started then
			pending_branch_diffs[root] = nil
			vim.notify("Could not start Git for branch diff", vim.log.levels.WARN)
		end
	end

	local origin_head = "refs/remotes/origin/HEAD"
	local function open_diff(tracking_ref, cached)
		git({ "merge-base", "HEAD", tracking_ref }, function(base)
			pending_branch_diffs[root] = nil
			if base.code ~= 0 then
				vim.notify("Could not find a merge base with origin's default branch", vim.log.levels.WARN)
				return
			end
			if cached then
				vim.notify(
					"Could not refresh origin's default branch. Using the last fetched revision",
					vim.log.levels.WARN
				)
			end
			local branch = tracking_ref:gsub("^refs/remotes/", "")
			open_labeled_diff(branch .. " merge base", { vim.trim(base.stdout), "-C" .. vim.fn.fnameescape(root) })
		end)
	end

	git({ "ls-remote", "--symref", "origin", "HEAD" }, function(remote)
		local branch = remote.code == 0 and remote.stdout:match("ref: refs/heads/([^\t\n]+)\tHEAD\n")
		if not branch then
			open_diff(origin_head, true)
			return
		end
		local tracking_ref = "refs/remotes/origin/" .. branch
		local fetch_args =
			{ "fetch", "--no-tags", "--no-prune", "--no-recurse-submodules", "--no-write-fetch-head", "origin" }
		table.insert(fetch_args, "+refs/heads/" .. branch .. ":" .. tracking_ref)
		git(fetch_args, function(fetched)
			if fetched.code ~= 0 then
				open_diff(tracking_ref, true)
				return
			end
			git({ "symbolic-ref", origin_head, tracking_ref }, function()
				open_diff(tracking_ref, false)
			end)
		end)
	end)
end

function M.toggleGitStatus()
	local diffview_lib = require("diffview.lib")

	local view = diffview_lib.get_current_view()
	local has_diffview = next(diffview_lib.views) ~= nil

	if has_diffview then
		if view then
			-- Diffview is open AND we're on the diffview tab → close
			vim.cmd("DiffviewClose")
		else
			-- Diffview is open but we're on a different tab → focus it
			local dv = diffview_lib.views[1]
			if dv and dv.tabpage and vim.api.nvim_tabpage_is_valid(dv.tabpage) then
				vim.api.nvim_set_current_tabpage(dv.tabpage)
			else
				-- Stale view; close and reopen
				pcall(vim.cmd, "DiffviewClose")
				open_labeled_diff("Local changes")
			end
		end
	else
		-- Check for fugitive
		local fugitive_buf = vim.fn.bufnr("fugitive://")
		local has_fugitive = fugitive_buf >= 0 and vim.fn.bufwinnr(fugitive_buf) >= 0

		if has_fugitive then
			vim.cmd("bunload " .. fugitive_buf)
		else
			open_labeled_diff("Local changes")
			-- diffview.emit("toggle_files")
			-- vim.cmd("Git")
		end
	end
end

function M.browseCurrentLine()
	local linenum = vim.api.nvim_win_get_cursor(0)
	vim.cmd(unpack(linenum) .. "GBrowse")
end

return M
