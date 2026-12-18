local H = dofile("test/harness.lua")
local test, eq, eq_list = H.test, H.eq, H.eq_list
local diffview = require("tw.plugins.git")[3]

test("uses the maintained Diffview fork", function()
	eq("dlyongemallo/diffview-plus.nvim", diffview[1])
end)

local diffview_config
local windows = setmetatable({}, {
	__index = function(self, winid)
		local options = {
			winhl = "Normal:Normal,DiffChange:DiffviewDiffChange,DiffText:DiffviewDiffText",
		}
		rawset(self, winid, options)
		return options
	end,
})

_G.vim = {
	g = { colors_name = "github_light" },
	wo = windows,
}

package.preload["diffview.actions"] = function()
	return {
		conflict_choose = function()
			return function() end
		end,
		conflict_choose_all = function()
			return function() end
		end,
	}
end
package.preload.diffview = function()
	return {
		setup = function(config)
			diffview_config = config
		end,
	}
end
diffview.config()

test("shows old-side insertions as deletions", function()
	eq(true, diffview_config.enhanced_diff_hl)
end)

test("layout cycle exposes unified inline diffs", function()
	eq_list({
		"diff1_inline",
		"diff2_horizontal",
	}, diffview_config.view.cycle_layouts.default)
	eq("unified", diffview_config.view.inline.style)
end)

test("loading Diffview sets the unified layout and folds unchanged lines", function()
	eq("diff1_inline", diffview_config.view.default.layout)
	eq("diff1_inline", diffview_config.view.file_history.layout)
	eq(true, diffview_config.view.inline.fold_unchanged)
end)

test("inline diffs use the theme's red and green highlights", function()
	eq("full_width", diffview_config.view.inline.deletion_highlight)
	diffview_config.hooks.diff_buf_win_enter(1, 13, {
		symbol = "b",
		layout_name = "diff1_inline",
	})
	eq(
		"Normal:Normal,DiffChange:DiffviewDiffChange,DiffText:DiffviewDiffText,DiffviewDiffDelete:DiffDelete,"
			.. "DiffviewDiffUnifiedDeleteInline:TwDiffviewDeleteText,DiffviewDiffUnifiedAddInline:TwDiffviewAddText,"
			.. "DiffviewDiffChange:DiffAdd,DiffviewDiffTextInline:TwDiffviewAddText",
		windows[13].winhl
	)
end)

test("old side uses red changed-line highlights", function()
	diffview_config.hooks.diff_buf_win_enter(1, 10, {
		symbol = "a",
		layout_name = "diff2_horizontal",
	})
	eq("Normal:Normal,DiffChange:DiffDelete,DiffText:TwDiffviewDeleteText", windows[10].winhl)
end)

test("new side uses green changed-line highlights", function()
	diffview_config.hooks.diff_buf_win_enter(1, 11, {
		symbol = "b",
		layout_name = "diff2_horizontal",
	})
	eq("Normal:Normal,DiffChange:DiffAdd,DiffText:TwDiffviewAddText", windows[11].winhl)
end)

test("non-GitHub themes keep Diffview highlights", function()
	vim.g.colors_name = "kanagawa"
	diffview_config.hooks.diff_buf_win_enter(1, 12, {
		symbol = "a",
		layout_name = "diff2_horizontal",
	})
	eq("Normal:Normal,DiffChange:DiffviewDiffChange,DiffText:DiffviewDiffText", windows[12].winhl)
end)

H.finish("Diffview highlight tests")
