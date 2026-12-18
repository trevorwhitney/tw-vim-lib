local fn = vim.fn
local api = vim.api
local M = {}

local function is_editing_window(win)
	return api.nvim_win_get_config(win).relative == ""
		and vim.bo[api.nvim_win_get_buf(win)].buftype == ""
		and not vim.wo[win].winfixbuf
end

function M.diffview_edit_target()
	local diffview = package.loaded["diffview.lib"]
	if not diffview or not diffview.get_current_view() then
		return
	end
	local tab = diffview.get_prev_non_view_tabpage()
	return function()
		if not tab or not api.nvim_tabpage_is_valid(tab) then
			tab = diffview.get_prev_non_view_tabpage()
		end
		if tab then
			local win = api.nvim_tabpage_get_win(tab)
			if is_editing_window(win) then
				return win
			end
			for _, candidate in ipairs(api.nvim_tabpage_list_wins(tab)) do
				if is_editing_window(candidate) then
					return candidate
				end
			end
		end

		local source_win = api.nvim_get_current_win()
		if tab then
			api.nvim_set_current_tabpage(tab)
			vim.cmd("topleft new")
		else
			vim.cmd.tabnew()
		end
		local win = api.nvim_get_current_win()
		-- Telescope records the jump source after it asks for a destination.
		api.nvim_set_current_win(source_win)
		return win
	end
end

local function configure()
	local trouble = require("trouble")
	local telescope = require("telescope")
	local actions = require("telescope.actions")
	local function openTroubleQF(prompt_bufnr)
		actions.send_to_qflist(prompt_bufnr)
		trouble.open("quickfix")
	end

	telescope.load_extension("fzf")
	telescope.load_extension("dap")
	telescope.load_extension("ui-select")
	telescope.load_extension("aerial")

	telescope.setup({
		pickers = {
			colorscheme = {
				enable_preview = true,
			},
		},
		defaults = {
			layout_strategy = "vertical",
			get_selection_window = function()
				local target = M.diffview_edit_target()
				return target and target() or 0
			end,
			mappings = {
				i = { ["<C-q>"] = openTroubleQF },
				n = { ["<C-q>"] = openTroubleQF },
			},
		},
	})
end

local function escapeNewlinesAndForwardSlashes(text)
	local escape_newlines = fn.substitute(text, "\n", "", "g")
	return fn.substitute(escape_newlines, "/", "\\/", "g")
end

function M.current_selection(text)
	local escape_slashes = fn.substitute(text, "\\", "\\\\\\", "g")
	return escapeNewlinesAndForwardSlashes(escape_slashes)
end

function M.live_grep_args(text)
	require("telescope").extensions.live_grep_args.live_grep_args({ default_text = '"' .. text .. '"' })
end

function M.dynamic_workspace_symbols(text)
	require("telescope.builtin").lsp_dynamic_workspace_symbols({ default_text = text })
end

function M.setup()
	configure()
end

return M
